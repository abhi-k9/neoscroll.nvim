local neoscroll = require("neoscroll")
local api = vim.api
local finish = require("tests.wait_for_scroll")

describe("animation lifecycle", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 200), "\n"))
    vim.cmd("normal! 50Gzz")
  end)

  it("ignores zero distance during a running scroll", function()
    neoscroll.scroll(7, { duration = 30 })
    neoscroll.scroll(0, {})
    finish(300)
    assert.equals(57, vim.fn.line("."))
  end)

  it("restores cursor, syntax and only the events it added after interruption", function()
    vim.o.termguicolors = true
    local cursor = vim.o.guicursor
    vim.o.eventignore = "CursorMoved"
    vim.wo.eventignorewin = "CursorMoved"
    vim.bo.syntax = "lua"
    vim.b.neoscroll_performance_mode = true
    neoscroll.scroll(10, { duration = 80 })
    assert.equals("a:NeoscrollHiddenCursor", vim.o.guicursor)
    -- Simulate another plugin changing a global option mid-scroll. Cleanup
    -- must preserve both this addition and the original CursorMoved entry.
    vim.opt.eventignore:append("BufEnter")
    vim.opt_local.eventignorewin:append("BufEnter")
    neoscroll.scroll(-2, { duration = 10, move_cursor = false })
    finish(300)
    assert.equals(cursor, vim.o.guicursor)
    assert.equals("lua", vim.bo.syntax)
    assert.same({ "CursorMoved", "BufEnter" }, vim.opt.eventignore:get())
    assert.same({ "CursorMoved", "BufEnter" }, vim.opt_local.eventignorewin:get())
    vim.wo.eventignorewin = ""
    vim.o.eventignore = ""
  end)
end)
