-- setup() publishes settings here. The defaults also describe the options
-- accepted by the public API for editors with Lua language server support.
local config = {}

---@alias neoscroll.Easing "linear"|"quadratic"|"cubic"|"quartic"|"quintic"|"circular"|"sine"|fun(progress:number):number
---@class neoscroll.Timing
---@field duration number Requested milliseconds before scaling.
---@field distance number Absolute distance in rows, estimated for native destinations.
---@field winid integer
---@field height integer
---@field kind string
---@field repeats integer Consecutive retargets in the same direction.
---@alias neoscroll.Duration number|fun(context:neoscroll.Timing):number

---@class neoscroll.Config
---@field mappings? string[] Built-in keys to install on setup. Include "gg" and "G" to enable jumps.
---@field hide_cursor? boolean Hide the cursor during cursor-moving animations.
---@field stop_eof? boolean Stop the viewport when the end of the buffer is visible.
---@field respect_scrolloff? boolean Stop cursor movement at the scrolloff margin near buffer boundaries.
---@field cursor_scrolls_alone? boolean Let the cursor continue after the viewport stops.
---@field center_half_page? boolean Center the destination of CTRL-D and CTRL-U.
---@field reduced_motion? boolean Complete motions synchronously without intermediate frames.
---@field duration? fun(context:neoscroll.Timing):number Global duration policy.
---@field repeat_acceleration? number Speed increase per repeat, capped at twice the speed.
---@field duration_multiplier? number Scale all motion durations.
---@field performance_mode? boolean Enable temporary suspension of highlighting globally.
---@field easing? neoscroll.Easing Default curve for elapsed-time progress.
---@field ignored_events? string[] Temporarily add these events to the target's 'eventignorewin'.
---@field pre_hook? fun(info: any) Called when an animation starts.
---@field post_hook? fun(info: any) Called after the animation releases its editor state.
---@field telescope_scroll_opts? neoscroll.ScrollOpts The previewer supplies the target window.
config.default_options = {
  mappings = { "<C-u>", "<C-d>", "<C-b>", "<C-f>", "<C-y>", "<C-e>", "zt", "zz", "zb" },
  hide_cursor = true,
  stop_eof = true,
  respect_scrolloff = false,
  cursor_scrolls_alone = true,
  center_half_page = false,
  reduced_motion = false,
  repeat_acceleration = 0.25,
  duration_multiplier = 1.0,
  performance_mode = false,
  easing = "linear",
  ignored_events = {'WinScrolled', 'CursorMoved'},
  telescope_scroll_opts = { duration = 250 },
}

config.opts = vim.deepcopy(config.default_options)

-- Other modules keep a reference to opts. Update its fields in place so a
-- later setup() is visible to those modules. List-valued options replace lists.
---@param custom_opts neoscroll.Config
function config.set_options(custom_opts)
  -- Do not reset a command override when setup only changes unrelated fields.
  if custom_opts.performance_mode ~= nil then
    vim.g.neoscroll_performance_mode = custom_opts.performance_mode
  end
  for key, value in pairs(custom_opts) do
    if key == "easing_function" then key = "easing" end
    config.opts[key] = value
  end
end

---Register the legacy {function, arguments} mapping format.
---@deprecated Use vim.keymap.set with the public motion helpers.
function config.set_mappings(custom_mappings)
  vim.notify_once(
    "Neoscroll: set_mappings() is deprecated. See `:help neoscroll-helper-functions` for custom mappings.",
    vim.log.levels.WARN,
    { title = "Neoscroll" }
  )
  for key, mapping in pairs(custom_mappings) do
    -- Legacy arguments are expressions such as vim.wo.scroll. Evaluate them
    -- in the window where the key is pressed.
    local args = table.concat(mapping[2], ", ")
    local cmd = ("<cmd>lua require('neoscroll').%s(%s)<CR>"):format(mapping[1], args)
    vim.keymap.set({ "n", "x" }, key, cmd, { silent = true })
  end
end

return config
