local api = vim.api
local n = require("neoscroll")

-- Hold each first frame at a known point. The last key completes synchronously,
-- so these tests exercise real mappings without depending on scheduler latency.
local function snapshot()
  return {
    view = vim.fn.winsaveview(),
    scroll = vim.wo.scroll,
    mode = vim.fn.mode(),
    anchor = vim.fn.getpos("v"),
  }
end

describe("centered half-page reversals", function()
  local progress
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 1000)))
    vim.wo.scroll = 15
    vim.cmd("normal! 401Gzz")
    progress = 0
    n.setup({
      center_half_page = true,
      duration = function()
        return 60000
      end,
      easing = function()
        return progress
      end,
      pre_hook = false,
      post_hook = false,
    })
  end)

  after_each(function()
    n.stop()
    api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  end)

  local function compare(sequence, fraction)
    local origin = snapshot()
    for _, key in ipairs(sequence) do
      vim.cmd.normal({ bang = true, args = { vim.keycode(key .. "zz") } })
    end
    local expected = snapshot()
    vim.wo.scroll = origin.scroll
    vim.fn.winrestview(origin.view)
    for i, key in ipairs(sequence) do
      progress = i == #sequence and 1 or fraction
      api.nvim_feedkeys(vim.keycode(key), "mx", false)
    end
    assert.is_false(n.is_scrolling())
    assert.same(expected, snapshot())
  end

  local down, up = "<C-d>", "<C-u>"
  for _, sequence in ipairs({
    { down, up },
    { up, down },
    { down, down, up },
    { up, up, down },
    { down, up, down },
    { up, down, up },
    { down, down, up, up },
    { "5<C-d>", "5<C-u>" },
    { "2<C-d>", "7<C-u>", down },
  }) do
    it("matches native " .. table.concat(sequence) .. " at different frame positions", function()
      for _, fraction in ipairs({ 0, 0.4, 0.9 }) do
        compare(sequence, fraction)
      end
    end)
  end

  it("uses the native boundary result even when opposite inputs do not cancel", function()
    vim.cmd("normal! 998Gzz")
    compare({ down, up }, 0.25)
    vim.cmd("normal! 2Gzz")
    compare({ up, down }, 0)
  end)

  it("keeps a Visual anchor and the latest count across a closed fold", function()
    vim.cmd("405,420fold")
    vim.cmd("normal! 401Gzzv")
    compare({ down, "4<C-u>" }, 0.5)
  end)

  it("stops immediately if the new destination is already on screen at the origin", function()
    local original = snapshot()
    n.ctrl_d()
    n.ctrl_u()
    assert.is_false(n.is_scrolling())
    assert.same(original, snapshot())
  end)

  it("keeps one timer and hook pair, resets speed and ignores an obsolete callback", function()
    local hooks, requests = {}, {}
    n.setup({
      pre_hook = function(info)
        table.insert(hooks, "pre " .. info)
      end,
      post_hook = function(info)
        table.insert(hooks, "post " .. info)
      end,
      duration = function(ctx)
        table.insert(requests, { ctx.kind, ctx.repeats })
        return 60000
      end,
    })
    -- Capture the callback libuv would queue just before a reversal.
    local new_timer = vim.uv.new_timer
    local timer = {}
    function timer:start(_, _, callback)
      self.callback = callback
    end
    function timer:stop()
      self.callback = nil
    end
    function timer:close()
      self.closed = true
    end
    vim.uv.new_timer = function()
      return timer
    end
    local ok, err = pcall(n.ctrl_d, { info = "first" })
    vim.uv.new_timer = new_timer
    assert.is_true(ok, err)
    n.ctrl_d({ info = "second" })
    local stale = timer.callback
    progress = 0.4
    n.ctrl_u({ info = "reverse" })
    assert.is_nil(timer.closed)
    local current, view = timer.callback, snapshot()
    assert.equals(407, view.view.lnum)
    progress = 1
    stale()
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    assert.is_true(vim.wait(500, function()
      return drained
    end))
    assert.same(view, snapshot())
    assert.equals(current, timer.callback)
    current()
    require("tests.wait_for_scroll")()
    assert.equals(416, vim.fn.line("."))
    assert.is_true(timer.closed)
    assert.same({ "pre first", "post first" }, hooks)
    assert.same({ { "<C-d>zz", 0 }, { "<C-d>zz", 1 }, { "<C-u>zz", 0 } }, requests)
  end)
end)
