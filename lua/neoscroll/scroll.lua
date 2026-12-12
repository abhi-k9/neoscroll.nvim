-- Both motion paths use this per-window timer. The caller renders each frame
-- and reports whether it has work left. The session owns cleanup in either case.
local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local ctrl_y = vim.keycode("<C-y>")
local ctrl_e = vim.keycode("<C-e>")

local easing_functions = {
  quadratic = function(t) return 1 - (1 - t) ^ 2 end,
  cubic = function(t) return 1 - (1 - t) ^ 3 end,
  quartic = function(t) return 1 - (1 - t) ^ 4 end,
  quintic = function(t) return 1 - (1 - t) ^ 5 end,
  circular = function(t) return math.sqrt(1 - (1 - t) ^ 2) end,
  sine = function(t) return math.sin(t * math.pi / 2) end,
}

local scroll = {}
scroll.__index = scroll
-- Each window owns one active animation. Its buffer can change while the
-- window ID stays valid, so each frame checks both against the stored session.
local active = {}

function scroll.get(winid)
  return active[winid]
end

-- relative_line and target_line are signed distances from the start of a
-- relative scroll. Their difference is the remaining distance through the view.
function scroll.new(winid)
  return setmetatable({ winid = winid, relative_line = 0, target_line = 0 }, scroll)
end

---Check that the active session still owns the window and buffer it started in.
function scroll:valid()
  local session = self.session
  if not session or not window.can_move(self.winid)
      or vim.api.nvim_win_get_buf(self.winid) ~= session.buf then return false end
  -- Compare with the last rendered position even while CursorMoved is muted.
  if not session.cursor then return true end
  local pos = vim.api.nvim_win_get_cursor(self.winid)
  return not session.interrupted and pos[1] == session.cursor[1] and pos[2] == session.cursor[2]
    and vim.api.nvim_buf_get_changedtick(session.buf) == session.tick
end

function scroll:lines_to_scroll()
  return self.target_line - self.relative_line
end

local hidden_cursor = "a:NeoscrollHiddenCursor"

-- guicursor and eventignore are global. Highlighting belongs to a buffer,
-- which multiple splits may display. The final user of each resource restores
-- it, including when a shorter overlapping animation finishes first.
local cursor_users, saved_cursor = 0, nil
local event_users = {}
local highlights = {}

local function pause_highlighting(buf)
  if highlights[buf] then
    highlights[buf].users = highlights[buf].users + 1
    return
  end
  local state = { users = 1, syntax = vim.bo[buf].syntax }
  highlights[buf] = state
  vim.bo[buf].syntax = "OFF"
  local highlighter = vim.treesitter.highlighter.active[buf]
  if highlighter then
    state.language = highlighter.tree:lang()
    vim.treesitter.stop(buf)
  end
end

local function resume_highlighting(buf)
  local state = highlights[buf]
  state.users = state.users - 1
  if state.users > 0 then return end
  highlights[buf] = nil
  if not vim.api.nvim_buf_is_loaded(buf) then return end
  if vim.bo[buf].syntax == "OFF" then vim.bo[buf].syntax = state.syntax end
  if state.language and not vim.treesitter.highlighter.active[buf] then
    vim.treesitter.start(buf, state.language)
  end
end

function scroll:set_up()
  local session = { buf = vim.api.nvim_win_get_buf(self.winid), events = {}, info = self.opts.info }
  -- Register this motion before the hook so closing the window from inside
  -- the hook can find the session and tear it down.
  self.session = session
  active[self.winid] = self
  self.timer = vim.uv.new_timer()
  if self.kind == "jump" then
    -- CTRL-O can return to the origin before the first frame has moved.
    -- Cursor coordinates alone cannot distinguish that from inactivity.
    local back = vim.keycode("<C-o>")
    session.listener = vim.on_key(function(key)
      if key == back and vim.api.nvim_get_current_win() == self.winid then
        session.interrupted = true
      end
    end)
  end
  -- Capture the matching cleanup before calling user code. The pre-hook
  -- may stop this session, close the window, change setup or raise an error.
  session.post_hook = config.post_hook
  if config.pre_hook then
    window.call(self.winid, function() config.pre_hook(session.info) end)
  end
  if self.session ~= session then return end
  if not self:valid() then self:tear_down(); return end

  if config.hide_cursor and self.opts.move_cursor and vim.o.termguicolors and vim.o.guicursor ~= "" then
    if cursor_users == 0 then
      saved_cursor = vim.o.guicursor
      vim.o.guicursor = hidden_cursor
    end
    cursor_users = cursor_users + 1
    session.hidden = true
  end
  -- Count only entries added by Neoscroll. Pre-existing user entries survive
  -- teardown, and event names shared by active windows stay suppressed.
  local ignored = vim.opt.eventignore:get()
  for _, event in ipairs(config.ignored_events) do
    if event_users[event] then
      event_users[event] = event_users[event] + 1
      table.insert(session.events, event)
    elseif not vim.tbl_contains(ignored, event) and not vim.tbl_contains(ignored, "all") then
      vim.opt.eventignore:append(event)
      event_users[event] = 1
      table.insert(session.events, event)
    end
  end

  local performance_mode = vim.b[session.buf].neoscroll_performance_mode
  if performance_mode == nil then performance_mode = vim.g.neoscroll_performance_mode end
  if performance_mode and self.opts.move_cursor then
    session.performance = true
    window.call(self.winid, function() pause_highlighting(session.buf) end)
  end
