-- setup() publishes settings here. The defaults also describe the options
-- accepted by the public API for editors with Lua language server support.
local config = {}

---@alias neoscroll.Easing "linear"|"quadratic"|"cubic"|"quartic"|"quintic"|"circular"|"sine"

---@class neoscroll.Config
---@field mappings? string[] Built-in keys to install on setup. Include "gg" and "G" to enable jumps.
---@field hide_cursor? boolean Hide the cursor during cursor-moving animations.
---@field stop_eof? boolean Stop the viewport when the end of the buffer is visible.
---@field respect_scrolloff? boolean Stop cursor movement at the scrolloff margin near buffer boundaries.
---@field cursor_scrolls_alone? boolean Let the cursor continue after the viewport stops.
---@field center_half_page? boolean Center the destination of CTRL-D and CTRL-U.
---@field duration_multiplier? number Scale all motion durations.
---@field performance_mode? boolean Enable temporary suspension of highlighting globally.
---@field easing? neoscroll.Easing Default curve for elapsed-time progress.
---@field ignored_events? string[] Temporarily add these events to the global 'eventignore'.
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
  for key, value in pairs(custom_opts) do
    config.opts[key] = value
  end
end

-- Legacy mappings store positional Lua arguments as expression strings.
-- Build the command now so window-dependent expressions such as
-- vim.wo.scroll are evaluated when the user presses the key.
local function map_key(key, func, args)
  local args_str = table.concat(args, ", ")
  local prefix = [[lua require('neoscroll').]]
  local lua_cmd = prefix .. func .. "(" .. args_str .. ")"
  local cmd = "<cmd>" .. lua_cmd .. "<CR>"
  local opts = { silent = true, noremap = true }
  vim.api.nvim_set_keymap("n", key, cmd, opts)
  vim.api.nvim_set_keymap("x", key, cmd, opts)
end

config.mappings_warning = true
---Register the legacy {function, arguments} mapping format.
---@deprecated Use vim.keymap.set with the public motion helpers.
function config.set_mappings(custom_mappings)
  if config.mappings_warning then
    local old_sig = "scroll(lines, move_cursor, time[, easing])"
    local new_sig = "scroll(lines, opts)"
    local custom_mappings_url = [[https://github.com/karb94/neoscroll.nvim?tab=readme-ov-file#custom-mappings]]
    local warning_msg = "Neoscroll: set_mappings() is deprecated. " ..
    "Use `:help neoscroll-helper-functions` to construct custom mappings. " ..
    "Examples are provided in the 'Custom mappings' section of the README."
    vim.notify(warning_msg, vim.log.levels.WARN, {title = 'Neoscroll'})
    config.mappings_warning = false
  end
  for key, val in pairs(custom_mappings) do
    map_key(key, val[1], val[2])
  end
end

return config
