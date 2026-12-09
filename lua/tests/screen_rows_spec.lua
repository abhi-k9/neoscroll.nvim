local api = vim.api
local neoscroll = require("neoscroll")
local animations = require("neoscroll.scroll")

local function finish()
  assert.is_true(vim.wait(600, function() return not animations.get(api.nvim_get_current_win()) end))
end

describe("scrolling displayed rows", function()
  before_each(function()
    vim.cmd("enew!")
    vim.wo.wrap = true
    vim.wo.scrolloff = 0
  end)

  it("stops at the requested distance inside one long wrapped line", function()
    if vim.fn.exists("+smoothscroll") == 0 then return end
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
    if vim.fn.has("nvim-0.11") == 0 then return end
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("```lua\ncode\n```\n\n", 24), "\n"))
    local ns = api.nvim_create_namespace("neoscroll-conceal")
    vim.wo.conceallevel = 2
    vim.wo.concealcursor = "n"
    for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
      if line:match("^```") then api.nvim_buf_set_extmark(0, ns, i-1, 0, { conceal_lines = "" }) end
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
