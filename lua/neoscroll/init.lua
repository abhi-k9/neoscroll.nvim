-- Public entry point. Mappings and integrations call the helpers in this
-- module. Relative motions request rows, while jumps animate a saved view.
if vim.fn.has("nvim-0.12") == 0 then
  error("neoscroll.nvim requires Neovim 0.12.0 or later", 0)
end

local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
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
local neoscroll = {}

local function current_motion(winid)
  if not winid or winid == 0 then winid = vim.api.nvim_get_current_win() end
  return animations.get(winid)
end

---Whether a motion is active in this window, including during its pre-hook.
---@param winid? integer
---@return boolean
function neoscroll.is_scrolling(winid)
  return current_motion(winid) ~= nil
end

---Cancel at the current position. Calling stop again is harmless.
---@param winid? integer
---@return boolean stopped
function neoscroll.stop(winid)
  local animation = current_motion(winid)
  if not animation then return false end
  animation:tear_down()
  return true
end

-- Cancel before the next key can edit text. The frame guard also covers
-- suppressed events and calls made from custom mappings.
vim.api.nvim_create_autocmd("ModeChanged", {
  group = teardown_group,
  callback = function()
    if not window.can_move(0) then neoscroll.stop() end
  end,
})
vim.api.nvim_create_autocmd({ "WinLeave", "InsertEnter", "BufWinLeave" }, {
  group = teardown_group,
  callback = function() neoscroll.stop() end,
})
vim.api.nvim_create_autocmd("WinClosed", {
  group = teardown_group,
  callback = function(event) neoscroll.stop(tonumber(event.match)) end,
})

---@class neoscroll.MotionOpts
---@field winid? integer Target window ID. Zero or omission selects the current window.
---@field easing? neoscroll.Easing Overrides the configured curve for this motion.
---@field info? any Value passed to pre_hook and post_hook.

---@class neoscroll.ScrollOpts: neoscroll.MotionOpts
---@field duration? neoscroll.Duration Requested animation time in milliseconds, before duration_multiplier.
---@field cursor_only? boolean Use gj/gk and let Neovim keep the cursor visible.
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
  if type(move_cursor) == "table" then
    return neoscroll.new_scroll(lines, move_cursor)
  end
  vim.notify_once(
    "Neoscroll: positional scroll arguments are deprecated. See `:help neoscroll.scroll()` for scroll(lines, opts).",
    vim.log.levels.WARN,
    { title = "Neoscroll" }
  )
  neoscroll.new_scroll(lines, {
    move_cursor = move_cursor,
    duration = duration,
    easing = easing,
    info = info,
    winid = winid,
  })
end

neoscroll.new_scroll = require("neoscroll.relative").move

---@class neoscroll.PageOpts: neoscroll.MotionOpts
---@field duration? neoscroll.Duration Requested time in milliseconds.
---@field count? integer Native page count. Defaults to the mapping count.
---@field center? boolean Override center_half_page for CTRL-U and CTRL-D.

local function page(opts, direction, half)
  opts = vim.tbl_extend("force", opts or {}, { move_cursor = true })
  local winid = opts.winid or 0
  if not window.can_move(winid) then return end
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
  -- Native counted half pages also update the window's 'scroll' option.
  local count = opts.count or 0
  if count > 0 or (half and (center or wrapped_page)) then
    local key = direction > 0 and "<C-f>" or "<C-b>"
    if half then key = direction > 0 and "<C-d>" or "<C-u>" end
    local suffix = half and center and "zz" or ""
    local keys = (count > 0 and tostring(count) or "") .. vim.keycode(key) .. suffix
    require("neoscroll.view").move(keys, opts, key .. suffix)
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
---@field count? integer Optional line to align.
---@field half_win_duration? number Time in milliseconds for half a window of travel.

local function align(command, opts, easing, info, winid)
  if type(opts) ~= "table" then
    vim.notify_once("Neoscroll: use " .. command .. "({ half_win_duration = ms })", vim.log.levels.WARN)
    opts = { half_win_duration = opts, easing = easing, info = info, winid = winid }
  end
  -- Alignment is an absolute destination. Adding relative distances would
  -- overshoot under key repeat and can run for seconds with scrolloff=999.
  local count = opts.count or 0
  local keys = (count > 0 and tostring(count) or "") .. command
  local motion = vim.tbl_extend("force", opts, { move_cursor = count > 0 })
  require("neoscroll.view").move(keys, motion, "align")
end

---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zt(...) align("zt", ...) end
---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zz(...) align("zz", ...) end
---@overload fun(opts: neoscroll.AlignOpts)
function neoscroll.zb(...) align("zb", ...) end

---@class neoscroll.JumpOpts: neoscroll.MotionOpts
---@field count? integer Destination line. The mapped command uses v:count by default.
---@field duration? neoscroll.Duration Time in milliseconds, independent of jump distance.
---@field half_win_duration? number Legacy fallback for duration.

local function jump(command, opts, easing, info, winid)
  if type(opts) ~= "table" then
    opts = { duration = opts, easing = easing, info = info, winid = winid }
  end
  local count = opts.count or 0
  -- An absent count must stay absent. In particular, G means the last line
  -- and 1G means the first.
  local keys = (count > 0 and tostring(count) or "") .. command
  require("neoscroll.view").move(keys, {
    duration = opts.duration or opts.half_win_duration,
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
  if not (self.state and self.state.winid) then return end
  local opts = vim.tbl_extend("force", config.telescope_scroll_opts, { winid = self.state.winid })
  neoscroll.scroll(direction, opts)
end

local function viewport(key, distance)
  if vim.v.count == 0 then
    return neoscroll.scroll(distance, { move_cursor = false, duration = 100 })
  end
  local keys = tostring(vim.v.count) .. vim.keycode(key)
  require("neoscroll.view").move(keys, { move_cursor = false, duration = 100 }, key)
end

local function_mappings = {
  ["<C-u>"] = function() neoscroll.ctrl_u({ count = vim.v.count }) end,
  ["<C-d>"] = function() neoscroll.ctrl_d({ count = vim.v.count }) end,
  ["<C-b>"] = function() neoscroll.ctrl_b({ duration = 450, count = vim.v.count }) end,
  ["<C-f>"] = function() neoscroll.ctrl_f({ duration = 450, count = vim.v.count }) end,
  ["<C-y>"] = function() viewport("<C-y>", -0.1) end,
  ["<C-e>"] = function() viewport("<C-e>", 0.1) end,
  zt = function() neoscroll.zt({ count = vim.v.count }) end,
  zz = function() neoscroll.zz({ count = vim.v.count }) end,
  zb = function() neoscroll.zb({ count = vim.v.count }) end,
  G = function() neoscroll.G({ count = vim.v.count }) end,
  gg = function() neoscroll.gg({ count = vim.v.count }) end,
}

---Reject unknown built-in keys before installing any mappings.
---@param mappings string[]
local function validate_mappings(mappings)
  for _, key in ipairs(mappings) do
    if not function_mappings[key] then
      error(("Unknown Neoscroll mapping '%s'. See :help neoscroll-default-mappings " ..
        "or :help neoscroll-functions."):format(key))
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
  local modes = { "n", "x" }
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
