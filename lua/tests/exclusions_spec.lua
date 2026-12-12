local n = require("neoscroll")
local api = vim.api
describe("animation exclusions", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 300))
    vim.cmd("normal! 100Gzz")
    n.setup({ excluded_filetypes = { "which_key" }, excluded_buftypes = { "nofile" } })
  end)

  for _, kind in ipairs({ "filetype", "buftype", "buffer" }) do
    it("uses native counted keys and immediate API motions for " .. kind, function()
      if kind == "filetype" then
        vim.bo.filetype = "which_key"
      elseif kind == "buftype" then
        vim.bo.buftype = "nofile"
      else
        vim.b.neoscroll_disabled = true
      end
      api.nvim_feedkeys(vim.keycode("3<C-d>"), "mx", false)
      assert.equals(103, vim.fn.line("."))
      assert.equals(3, vim.wo.scroll)
      assert.is_false(n.is_scrolling())
      n.scroll(9, { duration = 100 })
      assert.equals(112, vim.fn.line("."))
      assert.is_false(n.is_scrolling())
    end)
  end
end)
