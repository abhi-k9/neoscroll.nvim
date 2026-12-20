local api = vim.api
local neoscroll = require("neoscroll")
local config = require("neoscroll.config")
local finish = require("tests.wait_for_scroll")

describe("scroll mappings", function()
  local notify = vim.notify

  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 200))
    vim.cmd("normal! 50Gzz")
    neoscroll.setup({ duration_multiplier = 0 })
  end)

  after_each(function()
    vim.notify = notify
  end)

  it("installs half pages only in Normal and Visual modes", function()
    for _, mode in ipairs({ "n", "x" }) do
      assert.is_not_nil(vim.fn.maparg("<C-d>", mode, false, true).callback)
    end
    assert.equals("", vim.fn.maparg("<C-d>", "s"))
    api.nvim_feedkeys(vim.keycode("<C-d>"), "mx", false)
    finish()
    assert.equals(50 + vim.wo.scroll, vim.fn.line("."))
  end)

  it("evaluates legacy arguments on keypress and warns once per deprecated API", function()
    local warnings = {}
    vim.notify = function(message)
      table.insert(warnings, message)
    end
    vim.wo.scroll = 6
    for _ = 1, 2 do
      config.set_mappings({ ["<F6>"] = { "scroll", { "vim.wo.scroll", "true", "0" } } })
    end
    vim.wo.scroll = 3
    for _ = 1, 2 do
      api.nvim_feedkeys(vim.keycode("<F6>"), "mx", false)
    end
    finish()
    assert.equals(56, vim.fn.line("."))
    assert.equals(2, #warnings)
    assert.is_true(warnings[1] ~= warnings[2])
    assert.has_error(function()
      config.set_mappings({ ["<F6>"] = { "setup", {} } })
    end)
    assert.is_function(vim.fn.maparg("<F6>", "n", false, true).callback)
  end)
end)
