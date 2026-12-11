-- Public entry point. Mappings and integrations call the helpers in this
-- module. Relative motions request rows, while jumps animate a saved view.
if vim.fn.has("nvim-0.12") == 0 then
  error("neoscroll.nvim requires Neovim 0.12.0 or later", 0)
end

local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local logic = require("neoscroll.logic")
local animations = require("neoscroll.scroll")


-- Colorscheme changes can clear the transparent highlight used by guicursor.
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

-- Leaving a window cancels its motion. WinClosed also catches a background
-- preview that disappears without ever receiving focus.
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

local function is_float(n)
  return math.floor(math.abs(n)) ~= math.abs(n)
end

-- Round fractional window distances symmetrically. Even a tiny nonzero
-- fraction should move one row in a short split.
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

---@class neoscroll.MotionOpts
---@field winid? integer Target window ID. Zero or omission selects the current window.
---@field easing? neoscroll.Easing Overrides the configured curve for this motion.
---@field info? any Value passed to pre_hook and post_hook.

---@class neoscroll.ScrollOpts: neoscroll.MotionOpts
---@field duration? number Requested animation time in milliseconds, before duration_multiplier.
---@field move_cursor? boolean Move the cursor with the viewport. Defaults to true.

---Scroll by signed rows (integer) or a proportion of the target height (non-integer).
---@overload fun(lines: number, opts: neoscroll.ScrollOpts)
---@param lines number
---@param move_cursor? boolean|neoscroll.ScrollOpts Legacy callers pass the cursor flag here.
---@param duration? number
---@param easing? neoscroll.Easing
---@param info? any
---@param winid? integer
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

---@type neoscroll.ScrollOpts
local default_scroll_opts = {
  move_cursor = true,
  duration = 250,
  winid = 0,
}

---Start a relative scroll or retarget the active one in the same window.
---@param lines number
---@param opts neoscroll.ScrollOpts
function neoscroll.new_scroll(lines, opts)
  if lines == 0 then
    return
  end
  opts = vim.tbl_deep_extend("force", default_scroll_opts, opts or {})
  -- In the Neovim API, 0 means the window that is current at the time of the
  -- call. Keep its actual ID so later frames still address the same split.
  local winid = opts.winid == 0 and vim.api.nvim_get_current_win() or opts.winid
  if not vim.api.nvim_win_is_valid(winid) then return end
  opts.winid = winid
  local scroll = animations.get(winid)
  -- Relative input can extend an existing row target. A saved-view motion
  -- (kind is set) or a change to move_cursor needs a fresh session.
  if scroll and (not scroll:valid() or scroll.kind or scroll.opts.move_cursor ~= opts.move_cursor) then
    scroll:tear_down()
    -- A post-hook may already have started a newer motion.
    if animations.get(winid) then return end
    scroll = nil
  end
  scroll = scroll or animations.new(winid)
  scroll.opts = opts
  scroll.opts.duration = config.duration_multiplier * scroll.opts.duration
  if is_float(lines) then
    lines = get_lines_from_win_fraction(lines, scroll.opts.winid)
  end
  local remaining = scroll:lines_to_scroll()
  if remaining * lines < 0 and math.abs(remaining) > math.abs(lines) then
    -- Reverse input brakes the current scroll over at most one keypress.
    scroll.target_line = scroll.relative_line - lines
  elseif math.abs(remaining) > 5 * math.abs(lines) or scroll.continuous_scroll then
    -- Bound the queued distance during key repeat so scrolling winds down
    -- soon after the user releases the key.
    scroll.continuous_scroll = true
    scroll.target_line = scroll.relative_line + 2 * lines
  else
    scroll.target_line = scroll.target_line + lines
  end
  -- Anchor the cursor to a screen row while the view moves. Near a margin,
  -- use the row Neovim allows under 'scrolloff'.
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
    -- Move the first row immediately. Later frames catch up to elapsed time,
    -- yielding after 4 ms of row operations so input can run between batches.
    local due = math.min(distance, 1 + math.floor((distance - 1) * progress))
    local deadline = vim.uv.hrtime() + 4000000
    while math.abs(scroll.relative_line - origin) < due do
      local left = scroll:lines_to_scroll()
      -- Even within one frame, a single step can expose EOF or put the
      -- cursor inside 'scrolloff'. Recheck before issuing the next motion.
      local geometry = window.get_data(winid)
      local move_window, move_cursor = logic.who_scrolls(geometry, opts.move_cursor, left)
      if not (move_window or move_cursor) or not scroll:scroll_one_line(left, move_window, move_cursor) then
        return false
      end
      if not scroll.session or vim.uv.hrtime() >= deadline then break end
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

