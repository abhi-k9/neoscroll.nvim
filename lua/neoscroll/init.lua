local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local logic = require("neoscroll.logic")
local animations = require("neoscroll.scroll")


-- Highlight group to hide the cursor
local hl_callback = function()
  vim.api.nvim_set_hl(
    0,
    "NeoscrollHiddenCursor",
    { reverse = true, blend = 100 }
  )
end
hl_callback()
local cursor_group = vim.api.nvim_create_augroup("NeoscrollHiddenCursor", {})
vim.api.nvim_create_autocmd(
  { "ColorScheme" },
  { group = cursor_group, callback = hl_callback }
)

-- Stop scrolling when changing window focus
local teardown_group = vim.api.nvim_create_augroup("NeoscrollTearDown", {})
local function stop_window(winid)
  local animation = animations.get(winid)
  if animation then animation:tear_down() end
end
vim.api.nvim_create_autocmd("WinLeave", {
  group = teardown_group,
  callback = function() stop_window(vim.api.nvim_get_current_win()) end,
})
vim.api.nvim_create_autocmd("WinClosed", {
  group = teardown_group,
  callback = function(event) stop_window(tonumber(event.match)) end,
})

-- Helper function to check if a number is a float
local function is_float(n)
  return math.floor(math.abs(n)) ~= math.abs(n)
end

-- Transforms fraction of window to number of lines
local function get_lines_from_win_fraction(fraction, winid)
  local height_fraction = fraction * vim.api.nvim_win_get_height(winid)
  local lines
  if height_fraction < 0 then
    lines = -math.floor(math.abs(height_fraction) + 0.5)
  else
    lines = math.floor(height_fraction + 0.5)
  end
  if lines == 0 then
    return fraction < 0 and -1 or 1
  end
  return lines
end

local neoscroll = {}
neoscroll.signature_warning = true

---@param lines number
---@param move_cursor boolean | nil | table Scroll the window and the cursor simultaneously
---@param duration number | nil Duration of the animation in milliseconds
---@param easing string | nil Easing function to smooth the animation
---@param info table | nil
---@param winid integer | nil ID of the window to scroll
function neoscroll.scroll(lines, move_cursor, duration, easing, info, winid)
  local opts
  if type(move_cursor) == "table" then
    opts = move_cursor
  else
    if neoscroll.signature_warning then
      local old_sig = "scroll(lines, move_cursor, time[, easing])"
      local new_sig = "scroll(lines, opts)"
      local warning_msg = "Neoscroll: the function signature " ..
        old_sig .. " is deprecated in favour of the new " ..
      new_sig .. " signature. Run `help neoscroll.scroll()` for more info"
      vim.notify(warning_msg, vim.log.levels.WARN, {title = 'Neoscroll'})
      neoscroll.signature_warning = false
    end
    opts = {
      move_cursor = move_cursor,
      duration = duration,
      easing = easing,
      info = info,
      winid = winid,
    }
  end
  neoscroll.new_scroll(lines, opts)
end

---@class ScrollOpts
---@field move_cursor boolean | nil Scroll the window and the cursor simultaneously
---@field duration number | nil Duration of the animation in milliseconds
---@field easing string | nil Easing function to smooth the animation
---@field info table | nil
---@field winid integer | nil ID of the window to scroll
local default_scroll_opts = {
  move_cursor = true,
  duration = 250,
  winid = 0,
}

