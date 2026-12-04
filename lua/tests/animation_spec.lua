local neoscroll = require("neoscroll")
local api = vim.api

describe("animation lifecycle", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 200), "\n"))
    vim.cmd("normal! 50Gzz")
  end)

  it("ignores zero distance during a running scroll", function()
    neoscroll.scroll(7, { duration = 30 })
    neoscroll.scroll(0, {})
    assert.is_true(vim.wait(300, function() return vim.fn.line(".") == 57 end))
  end)
end)
