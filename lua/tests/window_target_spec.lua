local api = vim.api
local neoscroll = require("neoscroll")
local animations = require("neoscroll.scroll")
local finish = require("tests.wait_for_scroll")

describe("scrolling a background window", function()
  local main, target
  before_each(function()
    main = api.nvim_get_current_win()
    vim.cmd("new")
    target = api.nvim_get_current_win()
    vim.cmd("resize 6")
    api.nvim_buf_set_lines(0, 0, -1, false, vim.split(string.rep("text\n", 200), "\n"))
    vim.cmd("normal! 50Gzz")
    -- Different half-page sizes make an accidental read from the focused
    -- window observable in the target's final cursor position.
    vim.wo.scroll = 3
    api.nvim_set_current_win(main)
    vim.wo.scroll = 8
  end)
  after_each(function()
    if api.nvim_win_is_valid(target) then
      api.nvim_win_close(target, true)
    end
  end)

  it("reports and cancels only the requested window", function()
    neoscroll.scroll(9, { winid = target, duration = 100 })
    assert.is_true(neoscroll.is_scrolling(target))
    assert.is_false(neoscroll.is_scrolling(0))
    assert.is_false(neoscroll.stop())
    assert.is_true(neoscroll.stop(target))
    assert.is_false(neoscroll.stop(target))
    assert.is_false(neoscroll.is_scrolling(target))
    assert.equals(51, api.nvim_win_get_cursor(target)[1])
  end)

  it("uses the target's half page without changing focus", function()
    neoscroll.ctrl_d({ winid = target, duration = 30 })
    finish(300, target)
    assert.equals(53, api.nvim_win_get_cursor(target)[1])
    assert.equals(main, api.nvim_get_current_win())
  end)

  it("ignores Telescope scrolls until the preview has a window", function()
    api.nvim_win_call(target, function()
      neoscroll.telescope_scroll_fn({ state = {} }, 5)
      neoscroll.telescope_scroll_fn({ state = { winid = 0 } }, 5)
      assert.is_nil(animations.get(target))
      assert.equals(50, vim.fn.line("."))
    end)
  end)

  it("scrolls only the buffer still displayed by the Telescope preview", function()
    local preview = { state = { winid = target, bufnr = api.nvim_win_get_buf(target) } }
    neoscroll.telescope_scroll_fn(preview, 4)
    finish(600, target)
    assert.equals(54, api.nvim_win_get_cursor(target)[1])
    preview.state.bufnr = api.nvim_get_current_buf()
    neoscroll.telescope_scroll_fn(preview, 5)
    assert.is_false(neoscroll.is_scrolling(target))
    assert.equals(54, api.nvim_win_get_cursor(target)[1])
    assert.equals(main, api.nvim_get_current_win())
  end)

  it("keeps the focused scroll running when a background preview closes", function()
    api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 200))
    vim.cmd("normal! 100Gzz")
    neoscroll.scroll(8, { duration = 60 })
    neoscroll.scroll(5, { winid = target, duration = 100 })
    api.nvim_win_close(target, true)
    assert.is_true(neoscroll.is_scrolling(main))
    assert.is_false(neoscroll.is_scrolling(target))
    finish()
    assert.equals(108, vim.fn.line("."))
  end)

  it("releases window options when the old buffer remains visible in another split", function()
    api.nvim_win_set_buf(main, api.nvim_win_get_buf(target))
    neoscroll.scroll(5, { winid = target, duration = 200 })
    api.nvim_win_set_buf(target, api.nvim_create_buf(false, true))
    assert.is_false(neoscroll.is_scrolling(target))
    assert.equals("", vim.wo[target].eventignorewin)
  end)

  it("cancels on target close and releases its timer and editor state", function()
    local ignored = vim.o.eventignore
    neoscroll.ctrl_d({ winid = target, duration = 100 })
    local animation = animations.get(target)
    api.nvim_win_close(target, true)
    assert.is_nil(animations.get(target))
    assert.is_true(animation.timer:is_closing())
    assert.equals(ignored, vim.o.eventignore)
  end)

  it("limits event and cursor changes to the target while sharing highlighting", function()
    local buf = api.nvim_win_get_buf(target)
    api.nvim_win_set_buf(main, buf)
    api.nvim_win_set_cursor(main, { 100, 0 })
    vim.o.termguicolors = true
    vim.bo[buf].syntax = "lua"
    vim.b[buf].neoscroll_performance_mode = true
    local cursor, events = vim.o.guicursor, vim.o.eventignore
    -- Inspect the shared options after the shorter scroll has released them
    -- and again after the longer scroll has released the last reference.
    neoscroll.scroll(5, { winid = target, duration = 200 })
    assert.equals(cursor, vim.o.guicursor)
    assert.equals(events, vim.o.eventignore)
    assert.equals("", vim.wo[main].eventignorewin)
    neoscroll.scroll(3, { winid = main, duration = 40 })
    assert.equals("a:NeoscrollHiddenCursor", vim.o.guicursor)
    finish(150, main)
    assert.is_not_nil(animations.get(target))
    assert.equals(cursor, vim.o.guicursor)
    assert.equals("OFF", vim.bo[buf].syntax)
    assert.equals("WinScrolled,CursorMoved", vim.wo[target].eventignorewin)
    finish(400, target)
    assert.equals("", vim.wo[target].eventignorewin)
    assert.equals("lua", vim.bo[buf].syntax)
    assert.equals(events, vim.o.eventignore)
    assert.equals(cursor, vim.o.guicursor)
    assert.equals(55, api.nvim_win_get_cursor(target)[1])
    assert.equals(103, api.nvim_win_get_cursor(main)[1])
  end)
end)
