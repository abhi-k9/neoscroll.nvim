local api = vim.api
local neoscroll = require("neoscroll")
local animations = require("neoscroll.scroll")

describe("elapsed-time scrolling", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 3000), "\n"))
    vim.cmd("normal! 50Gzz")
  end)

  it("batches 1000 lines in substantially less than one millisecond per line", function()
    -- One timer tick per line would take at least a second. Allow scheduler
    -- jitter while keeping the timeout below that threshold.
    neoscroll.scroll(1000, { duration = 100 })
    assert.is_true(vim.wait(800, function() return not animations.get(api.nvim_get_current_win()) end))
    assert.equals(1050, vim.fn.line("."))
  end)

  it("coalesces consecutive inputs at the requested destination", function()
    for _ = 1, 3 do neoscroll.scroll(20, { duration = 80, easing = "sine" }) end
    assert.is_true(vim.wait(400, function() return not animations.get(api.nvim_get_current_win()) end))
    assert.equals(110, vim.fn.line("."))
  end)
end)
