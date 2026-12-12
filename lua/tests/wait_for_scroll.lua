local neoscroll = require("neoscroll")

-- Wait for the target window to release its session, including any final
-- frame delayed by the scheduler. A blocked motion finishes immediately.
return function(timeout, winid)
  winid = winid or vim.api.nvim_get_current_win()
  assert(
    vim.wait(timeout or 600, function()
      return not neoscroll.is_scrolling(winid)
    end, 2),
    "Timed out waiting for Neoscroll in window " .. winid
  )
end
