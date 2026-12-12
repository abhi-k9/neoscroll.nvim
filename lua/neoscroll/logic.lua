-- Relative scrolling asks two independent questions on every step. A view
-- pinned at EOF may still allow the cursor to reach the last line.
local config = require("neoscroll.config").opts

local logic = {}

---Neovim can move the cursor as a side effect of scrolling near a margin.
---Suppress the additional cursor step when that automatic movement applies.
---@param data neoscroll.WindowData
---@param direction integer
---@return boolean cursor_in_scrolloff
local function cursor_in_scrolloff(data, direction)
  if direction > 0 then
    return data.win_lines_above_cursor <= data.scrolloff
  end
  -- Blank rows below EOF separate the cursor from the bottom margin.
  return (not data.last_line_visible or data.win_bottom_line_eof)
    and data.win_lines_below_cursor <= data.scrolloff
end

---Decide which native motions to issue for this step from the window snapshot.
---@param data neoscroll.WindowData
---@param move_cursor boolean
---@param direction integer Signed remaining distance. Positive scrolls down, negative scrolls up.
---@param cursor_only? boolean Let Neovim keep the cursor visible without explicit viewport steps.
---@return boolean window_scrolls Issue a native viewport step.
---@return boolean cursor_scrolls Allow an explicit cursor step after moving the viewport, or on its own.
function logic.who_scrolls(data, move_cursor, direction, cursor_only)
  if direction == 0 then
    error("Direction cannot be zero")
  end
  -- respect_scrolloff limits explicit cursor travel at the buffer edges.
  -- Neovim still applies its own margin while the viewport is moving.
  local margin = config.respect_scrolloff and data.scrolloff or 0
  if cursor_only then
    -- gj/gk move the view only when the cursor crosses its screen margin.
    if direction < 0 then
      return false, not data.first_line_visible or data.win_lines_above_cursor > margin
    end
    return false, not data.last_line_visible or data.lines_below_cursor > margin
  end
  if direction < 0 and data.first_line_visible then
    return false,
      move_cursor and config.cursor_scrolls_alone and data.win_lines_above_cursor > margin
  end
  if direction > 0 and data.last_line_visible then
    if not move_cursor then
      -- Viewport-only motion can expose empty rows until EOF reaches the top.
      return data.lines_below_cursor > 0 or data.win_lines_above_cursor > 0, false
    end
    if data.lines_below_cursor <= margin then
      return false, false
    end
    if config.stop_eof then
      return false, config.cursor_scrolls_alone
    end
  end
  return true, move_cursor and not cursor_in_scrolloff(data, direction)
end

return logic
