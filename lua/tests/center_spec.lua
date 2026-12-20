local api = vim.api
local n = require("neoscroll")
local finish = require("tests.wait_for_scroll")

describe("centered half pages", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 200), "\n"))
    n.setup({ center_half_page = true })
  end)

  -- Start off-center in each direction. Run the unmapped keys once to get
  -- the expected full view, then replay the animated motion from the same view.
  for _, case in ipairs({ { "ctrl_d", "<C-d>", 2 }, { "ctrl_u", "<C-u>", 15 } }) do
    it("matches the cursor and viewport of " .. case[2] .. "zz", function()
      vim.fn.winrestview({ lnum = 80, topline = 81 - case[3] })
      local start = vim.fn.winsaveview()
      local keys = vim.keycode(case[2] .. "zz")
      vim.cmd.normal({ bang = true, args = { keys } })
      local expected = vim.fn.winsaveview()
      vim.fn.winrestview(start)
      n[case[1]]({ duration = 50 })
      finish(300)
      assert.same(expected, vim.fn.winsaveview())
    end)
  end

  it("extends a repeated half-page from the previous destination", function()
    vim.cmd("normal! 80Gzt")
    local start = vim.fn.winsaveview()
    for _ = 1, 2 do
      n.ctrl_d({ duration = 40 })
    end
    finish(300)
    assert.equals(start.lnum + 2 * vim.wo.scroll, vim.fn.line("."))
  end)

  it("lands on native half-page columns inside a wrapped line without centering", function()
    vim.wo.wrap = true
    vim.wo.smoothscroll = true
    api.nvim_buf_set_lines(0, 0, -1, false, { string.rep("x", 8000), "end" })
    vim.cmd("normal! gg0")
    local origin = vim.fn.winsaveview()
    vim.cmd.normal({ bang = true, args = { vim.keycode("<C-d>") } })
    local expected = vim.fn.winsaveview()
    vim.fn.winrestview(origin)
    n.ctrl_d({ duration = 40, center = false })
    finish(300)
    assert.same(expected, vim.fn.winsaveview())
  end)

  -- A redraw can normalize an invalid intermediate column and make the next
  -- frame think the user moved. Inspect the frame before any redraw runs.
  it("keeps intermediate byte columns on character boundaries", function()
    local startofline = vim.o.startofline
    vim.o.startofline = false
    vim.wo.scroll = 10
    api.nvim_buf_set_lines(0, 54, 55, false, { "界界" })
    vim.cmd("normal! 50G02lzz")
    n.ctrl_d({
      duration = 60000,
      easing = function()
        return 0.5
      end,
    })
    local cursor = api.nvim_win_get_cursor(0)
    n.stop()
    vim.o.startofline = startofline
    assert.same({ 55, 0 }, cursor)
  end)

  it("clips only complete wrapped rows when the number column changes width", function()
    local cpo = vim.o.cpoptions
    vim.opt.cpoptions:append("n")
    vim.wo.number = true
    vim.wo.wrap = true
    vim.wo.smoothscroll = true
    vim.wo.scroll = 7
    api.nvim_buf_set_lines(0, 0, -1, false, { string.rep("x", 20000) })
    vim.cmd("normal! gg5000|zz")
    vim.cmd.redraw()
    local width = api.nvim_win_get_width(0)
    local gutter = vim.fn.getwininfo(api.nvim_get_current_win())[1].textoff
    n.ctrl_u({
      duration = 60000,
      easing = function()
        return 0.5
      end,
    })
    local skip = vim.fn.winsaveview().skipcol
    n.stop()
    vim.o.cpoptions = cpo
    assert.is_true(skip > 0)
    assert.equals(0, (skip + gutter) % width)
  end)
end)
