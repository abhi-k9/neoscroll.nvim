local api = vim.api
local n = require("neoscroll")
local finish = require("tests.wait_for_scroll")

local function keys(sequence)
  api.nvim_feedkeys(vim.keycode(sequence), "mx", false)
end

describe("input during scrolling", function()
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "abcdefghij" }, 300))
    vim.cmd("normal! 100Gzz")
    n.setup({ mappings = { "<C-d>", "G" } })
  end)

  after_each(function()
    keys("<Esc>")
  end)

  for _, sequence in ipairs({ "gh<C-d>", "gH<C-d>", "<C-d>gh", "v<C-d>", "V<C-d>" }) do
    it("keeps the buffer unchanged through " .. sequence, function()
      local tick = api.nvim_buf_get_changedtick(0)
      keys(sequence)
      finish()
      assert.equals(tick, api.nvim_buf_get_changedtick(0))
      assert.equals(300, api.nvim_buf_line_count(0))
      if sequence:find("gh") then
        assert.equals("s", vim.fn.mode())
        n.scroll(4, {})
        assert.equals(tick, api.nvim_buf_get_changedtick(0))
      elseif sequence:sub(1, 1):lower() == "v" then
        assert.equals(100, vim.fn.line("v"))
        assert.equals(100 + vim.wo.scroll, vim.fn.line("."))
      end
    end)
  end

  it("leaves an intervening cursor motion alone", function()
    keys("G")
    api.nvim_win_set_cursor(0, { 42, 3 })
    finish()
    assert.same({ 42, 3 }, api.nvim_win_get_cursor(0))
  end)

  it("respects manual viewport changes even when the cursor stays put", function()
    n.scroll(8, { move_cursor = false, duration = 60 })
    vim.cmd("normal! zt")
    local top = vim.fn.line("w0")
    finish()
    assert.equals(top, vim.fn.line("w0"))
    assert.equals(100, vim.fn.line("."))
  end)

  it("honors an immediate return to the previous jump", function()
    vim.cmd("clearjumps")
    keys("G<C-o>")
    finish()
    assert.equals(100, vim.fn.line("."))
  end)

  it("stops before an insertion and stays stopped after leaving Insert mode", function()
    keys("<C-d>ihello<Esc>")
    local cursor = api.nvim_win_get_cursor(0)
    finish()
    assert.same(cursor, api.nvim_win_get_cursor(0))
    assert.equals("helloabcdefghij", vim.api.nvim_get_current_line())
  end)
end)