---Scrolling function
---@param lines number Number of lines to scroll or fraction of window to scroll
---@param opts ScrollOpts Scroll options
function neoscroll.new_scroll(lines, opts)
  if lines == 0 then
    return
  end
  opts = vim.tbl_deep_extend("force", default_scroll_opts, opts or {})
  local winid = opts.winid == 0 and vim.api.nvim_get_current_win() or opts.winid
  if not vim.api.nvim_win_is_valid(winid) then return end
  opts.winid = winid
  local scroll = animations.get(winid)
  if scroll and (not scroll:valid() or scroll.kind or scroll.opts.move_cursor ~= opts.move_cursor) then
    scroll:tear_down()
    -- A post-hook may already have started a newer motion.
    if animations.get(winid) then return end
    scroll = nil
  end
  scroll = scroll or animations.new(winid)
  scroll.opts = opts
  -- Modify animation duration globally
  scroll.opts.duration = config.duration_multiplier * scroll.opts.duration
  -- If lines is a fraction of the window transform it to lines
  if is_float(lines) then
    lines = get_lines_from_win_fraction(lines, scroll.opts.winid)
  end
  local remaining = scroll:lines_to_scroll()
  if remaining * lines < 0 and math.abs(remaining) > math.abs(lines) then
    -- Reverse input brakes the current scroll over at most one keypress.
    scroll.target_line = scroll.relative_line - lines
  elseif math.abs(remaining) > 5 * math.abs(lines) or scroll.continuous_scroll then
    scroll.continuous_scroll = true
    scroll.target_line = scroll.relative_line + 2 * lines
  else
    scroll.target_line = scroll.target_line + lines
  end
  -- cursor_win_line is used in scroll:scroll_one_line() to check that the cursor remains
  -- in the same window line and we correct for it on the fly if required
  -- This is only relevant when both window_scrolls and cursor_scrolls are true
  local data = window.get_data(scroll.opts.winid)
  local half_window = math.floor(data.window_height / 2)
  if data.scrolloff >= half_window then
    scroll.initial_cursor_win_line = half_window
  elseif data.win_lines_above_cursor <= data.scrolloff then
    scroll.initial_cursor_win_line = data.scrolloff + 1
  elseif data.win_lines_below_cursor <= data.scrolloff then
    scroll.initial_cursor_win_line = data.window_height - data.scrolloff
  else
    scroll.initial_cursor_win_line = data.cursor_win_line
  end
  if scroll:lines_to_scroll() == 0 then scroll:tear_down(); return end
  local origin = scroll.relative_line
  local distance = math.abs(scroll:lines_to_scroll())
  local function frame(progress)
    local due = math.min(distance, 1 + math.floor((distance - 1) * progress))
    local deadline = vim.loop.hrtime() + 4000000
    while math.abs(scroll.relative_line - origin) < due do
      local left = scroll:lines_to_scroll()
      local geometry = window.get_data(winid)
      local move_window, move_cursor = logic.who_scrolls(geometry, opts.move_cursor, left)
      if not (move_window or move_cursor) or not scroll:scroll_one_line(left, move_window, move_cursor) then
        return false
      end
      if not scroll.session or vim.loop.hrtime() >= deadline then break end
    end
    return scroll:lines_to_scroll() ~= 0
  end
  local function start()
    if not scroll.session then
      local move_window, move_cursor = logic.who_scrolls(data, opts.move_cursor, lines)
      if not (move_window or move_cursor) then return end
      scroll:set_up()
    end
    if scroll.session then scroll:animate(opts.duration, opts.easing, frame) end
  end
  local ok, err = pcall(start)
  if not ok then
    scroll:tear_down()
    error(err)
  end
end

local function page(opts, direction, half)
  opts = vim.tbl_extend("force", opts or {}, { move_cursor = true })
  local winid = opts.winid or 0
  if not vim.api.nvim_win_is_valid(winid) then return end
  local center = opts.center
  if center == nil then center = config.center_half_page end
  -- Inside a screenful of one wrapped line, native half pages account for the
  -- partially displayed top row and the smoothscroll marker.
  local wrapped_page = false
  if half and not center and vim.fn.exists("+smoothscroll") == 1 and vim.wo[winid].smoothscroll and vim.wo[winid].wrap then
    wrapped_page = window.call(winid, function()
      return vim.fn.winsaveview().skipcol > 0 or vim.fn.line("w0") == vim.fn.line("w$")
    end)
  end
  if half and (center or wrapped_page) then
    local key = direction > 0 and "<C-d>" or "<C-u>"
    local count = vim.v.count > 0 and tostring(vim.v.count) or ""
    local keys = count .. vim.api.nvim_replace_termcodes(key, true, false, true) .. (center and "zz" or "")
    require("neoscroll.view").move(keys, opts, center and key .. "zz" or key)
    return
  end
  local lines = half and vim.wo[winid].scroll or vim.api.nvim_win_get_height(winid)
  neoscroll.scroll(direction * lines, opts)
end

function neoscroll.ctrl_u(opts) page(opts, -1, true) end
function neoscroll.ctrl_d(opts) page(opts, 1, true) end
function neoscroll.ctrl_b(opts) page(opts, -1, false) end
function neoscroll.ctrl_f(opts) page(opts, 1, false) end

---@class Zopts
---@field half_win_duration number Duration of the animation in milliseconds
---@field easing string | nil Easing function to smooth the animation
---@field info table | nil
---@field winid integer | nil ID of the window to scroll

local function align(command, opts, easing, info, winid)
  if type(opts) ~= "table" then
    local warning = command .. "_warning"
    if neoscroll[warning] ~= false then
      vim.notify("Neoscroll: use " .. command .. "({ half_win_duration = ms })", vim.log.levels.WARN)
      neoscroll[warning] = false
    end
    opts = { half_win_duration = opts, easing = easing, info = info, winid = winid }
  end
  winid = opts.winid or 0
  if not vim.api.nvim_win_is_valid(winid) then return end
  local data = window.get_data(winid)
  local row = math.ceil(data.window_height / 2)
  if command == "zt" then row = data.scrolloff + 1 end
  if command == "zb" then row = data.window_height - data.scrolloff end
  local lines = data.cursor_win_line - row
  local duration = (opts.half_win_duration or 250) * math.abs(lines) / (data.window_height / 2)
  neoscroll.scroll(lines, {
    duration = duration, move_cursor = false, easing = opts.easing, info = opts.info, winid = winid,
  })
end

function neoscroll.zt(...) align("zt", ...) end
function neoscroll.zz(...) align("zz", ...) end
function neoscroll.zb(...) align("zb", ...) end

