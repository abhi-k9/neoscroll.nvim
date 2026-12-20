local mappings = {}
local config = require("neoscroll.config")
local modes = { "n", "x" }

-- Keep the key, motion and description together so setup and health checks
-- agree on the complete set of supported bindings.
local bindings = {
  ["<C-u>"] = { name = "ctrl_u", desc = "Scroll half a page up" },
  ["<C-d>"] = { name = "ctrl_d", desc = "Scroll half a page down" },
  ["<C-b>"] = { name = "ctrl_b", duration = 450, desc = "Scroll one page back" },
  ["<C-f>"] = { name = "ctrl_f", duration = 450, desc = "Scroll one page forward" },
  ["<C-y>"] = { distance = -0.1, desc = "Scroll viewport up" },
  ["<C-e>"] = { distance = 0.1, desc = "Scroll viewport down" },
  zt = { name = "zt", desc = "Align cursor at top" },
  zz = { name = "zz", desc = "Center cursor" },
  zb = { name = "zb", desc = "Align cursor at bottom" },
  G = { name = "G", desc = "Jump to last line" },
  gg = { name = "gg", desc = "Jump to first line" },
}

local function handler(key, binding)
  return function()
    local neoscroll = require("neoscroll")
    local count = vim.v.count
    if config.excluded(0) then
      neoscroll.stop()
      local prefix = count > 0 and tostring(count) or ""
      vim.cmd.normal({ bang = true, args = { prefix .. vim.keycode(key) } })
    elseif binding.distance then
      -- A count uses native viewport semantics. Uncounted keys use a
      -- fraction of the current window's height.
      local opts = { move_cursor = false, duration = 100 }
      if count == 0 then
        neoscroll.scroll(binding.distance, opts)
      else
        require("neoscroll.view").move(tostring(count) .. vim.keycode(key), opts, key)
      end
    else
      neoscroll[binding.name]({ count = count, duration = binding.duration })
    end
  end
end

local motions = { scroll = true, new_scroll = true }
for key, binding in pairs(bindings) do
  binding.callback = handler(key, binding)
  if binding.name then
    motions[binding.name] = true
  end
end

-- Legacy argument strings are trusted Lua from the user's configuration.
-- Compile once, but evaluate window options such as vim.wo.scroll on each
-- keypress. Resolve the motion by name without constructing an Ex command.
function mappings.install_legacy(custom)
  local callbacks = {}
  for key, mapping in pairs(custom) do
    local name, args = mapping[1], mapping[2]
    assert(motions[name], "Unknown Neoscroll motion: " .. tostring(name))
    local arguments =
      assert(loadstring("return " .. table.concat(args, ", "), "Neoscroll arguments"))
    callbacks[key] = function()
      require("neoscroll")[name](arguments())
    end
  end
  for key, callback in pairs(callbacks) do
    vim.keymap.set(modes, key, callback, { silent = true })
  end
end

function mappings.validate(keys)
  assert(type(keys) == "table" and vim.islist(keys), "mappings must be a list")
  for _, key in ipairs(keys) do
    assert(
      bindings[key],
      "Unknown Neoscroll mapping " .. tostring(key) .. ". See :help neoscroll-default-mappings"
    )
  end
end

-- Track only global mappings. A local binding in the current buffer must
-- neither conceal a global replacement nor get deleted during setup.
local installed = {}

function mappings.install(keys)
  local wanted = {}
  for _, key in ipairs(keys) do
    wanted[key] = true
  end
  if vim.deep_equal(wanted, installed) then
    return
  end
  for _, mode in ipairs(modes) do
    local globals = {}
    if next(installed) then
      for _, map in ipairs(vim.api.nvim_get_keymap(mode)) do
        globals[vim.keycode(map.lhs)] = map.callback
      end
    end
    for key in pairs(installed) do
      if not wanted[key] and globals[vim.keycode(key)] == bindings[key].callback then
        vim.keymap.del(mode, key)
      end
    end
    for key in pairs(wanted) do
      if not installed[key] then
        vim.keymap.set(
          mode,
          key,
          bindings[key].callback,
          { desc = "Neoscroll: " .. bindings[key].desc }
        )
      end
    end
  end
  installed = wanted
end

function mappings.owns(key, mode)
  return vim.fn.maparg(key, mode, false, true).callback == bindings[key].callback
end

return mappings
