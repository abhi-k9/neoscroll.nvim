-- Drive the mapped input loop of a real, isolated UI. Hold each easing
-- value until the child has actually painted it, even on a busy runner.
describe("native full pages in an attached UI", function()
  local child
  local function eval(code, ...)
    return vim.rpcrequest(child, "nvim_exec_lua", code, { ... })
  end
  local function input(keys)
    assert.equals(#keys, vim.rpcrequest(child, "nvim_input", keys))
  end

  before_each(function()
    child = vim.fn.jobstart({
      vim.v.progpath,
      "--embed",
      "--headless",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "--cmd",
      "set rtp^=.",
    }, { rpc = true })
    assert.is_true(child > 0)
    vim.rpcrequest(child, "nvim_ui_attach", 100, 34, { rgb = true })
    eval([[
      progress = 0
      n = require("neoscroll")
      n.setup({
        native_full_page = true,
        center_half_page = true,
        hide_cursor = false,
        duration = function() return 60000 end,
        easing = function() return progress end,
      })
      vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(tostring, vim.fn.range(1, 1000)))
      vim.wo.scroll = 15
      vim.cmd("normal! 401Gzz")
      cursor = vim.o.guicursor
      function view()
        return { vim.fn.line("."), vim.fn.line("w0"), vim.fn.line("w$"), vim.fn.winline() }
      end
      function painted()
        -- Check the first three cells in the UI grid, independently of
        -- the window's requested topline.
        local cell = vim.fn.screenstring
        return tonumber(cell(1, 1) .. cell(1, 2) .. cell(1, 3))
      end
    ]])
  end)

  after_each(function()
    vim.rpcnotify(child, "nvim_command", "qa!")
    assert.equals(0, vim.fn.jobwait({ child }, 5000)[1])
  end)

  local function wait(code)
    assert.is_true(vim.wait(5000, function()
      return eval(code) == true
    end, 5))
  end

  it("paints intermediate rows in order and reverses from the visible frame", function()
    local start, forward, back = unpack(eval([[
      local start = vim.fn.winsaveview()
      local a = view()
      vim.cmd.normal({ bang = true, args = { vim.keycode("<C-f>") } })
      local b = view()
      vim.cmd.normal({ bang = true, args = { vim.keycode("<C-b>") } })
      local c = view()
      vim.fn.winrestview(start)
      return { a, b, c }
    ]]))
    input("<C-f>")
    wait("return n.is_scrolling() and painted() == vim.fn.line('w0')")
    assert.same(start, eval("return view()"))
    for _, fraction in ipairs({ 0.25, 0.5, 0.75 }) do
      local top = math.floor(start[2] + fraction * (forward[2] - start[2]) + 0.5)
      eval("progress = ...", fraction)
      wait("return painted() == " .. top)
      local frame = eval("assert(cursor == vim.o.guicursor); return view()")
      assert.equals(top, frame[2])
      assert.is_true(frame[1] > start[1] and frame[1] < forward[1])
    end
    -- Reset easing only when the new mapping starts, so the old frame
    -- cannot move back to its origin between RPC requests.
    local visible = eval([[
      n.setup({duration = function() progress = 0; return 60000 end})
      return view()
    ]])
    input("<C-b>")
    wait("return progress == 0 and painted() == vim.fn.line('w0')")
    assert.same(visible, eval("return view()"))
    eval("progress = 1")
    wait("return not n.is_scrolling() and painted() == vim.fn.line('w0')")
    assert.same(back, eval("return view()"))
    assert.is_true(eval("return vim.v.errmsg == '' and vim.wo.eventignorewin == ''"))
  end)
end)
