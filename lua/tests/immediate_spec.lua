local api = vim.api
local n = require("neoscroll")

describe("synchronous motions", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 3000))
    vim.cmd("normal! 100Gzz")
    n.setup({ reduced_motion = false })
  end)

  it("gives explicit zero priority over the global duration callback", function()
    n.setup({
      duration = function()
        return 200
      end,
    })
    n.scroll(9, { duration = 0 })
    assert.equals(109, vim.fn.line("."))
    assert.is_false(n.is_scrolling())
    n.zt({ duration = 0 })
    assert.equals(109, vim.fn.line("w0"))
    assert.is_false(n.is_scrolling())
    n.setup({ duration = false })
  end)

  it("finishes large zero-duration requests before returning", function()
    n.scroll(1500, { duration = 0 })
    assert.equals(1600, vim.fn.line("."))
    assert.is_false(n.is_scrolling())
  end)

  it("skips intermediate frames for relative and native destinations", function()
    n.setup({ reduced_motion = true })
    n.ctrl_d()
    assert.equals(100 + vim.wo.scroll, vim.fn.line("."))
    n.G()
    assert.equals(3000, vim.fn.line("."))
    assert.is_false(n.is_scrolling())
  end)

  it("plays the next macro command at the final cursor position", function()
    local expected = 100 + vim.wo.scroll
    vim.fn.setreg("q", vim.keycode("<C-d>mx"))
    api.nvim_feedkeys("@q", "mx", false)
    assert.is_false(n.is_scrolling())
    assert.equals(expected, vim.fn.line("'x"))
  end)
end)
