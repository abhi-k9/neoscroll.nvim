local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local ctrl_y = vim.api.nvim_replace_termcodes("<C-y>", false, false, true)
local ctrl_e = vim.api.nvim_replace_termcodes("<C-e>", false, false, true)

-- stylua: ignore start
local easing_function = {
  quadratic = function(x) return 1 - math.pow(1 - x, 1 / 2) end,
  cubic = function(x) return 1 - math.pow(1 - x, 1 / 3) end,
  quartic = function(x) return 1 - math.pow(1 - x, 1 / 4) end,
  quintic = function(x) return 1 - math.pow(1 - x, 1 / 5) end,
  circular = function(x) return 1 - math.pow(1 - x * x, 1 / 2) end,
  sine = function(x) return 2 * math.asin(x) / math.pi end,
}
-- stylua: ignore end

local function create_scroll_func(scroll_args, winid)
  local scroll_func = function()
    vim.cmd.normal({ bang = true, args = { scroll_args } })
  end
  -- Avoid vim.api.nvim_win_call if we don't need it
  if winid == 0 then
    return scroll_func
  else
    return function()
      vim.api.nvim_win_call(winid, scroll_func)
    end
  end
end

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
  self.target_line = self.lines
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

---Compute current time step of animation
---@param lines_to_scroll integer Number of lines left to scroll
---@return integer
function scroll:compute_time_step(lines_to_scroll)
  local easing = self.opts.easing or config.easing_function or config.easing
  local ef = easing_function[easing]
  -- lines_to_scroll should always be positive
  -- If there's less than one line to scroll time_step doesn't matter
  if lines_to_scroll < 1 then
    return 1000
  end
  local lines_range = math.abs(self.lines)
  local time_step
  -- If not yet in range return average time-step
  if not ef then
    time_step = math.floor(self.opts.duration / (lines_range - 1) + 0.5)
  elseif lines_to_scroll >= lines_range then
    time_step = math.floor(self.opts.duration * ef(1 / lines_range) + 0.5)
  else
    local x1 = (lines_range - lines_to_scroll) / lines_range
    local x2 = (lines_range - lines_to_scroll + 1) / lines_range
    time_step = math.floor(self.opts.duration * (ef(x2) - ef(x1)) + 0.5)
  end
  if time_step == 0 then
    time_step = 1
  end
  return time_step
end

---scroll one line in the given direction
---@param lines_to_scroll integer
---@param scroll_window boolean
---@param scroll_cursor boolean
---@return boolean
function scroll:scroll_one_line(lines_to_scroll, scroll_window, scroll_cursor)
  if lines_to_scroll == 0 then
    error("lines_to_scroll cannot be zero")
  end
  local initial_winline = vim.api.nvim_win_call(self.opts.winid, vim.fn.winline)
  local initial_cursor_line = vim.api.nvim_win_get_cursor(self.opts.winid)[1]
  local cursor_scroll_cmd = lines_to_scroll > 0 and "gj" or "gk"
  local cursor_scroll_args = scroll_cursor and cursor_scroll_cmd or ""
  local window_scroll_cmd = lines_to_scroll > 0 and ctrl_e or ctrl_y
  local window_scroll_args = scroll_window and window_scroll_cmd or ""
  local scroll_args = window_scroll_args .. cursor_scroll_args
  local one_line_scroll = create_scroll_func(scroll_args, self.opts.winid)
  local success, _ = pcall(one_line_scroll) ---@diagnostic disable-line
  if not success then
    return false
  end
  local scrolled_lines = lines_to_scroll > 0 and 1 or -1

  if scroll_cursor and scroll_window then
    -- Correct for wrapped lines
    local winline = vim.api.nvim_win_call(self.opts.winid, vim.fn.winline)
    local lines_behind = winline - self.initial_cursor_win_line
    if lines_to_scroll > 0 then
      lines_behind = -lines_behind
    end
    if lines_behind > 0 then
      local cursor_args = string.rep(cursor_scroll_cmd, lines_behind)
      local catchup_scroll = create_scroll_func(cursor_args, self.opts.winid)
      local success, _ = pcall(catchup_scroll) ---@diagnostic disable-line
      if not success then
        return false
      end
    end
  end

  -- If the cursor is still on the same line we can use the change in window line
  -- to calculate the lines we have scrolled more accurately (not affected by wrapped lines)
  local cursor_line = vim.api.nvim_win_get_cursor(self.opts.winid)[1]
  if cursor_line == initial_cursor_line  then
    local final_winline = vim.api.nvim_win_call(self.opts.winid, vim.fn.winline)
    scrolled_lines = initial_winline - final_winline
  end

  -- If we have past our target line (e.g. when forced by  wrapped lines) set lines_to_scroll
  -- to 1 to trigger scroll:tear_down(). Otherwise it will start scrolling backwards and
  -- potentially run into an infinite loop
  local new_relative_line = self.relative_line + scrolled_lines
  local new_lines_to_scroll = self.target_line - new_relative_line
  local target_overshot = lines_to_scroll * new_lines_to_scroll < 0
  if target_overshot then
    self.relative_line = self.target_line
  else
    self.relative_line = self.relative_line + scrolled_lines
  end
  return true
end

return scroll
