-- Run with nvim -l from animation_spec.lua so OptionSet fires normally.
local n = require("neoscroll")
local api = vim.api
vim.o.termguicolors = true
vim.o.swapfile = false
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, vim.fn["repeat"]({ "text" }, 100))
vim.b.neoscroll_performance_mode = true
vim.treesitter.start(buf, "lua")
local cursor, syntax = vim.o.guicursor, vim.bo.syntax

for _, option in ipairs({ "guicursor", "eventignorewin", "syntax" }) do
  api.nvim_create_autocmd("OptionSet", {
    pattern = option,
    once = true,
    callback = function()
      n.stop()
    end,
  })
  n.scroll(10, { duration = 100 })
  assert(not n.is_scrolling(), option)
  assert(cursor == vim.o.guicursor, option)
  assert(vim.wo.eventignorewin == "", option)
  assert(syntax == vim.bo.syntax, option)
  assert(vim.treesitter.highlighter.active[buf], option)
end
