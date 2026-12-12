local api = vim.api
local neoscroll = require("neoscroll")
local finish = require("tests.wait_for_scroll")

describe("scrolling displayed rows", function()
  before_each(function()
    vim.cmd("enew!")
    vim.wo.wrap = true
    vim.wo.scrolloff = 0
  end)

  it("stops at the requested distance inside one long wrapped line", function()
    vim.wo.smoothscroll = true
    api.nvim_buf_set_lines(0, 0, -1, false, { string.rep("x", 8000), "end" })
    vim.cmd("normal! gg0")
    neoscroll.scroll(8, { duration = 40 })
    finish()
    local down = vim.fn.winsaveview()
    -- The top buffer line is still line one. skipcol exposes how much of
    -- that wrapped line has moved above the top of the window.
    assert.is_true(down.skipcol > 0)
    assert.is_true(down.skipcol <= 8 * api.nvim_win_get_width(0))
    neoscroll.scroll(-8, { duration = 40 })
    finish()
    assert.equals(0, vim.fn.winsaveview().skipcol)
  end)

  it("counts the last closed fold as one visible row", function()
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 100))
    vim.cmd("90,100fold")
    vim.cmd("normal! 87Gzz")
    neoscroll.scroll(12, { duration = 20 })
    finish()
    assert.equals(90, vim.fn.line("."))
    assert.equals(100, vim.fn.foldclosedend(90))
  end)

  it("crosses virtual rows without stalling", function()
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 80), "\n"))
    local ns = api.nvim_create_namespace("neoscroll-virtual")
    -- These annotations occupy two screen rows between real buffer lines.
    api.nvim_buf_set_extmark(0, ns, 4, 0, {
      virt_lines = { { { "first hint", "Comment" } }, { { "second hint", "Comment" } } },
    })
    neoscroll.scroll(12, { duration = 40 })
    finish()
    assert.is_true(vim.fn.line(".") > 5)
    neoscroll.scroll(-12, { duration = 40 })
    finish()
    assert.equals(1, vim.fn.line("w0"))
  end)

  it("passes concealed Markdown fences in both directions", function()
    api.nvim_buf_set_lines(
      0,
      0,
      -1,
      false,
      vim.split(string.rep("```lua\ncode\n```\n\n", 24), "\n")
    )
    local ns = api.nvim_create_namespace("neoscroll-conceal")
    vim.wo.conceallevel = 2
    vim.wo.concealcursor = "n"
    for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
      if line:match("^```") then
        api.nvim_buf_set_extmark(0, ns, i - 1, 0, { conceal_lines = "" })
      end
    end
    neoscroll.scroll(12, { duration = 40 })
    finish()
    local down = vim.fn.line(".")
    assert.is_true(down > 7)
    neoscroll.scroll(-12, { duration = 40 })
    finish()
    assert.is_true(vim.fn.line(".") < down)
  end)
end)
