local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local ctrl_y = vim.api.nvim_replace_termcodes("<C-y>", false, false, true)
local ctrl_e = vim.api.nvim_replace_termcodes("<C-e>", false, false, true)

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
local active = {}

function scroll.get(winid)
  return active[winid]
end

function scroll.new(winid)
  return setmetatable({ winid = winid, relative_line = 0, target_line = 0 }, scroll)
end

function scroll:valid()
  return vim.api.nvim_win_is_valid(self.winid)
    and vim.api.nvim_win_get_buf(self.winid) == self.session.buf
end

function scroll:lines_to_scroll()
  return self.target_line - self.relative_line
end

local hidden_cursor = "a:NeoscrollHiddenCursor"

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
    if vim.treesitter.stop then
      state.language = highlighter.tree:lang()
      vim.treesitter.stop(buf)
    elseif vim.fn.exists(":TSBufDisable") == 2 then
      vim.cmd("TSBufDisable highlight")
      state.legacy = true
    end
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
  elseif state.legacy then
    vim.api.nvim_buf_call(buf, function() vim.cmd("TSBufEnable highlight") end)
  end
end

function scroll:set_up()
  local session = { buf = vim.api.nvim_win_get_buf(self.winid), events = {}, info = self.opts.info }
  self.session = session
  active[self.winid] = self
  self.scrolling = true
  self.timer = vim.loop.new_timer()
  if config.pre_hook then
    window.call(self.winid, function() config.pre_hook(session.info) end)
  end
  if self.session ~= session then return end
  session.post_hook = config.post_hook
  if not self:valid() then self:tear_down(); return end

  if config.hide_cursor and self.opts.move_cursor and vim.o.termguicolors and vim.o.guicursor ~= "" then
    if cursor_users == 0 then
      saved_cursor = vim.o.guicursor
      vim.o.guicursor = hidden_cursor
    end
    cursor_users = cursor_users + 1
    session.hidden = true
  end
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
  self.session = nil
  active[self.winid] = nil
  self.timer:stop()
  self.timer:close()
  self.scrolling = false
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

-- A one-shot timer leaves at most one frame in Neovim's schedule queue.
-- Replacing the frame also invalidates callbacks already queued by libuv.
function scroll:animate(duration, easing, frame)
  local start = vim.loop.hrtime()
  local curve = easing_functions[easing or config.easing_function or config.easing]
  local function render()
    if self.frame ~= frame or not self.session then return end
    if not self:valid() then self:tear_down(); return end
    local elapsed = (vim.loop.hrtime() - start) / 1e6
    local t = duration > 0 and math.min(1, elapsed / duration) or 1
    local ok, more = pcall(frame, curve and curve(t) or t)
    if self.frame ~= frame or not self.session then return end
    if not ok or not more then
      self:tear_down()
      if not ok then error(more) end
      return
    end
    local remaining = duration - (vim.loop.hrtime() - start) / 1e6
    self.timer:start(math.max(1, math.min(16, math.ceil(remaining))), 0, vim.schedule_wrap(render))
  end
  self.frame = frame
  render()
end

---scroll one line in the given direction
---@param lines_to_scroll integer
---@param scroll_window boolean
---@param scroll_cursor boolean
---@return boolean
function scroll:scroll_one_line(lines_to_scroll, scroll_window, scroll_cursor)
  local direction = lines_to_scroll > 0 and 1 or -1
  local function move()
    local before = vim.fn.winsaveview()
    local row = vim.fn.winline()
    local function normal(keys)
      vim.cmd.normal({ bang = true, args = { keys } })
    end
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
  local ok, rows = pcall(window.call, self.winid, move)
  if not ok or rows == 0 then return false end
  self.relative_line = self.relative_line + direction * math.min(rows, math.abs(lines_to_scroll))
  return true
end

return scroll
