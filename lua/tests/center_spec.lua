local api = vim.api
local n = require("neoscroll")
local animations = require("neoscroll.scroll")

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
      local keys = api.nvim_replace_termcodes(case[2] .. "zz", true, false, true)
      vim.cmd.normal({ bang = true, args = { keys } })
      local expected = vim.fn.winsaveview()
      vim.fn.winrestview(start)
      n[case[1]]({ duration = 50 })
      assert.is_true(vim.wait(300, function() return not animations.get(api.nvim_get_current_win()) end))
      assert.same(expected, vim.fn.winsaveview())
    end)
  end

  it("extends a repeated half-page from the previous destination", function()
    vim.cmd("normal! 80Gzt")
    local start = vim.fn.winsaveview()
    for _ = 1, 2 do n.ctrl_d({ duration = 40 }) end
    assert.is_true(vim.wait(300, function() return not animations.get(api.nvim_get_current_win()) end))
    assert.equals(start.lnum + 2 * vim.wo.scroll, vim.fn.line("."))
  end)

  it("lands on native half-page columns inside a wrapped line without centering", function()
    if vim.fn.exists("+smoothscroll") == 0 then return end
    vim.wo.wrap = true
    vim.wo.smoothscroll = true
    api.nvim_buf_set_lines(0, 0, -1, false, { string.rep("x", 8000), "end" })
    vim.cmd("normal! gg0")
    local origin = vim.fn.winsaveview()
    vim.cmd.normal({ bang = true, args = { api.nvim_replace_termcodes("<C-d>", true, false, true) } })
    local expected = vim.fn.winsaveview()
    vim.fn.winrestview(origin)
    n.ctrl_d({ duration = 40, center = false })
    assert.is_true(vim.wait(300, function() return not animations.get(api.nvim_get_current_win()) end))
    assert.same(expected, vim.fn.winsaveview())
  end)
end)
