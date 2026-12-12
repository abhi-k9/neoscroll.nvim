local api = vim.api
local neoscroll = require("neoscroll")
local finish = require("tests.wait_for_scroll")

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
    finish(800)
    assert.equals(1050, vim.fn.line("."))
  end)

  it("bounds queued travel and brakes a long run on reversal", function()
    for _ = 1, 12 do
      neoscroll.scroll(20, { duration = 400 })
    end
    local motion = require("neoscroll.scroll").get(api.nvim_get_current_win())
    assert.is_true(motion:lines_to_scroll() <= 100)
    local timing = require("neoscroll.timing")
    assert.equals(200, timing.duration(motion, require("neoscroll.config").opts))
    local at = vim.fn.line(".")
    neoscroll.scroll(-20, { duration = 50 })
    assert.is_false(neoscroll.is_scrolling())
    assert.equals(at, vim.fn.line("."))
    neoscroll.scroll(-20, { duration = 0 })
    assert.equals(at - 20, vim.fn.line("."))
  end)

  it("coalesces consecutive inputs at the requested destination", function()
    for _ = 1, 3 do
      neoscroll.scroll(20, { duration = 80, easing = "sine" })
    end
    finish(400)
    assert.equals(110, vim.fn.line("."))
  end)
end)
