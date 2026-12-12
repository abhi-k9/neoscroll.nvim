local n = require("neoscroll")
local api = vim.api
local finish = require("tests.wait_for_scroll")

describe("native alignment and counts", function()
  api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 500))

  -- Compare cursor, viewport and the sticky half-page size with unmapped input.
  local function motion(keys, mapped, margin)
    vim.wo.scrolloff = margin
    vim.wo.scroll = 9
    vim.cmd("normal! 100Gzz")
    api.nvim_feedkeys(vim.keycode(keys), mapped and "mx" or "nx", false)
    finish()
    return { vim.fn.line("."), vim.fn.line("w0"), vim.wo.scroll }
  end

  n.setup({ duration_multiplier = 0.1 })
  for _, keys in ipairs({
    "ztzt",
    "zbzb",
    "ztzb",
    "zbzt",
    "ztzz",
    "zbzz",
    "30zt",
    "30zz",
    "30zb",
    "3<C-d>",
    "3<C-u>",
    "2<C-f>",
    "2<C-b>",
    "3<C-y>",
    "3<C-e>",
  }) do
    it("matches " .. keys, function()
      assert.same(motion(keys, false, 0), motion(keys, true, 0))
    end)
  end

  for _, key in ipairs({ "zt", "zb", "zz" }) do
    it("keeps the cursor fixed for " .. key .. " with an oversized margin", function()
      local native = motion(key, false, 999)
      local mapped = motion(key, true, 999)
      assert.equals(native[1], mapped[1])
      -- An even-height window has two center rows.
      assert.is_true(math.abs(native[2] - mapped[2]) <= 1)
    end)
  end
end)