end

function scroll:tear_down()
  local session = self.session
  if not session then return end
  -- Detach before running user code. A post-hook can immediately start a new
  -- motion in this same window.
  self.session = nil
  active[self.winid] = nil
  if session.listener then vim.on_key(nil, session.listener) end
  self.timer:stop()
  self.timer:close()
  if session.hidden then
    cursor_users = cursor_users - 1
    if cursor_users == 0 and vim.o.guicursor == hidden_cursor then vim.o.guicursor = saved_cursor end
  end
  for _, event in ipairs(session.events) do
    event_users[event] = event_users[event] - 1
    if event_users[event] == 0 then
      event_users[event] = nil
      vim.opt.eventignore:remove(event)
    end
  end
  if session.performance then resume_highlighting(session.buf) end
  if session.post_hook then
    -- A closed preview or a buffer switch can invalidate the original
    -- window context. Give the hook its original buffer whenever possible.
    local hook = function() session.post_hook(session.info) end
    if vim.api.nvim_win_is_valid(self.winid) and vim.api.nvim_win_get_buf(self.winid) == session.buf then
      window.call(self.winid, hook)
    elseif vim.api.nvim_buf_is_loaded(session.buf) then
      vim.api.nvim_buf_call(session.buf, hook)
    else
      hook()
    end
  end
end

---Start or retarget a motion. A pre-hook can close the window during setup.
---@param frame fun(progress: number): boolean
function scroll:start(frame)
  local ok, err = pcall(function()
    if not self.session then self:set_up() end
    if self.session then
      local duration = (self.opts.duration or 250) * config.duration_multiplier
      self:animate(duration, self.opts.easing, frame)
    end
  end)
  if not ok then
    self:tear_down()
    error(err)
  end
end

-- Schedule the next one-shot timer after the current frame returns. A queued
-- callback checks the frame identity so a retargeted animation owns its timer.
---@param duration number Milliseconds after applying the duration multiplier.
---@param easing? neoscroll.Easing
---@param frame fun(progress: number): boolean Receives eased progress from 0 to 1. Return true if work remains.
function scroll:animate(duration, easing, frame)
  local start = vim.uv.hrtime()
  local curve = easing_functions[easing or config.easing_function or config.easing]
  local function render()
    if self.frame ~= frame or not self.session then return end
    if not self:valid() then self:tear_down(); return end
    local elapsed = (vim.uv.hrtime() - start) / 1e6
    local t = duration > 0 and math.min(1, elapsed / duration) or 1
    -- Linear easing uses t directly. A relative scroll may still have rows
    -- to process at t == 1 if it exhausted its work budget on the last frame.
    local ok, more = pcall(frame, curve and curve(t) or t)
    if self.frame ~= frame or not self.session then return end
    if not ok or not more then
      self:tear_down()
      if not ok then error(more) end
      return
    end
    self.session.cursor = vim.api.nvim_win_get_cursor(self.winid)
    self.session.tick = vim.api.nvim_buf_get_changedtick(self.session.buf)
    -- libuv timers run outside Neovim's main API context. schedule_wrap
    -- brings the next render back to a context where it can move the view.
    local remaining = duration - (vim.uv.hrtime() - start) / 1e6
    self.timer:start(math.max(1, math.min(16, math.ceil(remaining))), 0, vim.schedule_wrap(render))
  end
  self.frame = frame
  render()
end

---Apply one native scroll step and credit the displayed rows it traversed.
---@param lines_to_scroll integer
---@param scroll_window boolean
---@param scroll_cursor boolean
---@return boolean advanced False at a blocked motion or when the view and cursor both stayed put.
function scroll:scroll_one_line(lines_to_scroll, scroll_window, scroll_cursor)
  local direction = lines_to_scroll > 0 and 1 or -1
  local function move()
    local before = vim.fn.winsaveview()
    local row = vim.fn.winline()
    local function normal(keys)
      vim.cmd.normal({ bang = true, args = { keys } })
    end
    -- Scrolling the view can already displace the cursor. Measure its new
    -- row before using gj/gk to bring it back to the anchor.
    if scroll_window then normal(direction > 0 and ctrl_e or ctrl_y) end
    if scroll_cursor then
      local rows = 1
      if scroll_window then
        rows = direction * (self.initial_cursor_win_line - vim.fn.winline())
      end
      if rows > 0 then
        normal(tostring(rows) .. (direction > 0 and "gj" or "gk"))
      end
    end
    local after = vim.fn.winsaveview()
    local cursor_moved = before.lnum ~= after.lnum or before.col ~= after.col or before.coladd ~= after.coladd
    local view_moved = before.topline ~= after.topline or before.skipcol ~= after.skipcol
      or before.topfill ~= after.topfill
    if not cursor_moved and not view_moved then return 0 end
    -- A stationary cursor is a screen-row reference when a wrapped line or
    -- virtual text moves through the viewport in a single native scroll.
    if not cursor_moved then return math.max(1, math.abs(vim.fn.winline() - row)) end
    return 1
  end
  -- Let the frame's protected call report errors after releasing resources.
  local rows = window.call(self.winid, move)
  if rows == 0 then return false end
  self.relative_line = self.relative_line + direction * math.min(rows, math.abs(lines_to_scroll))
  return true
end

return scroll
