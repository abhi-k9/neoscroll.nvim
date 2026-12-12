local neoscroll = require("neoscroll")
local mappings = {}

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

local descriptions = {
  ["<C-u>"] = "Scroll half a page up", ["<C-d>"] = "Scroll half a page down",
  ["<C-b>"] = "Scroll one page back", ["<C-f>"] = "Scroll one page forward",
  ["<C-y>"] = "Scroll viewport up", ["<C-e>"] = "Scroll viewport down",
  zt = "Align cursor at top", zz = "Center cursor", zb = "Align cursor at bottom",
  gg = "Jump to first line", G = "Jump to last line",
}

function mappings.validate(keys)
  assert(type(keys) == "table" and vim.islist(keys), "mappings must be a list")
  for _, key in ipairs(keys) do
    assert(function_mappings[key], "Unknown Neoscroll mapping " .. tostring(key) .. ". See :help neoscroll-default-mappings")
  end
end

-- Track only global mappings. A local binding in the current buffer must
-- neither conceal a global replacement nor get deleted during setup.
local installed = {}
local modes = { "n", "x" }

function mappings.install(keys)
  local wanted = {}
  for _, key in ipairs(keys) do wanted[key] = true end
  for _, mode in ipairs(modes) do
    local globals = {}
    for _, map in ipairs(vim.api.nvim_get_keymap(mode)) do
      globals[vim.keycode(map.lhs)] = map.callback
    end
    for key in pairs(installed) do
      if not wanted[key] and globals[vim.keycode(key)] == function_mappings[key] then
        vim.keymap.del(mode, key)
      end
    end
    for _, key in ipairs(keys) do
      if not installed[key] then
        vim.keymap.set(mode, key, function_mappings[key], { desc = "Neoscroll: " .. descriptions[key] })
      end
    end
  end
  installed = wanted
end

function mappings.owns(key, mode)
  return vim.fn.maparg(key, mode, false, true).callback == function_mappings[key]
end

return mappings
