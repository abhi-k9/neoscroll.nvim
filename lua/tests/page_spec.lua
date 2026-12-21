local api = vim.api
local n = require("neoscroll")

local function state()
  return {
    view = vim.fn.winsaveview(),
    bottom = vim.fn.line("w$"),
    screen = { vim.fn.winline(), vim.fn.wincol(), vim.fn.virtcol(".") },
    anchor = vim.fn.getpos("v"),
    mode = vim.fn.mode(),
    scroll = vim.wo.scroll,
    win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(),
  }
end

local function press(key)
  api.nvim_feedkeys(vim.keycode(key), "mx", false)
end

describe("native full pages", function()
  local progress, finish
  before_each(function()
    vim.cmd("enew!")
    api.nvim_buf_set_lines(
      0,
      0,
      -1,
      false,
      vim.tbl_map(function(i)
        return string.rep(" ", i % 5) .. i .. "\t界"
      end, vim.fn.range(1, 1000))
    )
    vim.wo.scrolloff = 0
    vim.wo.scroll = 7
    vim.cmd("normal! 401G04lzz")
    -- Freeze in-flight frames. The final input requests immediate completion
    -- through the duration policy, including for the 450 ms page mappings.
    progress, finish = 0, false
    n.setup({
      native_full_page = true,
      center_half_page = true,
      pre_hook = false,
      post_hook = false,
      duration = function()
        return finish and 0 or 60000
      end,
      easing = function()
        return progress
      end,
    })
  end)

  after_each(function()
    n.stop()
    press("<Esc>")
  end)

  local function compare(sequence)
    local start = state()
    for _, key in ipairs(sequence) do
      local suffix = key:match("<C%-[du]>") and "zz" or ""
      vim.cmd.normal({ bang = true, args = { vim.keycode(key .. suffix) } })
    end
    local expected = state()
    for _, fraction in ipairs({ 0, 0.45, 0.9 }) do
      vim.wo.scroll = start.scroll
      vim.fn.winrestview(start.view)
      progress = fraction
      for i, key in ipairs(sequence) do
        finish = i == #sequence
        press(key)
      end
      assert.is_false(n.is_scrolling())
      assert.same(expected, state())
    end
  end

  local f, b, d, u = "<C-f>", "<C-b>", "<C-d>", "<C-u>"
  for _, keys in ipairs({
    { f },
    { b },
    { "2<C-f>", "3<C-b>" },
    { f, f, f },
    { b, b, b },
    { f, b },
    { b, f },
    { f, f, b },
    { f, d },
    { b, u },
    { d, f },
    { u, b },
    { f, "zz" },
    { b, "zt" },
    { f, "zb" },
    { f, "zz", b },
    { "2<C-d>", f, u },
  }) do
    it("matches sequential " .. table.concat(keys), function()
      compare(keys)
    end)
  end

  it("keeps the Visual anchor across a fold with scrolloff", function()
    vim.wo.scrolloff = 4
    vim.cmd("406,600fold")
    vim.cmd("normal! 401Gzzv")
    compare({ f, b, f })
  end)

  it("uses the native landing at both boundaries", function()
    vim.cmd("normal! 998Gzz")
    compare({ f, b })
    vim.cmd("normal! 2Gzz")
    compare({ b, f })
  end)

  it("passes the page request to the policy and reuses one session", function()
    local calls, hooks = {}, {}
    n.setup({
      duration = function(ctx)
        table.insert(calls, { ctx.kind, ctx.duration, ctx.repeats })
        return finish and 0 or 60000
      end,
      pre_hook = function()
        table.insert(hooks, "start")
      end,
      post_hook = function()
        table.insert(hooks, "end")
      end,
    })
    press(f)
    local function timer()
      return require("neoscroll.scroll").get(api.nvim_get_current_win()).timer
    end
    local handle = timer()
    press(f)
    assert.equals(handle, timer())
    press(b)
    assert.equals(handle, timer())
    finish = true
    press(f)
    assert.is_true(handle:is_closing())
    assert.is_false(n.is_scrolling())
    assert.same({ "start", "end" }, hooks)
    assert.same({ { f, 450, 0 }, { f, 450, 1 }, { b, 450, 0 }, { f, 450, 0 } }, calls)
  end)

  it("preserves relative full pages when disabled", function()
    n.setup({ native_full_page = false })
    finish = true
    press(f)
    assert.equals(401 + vim.fn.winheight(0), vim.fn.line("."))
    press(b)
    assert.equals(401, vim.fn.line("."))
  end)

  it("keeps the next frame due during a burst faster than the timer", function()
    local hrtime, new_timer = vim.uv.hrtime, vim.uv.new_timer
    local now, delays = 0, {}
    local timer = { stop = function() end, close = function() end }
    function timer:start(delay)
      table.insert(delays, delay)
    end
    vim.uv.new_timer = function()
      return timer
    end
    vim.uv.hrtime = function()
      return now
    end
    local ok, err = pcall(function()
      n.ctrl_f()
      now = 5e6
      n.ctrl_f()
      now = 10e6
      n.ctrl_f()
    end)
    vim.uv.hrtime, vim.uv.new_timer = hrtime, new_timer
    assert.is_true(ok, err)
    assert.same({ 16, 11, 6 }, delays)
  end)

  it("advances through visible rows instead of stalling inside a closed fold", function()
    vim.cmd("403,700fold")
    vim.cmd("normal! 401Gzz")
    progress = 0.75
    n.ctrl_f()
    assert.is_true(vim.fn.line("w0") > 700)
    assert.is_true(vim.fn.line(".") > 700)
  end)
end)
