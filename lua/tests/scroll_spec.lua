local neoscroll = require("neoscroll")
local finish = require("tests.wait_for_scroll")

-- From the middle of the first screen, seven rows leave the cursor visible.
-- At either edge, an active margin lets Neovim reposition the cursor, so
-- those two cases check only the viewport.
local cases = {
  { name = "cursor and view", start = "ggM", margin = 3, rows = 7, cursor_delta = 7 },
  {
    name = "view only",
    start = "ggM",
    margin = 3,
    rows = 7,
    cursor_delta = 0,
    move_cursor = false,
  },
  { name = "first line", start = "gg", margin = 0, rows = 7, cursor_delta = 7 },
  { name = "last line", start = "ggG", margin = 0, rows = -7, cursor_delta = -7 },
  { name = "first line with margin", start = "gg", margin = 3, rows = 7 },
  { name = "last line with margin", start = "ggG", margin = 3, rows = -7 },
}

local function round_trip(case)
  vim.wo.scrolloff = case.margin
  vim.cmd("normal! " .. case.start)
  local cursor, top = vim.fn.line("."), vim.fn.line("w0")
  local motion = { duration = 20, move_cursor = case.move_cursor }

  neoscroll.scroll(case.rows, motion)
  finish()
  assert.equals(top + case.rows, vim.fn.line("w0"))
  if case.cursor_delta then
    assert.equals(cursor + case.cursor_delta, vim.fn.line("."))
  end

  neoscroll.scroll(-case.rows, motion)
  finish()
  assert.equals(top, vim.fn.line("w0"))
  if case.cursor_delta then
    assert.equals(cursor, vim.fn.line("."))
  end
end

local function check_options(opts)
  local settings = vim.inspect(opts, { newline = " ", indent = "" })
  for _, case in ipairs(cases) do
    it("round trip from " .. case.name .. " with " .. settings, function()
      neoscroll.setup(opts)
      round_trip(case)
    end)
  end
end

describe("relative scrolling", function()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 200))
  it("moves only the cursor until a window edge forces the viewport to follow", function()
    vim.wo.scrolloff = 0
    vim.cmd("normal! 50Gzz")
    local top = vim.fn.line("w0")
    local opts = { cursor_only = true, duration = 20 }
    neoscroll.scroll(3, opts)
    finish()
    assert.equals(53, vim.fn.line("."))
    assert.equals(top, vim.fn.line("w0"))
    neoscroll.scroll(vim.fn.winheight(0), opts)
    finish()
    assert.equals(53 + vim.fn.winheight(0), vim.fn.line("."))
    assert.is_true(vim.fn.line("w0") > top)
  end)
  local values = { false, true }
  for _, stop in ipairs(values) do
    for _, respect in ipairs(values) do
      for _, alone in ipairs(values) do
        check_options({ stop_eof = stop, respect_scrolloff = respect, cursor_scrolls_alone = alone })
      end
    end
  end
end)
