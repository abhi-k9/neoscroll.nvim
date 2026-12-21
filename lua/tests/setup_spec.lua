local n = require("neoscroll")

describe("reconfiguring Neoscroll", function()
  it("removes only its own mappings, including behind buffer-local mappings", function()
    n.setup({ mappings = { "zz", "<C-d>" } })
    assert.matches("Neoscroll", vim.fn.maparg("zz", "n", false, true).desc)
    vim.keymap.set("n", "zz", "zt")
    vim.keymap.set("n", "<C-d>", "zo", { buffer = true })
    n.setup({ hide_cursor = false })
    assert.equals("zt", vim.fn.maparg("zz", "n"))
    n.setup({ mappings = {} })
    assert.equals("zt", vim.fn.maparg("zz", "n"))
    assert.equals("", vim.fn.maparg("zz", "x"))
    assert.equals("zo", vim.fn.maparg("<C-d>", "n"))
    vim.keymap.del("n", "<C-d>", { buffer = true })
    assert.equals("", vim.fn.maparg("<C-d>", "n"))
    vim.keymap.del("n", "zz")
  end)

  it("rejects an invalid update before applying other fields", function()
    n.setup({ hide_cursor = true, mappings = {} })
    for _, opts in ipairs({
      { easing = "snie" },
      { native_full_page = "yes" },
      { ignored_events = { "NotAnEvent" } },
      { duration_multiplier = -1 },
      { telescope_scroll_opts = { duration = "fast" } },
      { telescope_scroll_opts = { speed = 1 } },
      { unknown = 3 },
      { mappings = { "wrong" } },
      { excluded_filetypes = "help" },
    }) do
      opts.hide_cursor = false
      assert.has_error(function()
        n.setup(opts)
      end)
      assert.is_true(require("neoscroll.config").opts.hide_cursor)
    end
  end)

  it("rejects invalid motion arguments before touching the view or current session", function()
    assert.has_error(function()
      n.setup(false)
    end)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 100))
    n.scroll(5, { duration = 200 })
    local view = vim.fn.winsaveview()
    assert.has_error(function()
      n.G({ winid = false })
    end)
    assert.has_error(function()
      n.ctrl_d({ center = "false" })
    end)
    assert.has_error(function()
      n.zz({ count = 30, half_win_duration = -1 })
    end)
    assert.same(view, vim.fn.winsaveview())
    assert.is_true(n.stop())
  end)

  it("uses the canonical easing when both names are present", function()
    n.setup({ easing_function = "sine", easing = "quadratic" })
    assert.equals("quadratic", require("neoscroll.config").opts.easing)
  end)

  it("honors explicit false and preserves command overrides on unrelated setup", function()
    n.setup({ performance_mode = true })
    n.setup({ performance_mode = false })
    assert.is_false(vim.g.neoscroll_performance_mode)
    for _, suffix in ipairs({ "DisableGlobalPM", "DisableGlobalePM", "DisablGlobalePM" }) do
      vim.cmd("NeoscrollEnableGlobalPM")
      assert.is_true(vim.g.neoscroll_performance_mode)
      vim.cmd("Neoscroll" .. suffix)
      n.setup({})
      assert.is_false(vim.g.neoscroll_performance_mode)
    end
  end)
end)
