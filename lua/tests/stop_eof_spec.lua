local neoscroll = require("neoscroll")
local finish = require("tests.wait_for_scroll")

describe("scrolling with EOF visible", function()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 200))

  local cases = {
    { name = "moves just the cursor", stop = true, alone = true, cursor = 7, view = 0 },
    { name = "pins both cursor and view", stop = true, alone = false, cursor = 0, view = 0 },
    { name = "lets the view follow the cursor", stop = false, alone = true, cursor = 7, view = 7 },
    { name = "moves both with both flags off", stop = false, alone = false, cursor = 7, view = 7 },
  }
  for _, case in ipairs(cases) do
    it(case.name, function()
      neoscroll.setup({ stop_eof = case.stop, cursor_scrolls_alone = case.alone })
      -- Leave enough room in the last screen for the cursor to travel.
      vim.cmd("normal! ggGM")
      local cursor, top = vim.fn.line("."), vim.fn.line("w0")
      neoscroll.scroll(7, { duration = 20 })
      finish()
      assert.equals(cursor + case.cursor, vim.fn.line("."))
      assert.equals(top + case.view, vim.fn.line("w0"))
    end)
  end
end)