---G emulation
---@param half_win_duration number | Zopts Duration of the animation for a scroll of half a window
---@param easing string | nil Easing function to smooth the animation
---@param info table | nil
function neoscroll.G(half_win_duration, easing, info, winid)
  if type(half_win_duration) == "table" then
    local zopts = half_win_duration
    half_win_duration = zopts.half_win_duration
    easing = zopts.easing
    winid = zopts.winid
    info = zopts.info or {}
  end
  local lines = window.get_lines_below(vim.fn.line("w$"))
  local window_height = vim.fn.winheight(0)
  local duration = math.floor(half_win_duration * (math.abs(lines) / (window_height / 2)) + 0.5)
  info.G = true
  local opts = {
    move_cursor = true,
    duration = duration,
    easing_name = easing,
    winid = winid,
    info = info,
  }
  neoscroll.scroll(lines, opts)
end

---gg emulation
---@param half_win_duration number | Zopts Duration of the animation for a scroll of half a window
---@param easing_name string | nil Easing function to smooth the animation
---@param info table | nil
function neoscroll.gg(half_win_duration, easing, info, winid)
  if type(half_win_duration) == "table" then
    local zopts = half_win_duration
    half_win_duration = zopts.half_win_duration
    easing = zopts.easing
    winid = zopts.winid
    info = zopts.info
  end
  local lines = window.get_lines_above(vim.fn.line("w0"))
  local window_height = vim.fn.winheight(winid)
  local cursor_win_line = vim.fn.winline()
  lines = -lines - cursor_win_line
  local duration = math.floor(half_win_duration * (math.abs(lines) / (window_height / 2)) + 0.5)
  local opts = {
    move_cursor = true,
    duration = duration,
    easing = easing,
    winid = winid,
    info = info,
  }
  neoscroll.scroll(lines, opts)
end

neoscroll.telescope_scroll_fn = function(self, direction)
  if not self.state then
    return
  end
  local opts = {}
  for k, v in pairs(config.telescope_scroll_opts) do
    opts[k] = v
  end
  opts.winid = self.state.winid
  neoscroll.scroll(direction, opts)
end

-- stylua: ignore start
local function_mappings = {
  ["<C-u>"] = function() neoscroll.ctrl_u({duration = 250}) end;
  ["<C-d>"] = function() neoscroll.ctrl_d({duration = 250}) end;
  ["<C-b>"] = function() neoscroll.ctrl_b({duration = 450}) end;
  ["<C-f>"] = function() neoscroll.ctrl_f({duration = 450}) end;
  ["<C-y>"] = function() neoscroll.scroll(-0.1, { move_cursor=false; duration = 100}) end;
  ["<C-e>"] = function() neoscroll.scroll(0.1, {move_cursor=false; duration = 100}) end;
  ["zt"]    = function() neoscroll.zt({half_win_duration = 250}) end;
  ["zz"]    = function() neoscroll.zz({half_win_duration = 250}) end;
  ["zb"]    = function() neoscroll.zb({half_win_duration = 250}) end;
  ["G"]     = function() neoscroll.G({half_win_duration = 250}) end;
  ["gg"]    = function() neoscroll.gg({half_win_duration = 250}) end;
}
-- stylua: ignore end

---Checks that the mappings supplied exists in function_mappings
---@param mappings table
local function validate_mappings(mappings)
  for _, keymap_key in ipairs(mappings) do
    if function_mappings[keymap_key] == nil then
      error(
        "'" .. keymap_key .. "' " ..
        "is not part of Neoscroll default mappings.\n" ..
        "See `:help neoscroll-default-mappings` for a list of available mappings\n" ..
        "or create your custom mappings using `:help neoscroll-functions` " ..
        "(see the README for some examples on how to do this)"
      )
    end
  end
end

function neoscroll.setup(custom_opts)
  custom_opts = custom_opts or {}
  -- Validate supplied mappings
  if custom_opts.mappings ~= nil then
      validate_mappings(custom_opts.mappings)
  end
  require("neoscroll.config").set_options(custom_opts)
  local modes = { "n", "v", "x" }
  for _, key in ipairs(config.mappings) do
    vim.keymap.set(modes, key, function_mappings[key])
  end
  vim.cmd("command! NeoscrollEnablePM let b:neoscroll_performance_mode = v:true")
  vim.cmd("command! NeoscrollDisablePM let b:neoscroll_performance_mode = v:false")
  vim.cmd("command! NeoscrollEnableBufferPM let b:neoscroll_performance_mode = v:true")
  vim.cmd("command! NeoscrollDisableBufferPM let b:neoscroll_performance_mode = v:false")
  vim.cmd("command! NeoscrollEnableGlobalPM let g:neoscroll_performance_mode = v:true")
  vim.cmd("command! NeoscrollDisableGlobalePM let g:neoscroll_performance_mode = v:false")
  ---@type deprecated
  vim.cmd("command! NeoscrollDisablGlobalePM let g:neoscroll_performance_mode = v:false")
  if config.performance_mode then
    vim.g.neoscroll_performance_mode = true
  end
end

return neoscroll
