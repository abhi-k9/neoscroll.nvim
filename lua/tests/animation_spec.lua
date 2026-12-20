local neoscroll = require("neoscroll")
local api = vim.api
local finish = require("tests.wait_for_scroll")

describe("animation lifecycle", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 200), "\n"))
    vim.cmd("normal! 50Gzz")
  end)

  it("does not leave temporary ignores in a split created mid-scroll", function()
    vim.wo.eventignorewin = "CursorMoved"
    neoscroll.scroll(8, { duration = 200 })
    vim.cmd("split")
    local inherited = vim.wo.eventignorewin
    vim.cmd("close")
    assert.equals("CursorMoved", inherited)
    assert.equals("CursorMoved", vim.wo.eventignorewin)
    vim.wo.eventignorewin = ""
  end)

  it("ignores zero distance during a running scroll", function()
    neoscroll.scroll(7, { duration = 30 })
    neoscroll.scroll(0, {})
    finish(300)
    assert.equals(57, vim.fn.line("."))
  end)

  it("releases partially acquired state on OptionSet cancellation", function()
    -- Neovim suppresses OptionSet during startup, when Plenary runs its specs.
    local result = vim
      .system({
        vim.v.progpath,
        "--headless",
        "-i",
        "NONE",
        "-u",
        "NONE",
        "--cmd",
        "set rtp^=.",
        "-l",
        "lua/tests/option_set.lua",
      }, { text = true })
      :wait(5000)
    assert.equals(0, result.code, result.stderr)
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
