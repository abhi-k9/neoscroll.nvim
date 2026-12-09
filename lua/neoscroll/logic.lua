-- Relative scrolling asks two independent questions on every step. A view
-- pinned at EOF may still allow the cursor to reach the last line.
local config = require("neoscroll.config").opts

local logic = {}

---Window rules for when to stop scrolling
---@param data neoscroll.WindowData
---@param move_cursor boolean
---@param direction integer
---@return boolean
local function window_reached_limit(data, move_cursor, direction)
  if data.last_line_visible and direction > 0 then
    if move_cursor then
      if config.stop_eof and data.last_line_visible then
        return true
      elseif config.respect_scrolloff and data.lines_below_cursor <= data.scrolloff then
        return true
      else
        return data.lines_below_cursor == 0
      end
    else
      -- A viewport-only scroll can expose empty rows below EOF until the
      -- cursor reaches the end of the text and sits at the top of the window.
      return data.lines_below_cursor == 0 and data.win_lines_above_cursor == 0
    end
  elseif data.first_line_visible and direction < 0 then
    return true
  else
    return false
  end
end

---Cursor rules for when to stop scrolling
---@param data neoscroll.WindowData
---@param direction integer
---@return boolean
local function cursor_reached_limit(data, direction)
  if data.first_line_visible and direction < 0 then
    if config.respect_scrolloff and data.win_lines_above_cursor <= data.scrolloff then
      return true
    end
    return data.win_lines_above_cursor == 0
  elseif data.last_line_visible and direction > 0 then
    if config.respect_scrolloff and data.lines_below_cursor <= data.scrolloff then
      return true
    end
    return data.lines_below_cursor == 0
  else
    return false
  end
end

---Neovim can move the cursor as a side effect of scrolling near a margin.
---Suppress the additional cursor step when that automatic movement applies.
---@param data neoscroll.WindowData
---@param direction integer
---@return boolean cursor_in_scrolloff
local function cursor_in_scrolloff(data, direction)
  local scrolloff = data.scrolloff
  if direction < 0 then
    if data.last_line_visible then
      -- Blank rows below EOF still separate the cursor from the window edge.
      -- Apply the usual bottom margin when EOF fills the last screen row.
      return data.win_bottom_line_eof and data.win_lines_below_cursor <= scrolloff
    else
      return data.win_lines_below_cursor <= scrolloff
    end
  else
    return data.win_lines_above_cursor <= scrolloff
  end
end

---Decide which native motions to issue for this step from the window snapshot.
---@param data neoscroll.WindowData
---@param move_cursor boolean
---@param direction integer Signed remaining distance. Positive scrolls down, negative scrolls up.
---@return boolean window_scrolls Issue a native viewport step.
---@return boolean cursor_scrolls Allow an explicit cursor step after moving the viewport, or on its own.
function logic.who_scrolls(data, move_cursor, direction)
  if direction == 0 then
    error("Direction cannot be zero")
  end
  local window_scrolls
  window_scrolls = not window_reached_limit(data, move_cursor, direction)
  if not move_cursor then
    return window_scrolls, false
  elseif window_scrolls then
    return true, not cursor_in_scrolloff(data, direction)
  elseif config.cursor_scrolls_alone then
    return false, not cursor_reached_limit(data, direction)
  else
    return false, false
  end
end

return logic
