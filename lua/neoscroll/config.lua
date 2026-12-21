-- setup() publishes settings here. The defaults also describe the options
-- accepted by the public API for editors with Lua language server support.
local config = {}
local timing = require("neoscroll.timing")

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
---@field native_full_page? boolean Let Neovim resolve uncounted CTRL-F and CTRL-B.
---@field excluded_filetypes? string[] Use native mappings for these filetypes.
---@field excluded_buftypes? string[] Use native mappings for these buffer types.
---@field reduced_motion? boolean Complete motions synchronously without intermediate frames.
---@field duration? false|fun(context:neoscroll.Timing):number Global duration policy.
---@field repeat_acceleration? number Speed increase per repeat, capped at twice the speed.
---@field duration_multiplier? number Scale all motion durations.
---@field performance_mode? boolean Enable temporary suspension of highlighting globally.
---@field easing? neoscroll.Easing Default curve for elapsed-time progress.
---@field ignored_events? string[] Temporarily add these events to the target's 'eventignorewin'.
---@field pre_hook? false|fun(info: any) Called when an animation starts.
---@field post_hook? false|fun(info: any) Called after the animation releases its editor state.
---@field telescope_scroll_opts? neoscroll.ScrollOpts The previewer supplies the target window.
config.default_options = {
  mappings = { "<C-u>", "<C-d>", "<C-b>", "<C-f>", "<C-y>", "<C-e>", "zt", "zz", "zb" },
  hide_cursor = true,
  stop_eof = true,
  respect_scrolloff = false,
  cursor_scrolls_alone = true,
  center_half_page = false,
  native_full_page = false,
  reduced_motion = false,
  excluded_filetypes = {},
  excluded_buftypes = {},
  repeat_acceleration = 0.25,
  duration_multiplier = 1.0,
  performance_mode = false,
  easing = "linear",
  ignored_events = { "WinScrolled", "CursorMoved" },
  telescope_scroll_opts = { duration = 250 },
}

config.opts = vim.deepcopy(config.default_options)

local function nonnegative(value)
  return type(value) == "number" and value >= 0 and value < math.huge
end

local function string_list(value, name)
  assert(type(value) == "table" and vim.islist(value), name .. " must be a list")
  for _, item in ipairs(value) do
    assert(type(item) == "string", name .. " must contain strings")
  end
end

function config.validate_motion(opts)
  if opts.winid ~= nil then
    assert(nonnegative(opts.winid) and opts.winid % 1 == 0, "winid must be a nonnegative integer")
  end
  if opts.half_win_duration ~= nil then
    assert(nonnegative(opts.half_win_duration), "half_win_duration must be finite and nonnegative")
  end
  if opts.center ~= nil then
    vim.validate("center", opts.center, "boolean")
  end
  if opts.count ~= nil then
    assert(
      nonnegative(opts.count) and opts.count % 1 == 0 and opts.count <= 2147483647,
      "count must be a nonnegative integer up to 2147483647"
    )
  end
  if opts.duration ~= nil then
    assert(
      nonnegative(opts.duration) or type(opts.duration) == "function",
      "duration must be a nonnegative number or a callback"
    )
  end
  if opts.easing ~= nil then
    assert(timing.is_easing(opts.easing), "Invalid Neoscroll easing: " .. tostring(opts.easing))
  end
  if opts.move_cursor ~= nil then
    vim.validate("move_cursor", opts.move_cursor, "boolean")
  end
  if opts.cursor_only ~= nil then
    vim.validate("cursor_only", opts.cursor_only, "boolean")
  end
  assert(not opts.cursor_only or opts.move_cursor ~= false, "cursor_only requires move_cursor")
end

-- Ask this Neovim which events it can ignore locally. The set can grow
-- between releases. Invalid events must fail before any key is installed.
local function validate_events(events)
  string_list(events, "ignored_events")
  local supported = vim.fn.getcompletion("set eventignorewin=", "cmdline")
  for _, event in ipairs(events) do
    assert(vim.tbl_contains(supported, event), "Unsupported event for eventignorewin: " .. event)
  end
end

function config.validate(opts)
  for key, value in pairs(opts) do
    local default = config.default_options[key]
    if key == "pre_hook" or key == "post_hook" or key == "duration" then
      assert(value == false or type(value) == "function", key .. " must be a callback or false")
    elseif key == "mappings" then
      require("neoscroll.mappings").validate(value)
    elseif key == "ignored_events" then
      validate_events(value)
    elseif key == "excluded_filetypes" or key == "excluded_buftypes" then
      string_list(value, key)
    elseif key == "telescope_scroll_opts" then
      vim.validate(key, value, "table")
      local fields = {
        duration = true,
        easing = true,
        move_cursor = true,
        cursor_only = true,
        info = true,
        winid = true,
      }
      for field in pairs(value) do
        assert(fields[field], "Unknown telescope_scroll_opts field: " .. tostring(field))
      end
      config.validate_motion(value)
    elseif key == "easing" then
      assert(timing.is_easing(value), "Invalid Neoscroll easing: " .. tostring(value))
    elseif type(default) == "number" then
      assert(nonnegative(value), key .. " must be finite and nonnegative")
    elseif type(default) == "boolean" then
      vim.validate(key, value, "boolean")
    else
      error("Unknown Neoscroll option: " .. tostring(key) .. ". See :help neoscroll-options")
    end
  end
end

-- Validate the entire update before publishing any field. Keep the shared
-- opts table stable and replace lists so a shorter list actually removes keys.
function config.set_options(custom_opts)
  vim.validate("options", custom_opts, "table")
  local update = vim.deepcopy(custom_opts)
  if update.easing_function ~= nil then
    if update.easing == nil then
      update.easing = update.easing_function
    end
    update.easing_function = nil
    vim.notify_once("Neoscroll: easing_function is deprecated. Use easing.", vim.log.levels.WARN)
  end
  if update.use_local_scrolloff ~= nil then
    update.use_local_scrolloff = nil
    vim.notify_once(
      "Neoscroll: use_local_scrolloff is obsolete. Neovim resolves scrolloff.",
      vim.log.levels.WARN
    )
  end
  config.validate(update)
  if update.performance_mode ~= nil then
    vim.g.neoscroll_performance_mode = update.performance_mode
  end
  for key, value in pairs(update) do
    config.opts[key] = value
  end
end

function config.excluded(buf)
  return vim.b[buf].neoscroll_disabled == true
    or vim.tbl_contains(config.opts.excluded_filetypes, vim.bo[buf].filetype)
    or vim.tbl_contains(config.opts.excluded_buftypes, vim.bo[buf].buftype)
end

---Register the legacy {function, arguments} mapping format.
---@deprecated Use vim.keymap.set with the public motion helpers.
function config.set_mappings(custom_mappings)
  vim.notify_once(
    "Neoscroll: set_mappings() is deprecated. See `:help neoscroll-helper-functions` for custom mappings.",
    vim.log.levels.WARN,
    { title = "Neoscroll" }
  )
  require("neoscroll.mappings").install_legacy(custom_mappings)
end

return config