---@class neoscroll.PageOpts: neoscroll.MotionOpts
---@field duration? number Requested time in milliseconds.
---@field center? boolean Override center_half_page for CTRL-U and CTRL-D.

local function page(opts, direction, half)
  opts = vim.tbl_extend("force", opts or {}, { move_cursor = true })
  local winid = opts.winid or 0
  if not vim.api.nvim_win_is_valid(winid) then return end
  local center = opts.center
  if center == nil then center = config.center_half_page end
  -- Inside a screenful of one wrapped line, native half pages account for the
  -- partially displayed top row and the smoothscroll marker.
  local wrapped_page = false
  if half and not center and vim.wo[winid].smoothscroll and vim.wo[winid].wrap then
    wrapped_page = window.call(winid, function()
      return vim.fn.winsaveview().skipcol > 0 or vim.fn.line("w0") == vim.fn.line("w$")
    end)
  end
  if half and (center or wrapped_page) then
    local key = direction > 0 and "<C-d>" or "<C-u>"
    local count = vim.v.count > 0 and tostring(vim.v.count) or ""
    local keys = count .. vim.keycode(key) .. (center and "zz" or "")
    require("neoscroll.view").move(keys, opts, center and key .. "zz" or key)
    return
  end
  local lines = half and vim.wo[winid].scroll or vim.api.nvim_win_get_height(winid)
  neoscroll.scroll(direction * lines, opts)
end

---@param opts? neoscroll.PageOpts
function neoscroll.ctrl_u(opts) page(opts, -1, true) end
---@param opts? neoscroll.PageOpts
function neoscroll.ctrl_d(opts) page(opts, 1, true) end
---@param opts? neoscroll.PageOpts
function neoscroll.ctrl_b(opts) page(opts, -1, false) end
---@param opts? neoscroll.PageOpts
function neoscroll.ctrl_f(opts) page(opts, 1, false) end

---@class neoscroll.AlignOpts: neoscroll.MotionOpts
---@field half_win_duration? number Time in milliseconds for half a window of travel.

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
  -- The gap between the cursor's current and desired screen rows is how
  -- far to move the viewport. Longer gaps get proportionally more time.
  local row = math.ceil(data.window_height / 2)
  if command == "zt" then row = data.scrolloff + 1 end
  if command == "zb" then row = data.window_height - data.scrolloff end
  local lines = data.cursor_win_line - row
  local duration = (opts.half_win_duration or 250) * math.abs(lines) / (data.window_height / 2)
  neoscroll.scroll(lines, {
    duration = duration, move_cursor = false, easing = opts.easing, info = opts.info, winid = winid,
  })
end

---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zt(...) align("zt", ...) end
---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zz(...) align("zz", ...) end
---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zb(...) align("zb", ...) end

---@class neoscroll.JumpOpts: neoscroll.MotionOpts
---@field count? integer Destination line. The mapped command uses v:count by default.
---@field duration? number Time in milliseconds, independent of jump distance.
---@field half_win_duration? number Legacy fallback for duration.

local function jump(command, opts, easing, info, winid)
  if type(opts) ~= "table" then
    opts = { duration = opts, easing = easing, info = info, winid = winid }
  end
  local count = opts.count or vim.v.count
  -- An absent count must stay absent. In particular, G means the last line
  -- and 1G means the first.
  local keys = (count > 0 and tostring(count) or "") .. command
  require("neoscroll.view").move(keys, {
    duration = opts.duration or opts.half_win_duration or 250,
    easing = opts.easing, info = opts.info, winid = opts.winid, move_cursor = true,
  }, "jump")
end

---@overload fun(opts?: neoscroll.JumpOpts)
function neoscroll.G(...) jump("G", ...) end
---@overload fun(opts?: neoscroll.JumpOpts)
function neoscroll.gg(...) jump("gg", ...) end

---Telescope previewer callback. Copy the shared options before adding this
---picker's window ID so simultaneous pickers can target different previews.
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
  ["G"]     = function() neoscroll.G({duration = 250}) end;
  ["gg"]    = function() neoscroll.gg({duration = 250}) end;
}
-- stylua: ignore end

---Reject unknown built-in keys before installing any mappings.
---@param mappings string[]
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

---Apply configuration and install mappings and commands. See :help neoscroll-options.
---@param custom_opts? neoscroll.Config
function neoscroll.setup(custom_opts)
  custom_opts = custom_opts or {}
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
  -- Older configurations may still invoke this spelling.
  vim.cmd("command! NeoscrollDisablGlobalePM let g:neoscroll_performance_mode = v:false")
  if config.performance_mode then
    vim.g.neoscroll_performance_mode = true
  end
end

return neoscroll
