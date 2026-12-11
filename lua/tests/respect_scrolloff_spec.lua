local neoscroll = require("neoscroll")
local finish = require("tests.wait_for_scroll")

local margins = {
  { name = "disabled", respect = false, global = 0, expected = 0 },
  { name = "disabled with a margin", respect = false, global = 5, expected = 0 },
  { name = "zero margin", respect = true, global = 0, expected = 0 },
  { name = "inherited margin", respect = true, global = 5, expected = 5 },
  { name = "local override", respect = true, global = 0, override = 5, expected = 5 },
}

local function scroll(case, rows, stop_eof)
  vim.go.scrolloff = case.global
  vim.wo.scrolloff = case.override or -1
  neoscroll.setup({
    respect_scrolloff = case.respect,
    stop_eof = stop_eof,
    cursor_scrolls_alone = true,
  })
  neoscroll.scroll(rows, { duration = 20 })
  finish()
end

describe("respect_scrolloff", function()
  local last = 200
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, last))

  before_each(function()
    -- Position the cursor independently of the previous case's margin.
    vim.go.scrolloff = 0
    vim.wo.scrolloff = -1
  end)

  for _, case in ipairs(margins) do
    it("at the first line with " .. case.name, function()
      vim.cmd("normal! ggM")
      local top = vim.fn.line("w0")
      scroll(case, 1 - vim.fn.line("."), true)
      assert.equals(1 + case.expected, vim.fn.line("."))
      assert.equals(top, vim.fn.line("w0"))
    end)

    it("at the last line with " .. case.name, function()
      vim.cmd("normal! ggGM")
      local top = vim.fn.line("w0")
      scroll(case, last - vim.fn.line(".") + 1, true)
      assert.equals(last - case.expected, vim.fn.line("."))
      assert.equals(top, vim.fn.line("w0"))
    end)

    it("with blank rows below EOF and " .. case.name, function()
      -- Expose one empty row, then let the viewport follow the cursor.
      vim.cmd.normal({ bang = true, args = { "ggGM" .. vim.keycode("<C-e>") } })
      local cursor, top = vim.fn.line("."), vim.fn.line("w0")
      scroll(case, vim.fn.winheight(0), false)
      local destination = last - case.expected
      assert.equals(destination, vim.fn.line("."))
      assert.equals(top + destination - cursor, vim.fn.line("w0"))
    end)
  end
end)
