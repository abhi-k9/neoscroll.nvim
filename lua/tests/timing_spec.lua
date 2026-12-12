local n = require("neoscroll")
local finish = require("tests.wait_for_scroll")

describe("timing callbacks", function()
  before_each(function()
    vim.cmd("enew!")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 200))
    vim.cmd("normal! 50Gzz")
  end)

  it("provides global timing context and supports per-call overrides", function()
    local ctx
    n.setup({
      duration = function(info)
        ctx = info
        return 0
      end,
    })
    n.scroll(-6, { duration = 120 })
    assert.equals(44, vim.fn.line("."))
    assert.equals(120, ctx.duration)
    assert.equals(6, ctx.distance)
    assert.equals(vim.fn.winheight(0), ctx.height)
    local calls = 0
    n.G({
      duration = function(info)
        assert.equals("jump", info.kind)
        return 40
      end,
      easing = function(t)
        calls = calls + 1
        return t * t
      end,
    })
    finish()
    assert.is_true(calls > 0)
    assert.equals(200, vim.fn.line("."))
  end)

  it("releases editor state and reports errors from custom curves", function()
    local events = vim.wo.eventignorewin
    local ok, err = pcall(n.scroll, 5, {
      duration = function()
        return 50
      end,
      easing = function()
        error("curve failed")
      end,
    })
    assert.is_false(ok)
    assert.matches("curve failed", err)
    assert.is_false(n.is_scrolling())
    assert.equals(events, vim.wo.eventignorewin)
  end)
end)
