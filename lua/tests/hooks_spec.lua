local api = vim.api
local n = require("neoscroll")

describe("paired hooks", function()
  local calls, target, main

  before_each(function()
    main = api.nvim_get_current_win()
    vim.cmd("new")
    target = api.nvim_get_current_win()
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 100))
    vim.cmd("normal! 40Gzz")
    calls = {}
    n.setup({
      pre_hook = function(info)
        table.insert(calls, "pre " .. info)
      end,
      post_hook = function(info)
        table.insert(calls, "post " .. info)
      end,
    })
  end)

  after_each(function()
    n.stop(target)
    if api.nvim_win_is_valid(target) then
      api.nvim_win_close(target, true)
    end
  end)

  it("cleans up once with the initial info on cancellation", function()
    n.scroll(10, { info = "first" })
    n.scroll(10, { info = "second" })
    assert.is_true(n.stop(0))
    assert.is_false(n.stop())
    assert.same({ "pre first", "post first" }, calls)
  end)

  it("finishes a relative motion extended from its pre-hook", function()
    n.setup({
      pre_hook = function(info)
        table.insert(calls, "pre " .. info)
        n.scroll(5, { duration = 30, info = "extension" })
      end,
    })
    n.scroll(10, { duration = 60, info = "first" })
    require("tests.wait_for_scroll")()
    assert.equals(55, vim.fn.line("."))
    assert.same({ "pre first", "post first" }, calls)
    assert.equals("", vim.wo.eventignorewin)
  end)

  it("honors cancellation inside a duration callback while retargeting", function()
    n.scroll(10, { info = "first" })
    local cursor = api.nvim_win_get_cursor(target)
    n.scroll(5, {
      duration = function()
        n.stop()
        return 80
      end,
    })
    assert.is_false(n.is_scrolling())
    assert.same(cursor, api.nvim_win_get_cursor(target))
    assert.same({ "pre first", "post first" }, calls)
    assert.equals("", vim.wo.eventignorewin)
  end)

  it("runs cleanup when the pre-hook changes windows", function()
    n.setup({
      pre_hook = function()
        api.nvim_set_current_win(main)
      end,
    })
    n.scroll(5, { info = "switch" })
    assert.same({ "post switch" }, calls)
    assert.is_false(n.is_scrolling(target))
  end)

  it("restores user state when a pre-hook fails", function()
    vim.wo.cursorline = true
    n.setup({
      pre_hook = function()
        vim.wo.cursorline = false
        error("failed pre-hook")
      end,
      post_hook = function()
        vim.wo.cursorline = true
      end,
    })
    local ok, err = pcall(n.scroll, 5, {})
    assert.is_false(ok)
    assert.matches("failed pre%-hook", err)
    assert.is_true(vim.wo.cursorline)
    assert.is_false(n.is_scrolling())
  end)

  it("pairs hooks even when restarting the buffer highlighter fails", function()
    local buf = api.nvim_get_current_buf()
    vim.treesitter.start(buf, "lua")
    vim.b.neoscroll_performance_mode = true
    n.scroll(6, { info = "highlight" })
    local start = vim.treesitter.start
    vim.treesitter.start = function()
      error("missing parser")
    end
    local ok, err = pcall(n.stop)
    vim.treesitter.start = start
    assert.is_false(ok)
    assert.matches("missing parser", err)
    assert.is_false(n.is_scrolling())
    assert.same({ "pre highlight", "post highlight" }, calls)
    assert.equals("", vim.wo.eventignorewin)
  end)

  it("allows the post-hook to close a window during replacement", function()
    n.setup({
      post_hook = function()
        api.nvim_win_close(target, true)
      end,
    })
    n.scroll(5, { info = "close" })
    n.gg()
    assert.is_false(api.nvim_win_is_valid(target))
    assert.is_false(n.is_scrolling(target))
  end)
end)
