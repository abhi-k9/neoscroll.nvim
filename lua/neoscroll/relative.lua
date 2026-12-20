-- Relative motions accumulate signed screen rows for one target window.
local animations = require("neoscroll.scroll")
local window = require("neoscroll.window")
local settings = require("neoscroll.config")
local config = settings.opts
local logic = require("neoscroll.logic")
local FRAME_BUDGET_NS = 4 * 1000 * 1000
local MAX_QUEUED_STEPS = 5
local ctrl_y = vim.keycode("<C-y>")
local ctrl_e = vim.keycode("<C-e>")

-- Round fractional window distances symmetrically. Even a tiny nonzero
-- fraction should move one row in a short split.
local function row_count(distance, winid)
  if distance == math.floor(distance) then
    return distance
  end
  local height = vim.api.nvim_win_get_height(winid)
  local rows = math.max(1, math.floor(math.abs(distance) * height + 0.5))
  return distance < 0 and -rows or rows
end

local function normal(keys)
  vim.cmd.normal({ bang = true, args = { keys } })
end

-- Keep the cursor on its original screen row within Neovim's scroll margin.
-- Recompute the anchor when a split resizes between frames.
local function cursor_anchor(data)
  local half_window = math.max(1, math.floor(data.window_height / 2))
  if data.scrolloff >= half_window then
    return half_window
  end
  return math.max(
    data.scrolloff + 1,
    math.min(data.cursor_win_line, data.window_height - data.scrolloff)
  )
end

-- Return the number of screen rows actually traversed. The frame owns
-- window context and catches any native command error before teardown.
local function advance(before, geometry, anchor, direction, scroll_window, scroll_cursor)
  -- Scrolling the view can already displace the cursor. Measure its new
  -- row before using gj/gk to bring it back to the anchor.
  if scroll_window then
    normal(direction > 0 and ctrl_e or ctrl_y)
  end
  if scroll_cursor then
    local rows = 1
    if scroll_window then
      rows = direction * (anchor - vim.fn.winline())
    end
    if rows > 0 then
      normal(tostring(rows) .. (direction > 0 and "gj" or "gk"))
    end
  end
  local after = vim.fn.winsaveview()
  if window.cursor_moved(before, after) then
    return 1, after
  end
  if not window.viewport_moved(before, after) then
    return 0, after
  end
  -- With a stationary cursor, its change in screen row measures how much
  -- wrapped or virtual text passed through the viewport.
  return math.max(1, math.abs(vim.fn.winline() - geometry.cursor_win_line)), after
end

---@type neoscroll.ScrollOpts
local default_scroll_opts = {
  move_cursor = true,
  cursor_only = false,
  winid = 0,
}

---Start a relative scroll or retarget the active one in the same window.
---@param lines number
---@param opts neoscroll.ScrollOpts
local function move(lines, opts)
  assert(type(lines) == "number" and math.abs(lines) < math.huge, "lines must be a finite number")
  if lines == 0 then
    return
  end
  opts = vim.tbl_extend("force", default_scroll_opts, opts or {})
  settings.validate_motion(opts)
  local scroll = animations.prepare(opts)
  if not scroll then
    return
  end
  local winid = scroll.winid
  scroll.opts = opts
  lines = row_count(lines, winid)
  local remaining = scroll:lines_to_scroll()
  if remaining * lines < 0 then
    -- Opposite input first cancels queued travel. Only the part of this
    -- keypress left after braking can actually move in the new direction.
    scroll.repeats = 0
    local reversal = math.max(0, math.abs(lines) - math.abs(remaining))
    scroll.target_line = scroll.relative_line + (lines < 0 and -reversal or reversal)
  else
    scroll.repeats = remaining == 0 and 0 or scroll.repeats + 1
    local queued = math.min(math.abs(remaining + lines), MAX_QUEUED_STEPS * math.abs(lines))
    scroll.target_line = scroll.relative_line + (lines < 0 and -queued or queued)
  end
  if scroll:lines_to_scroll() == 0 then
    scroll:tear_down()
    return
  end
  local data = window.get_data(winid)
  local origin = scroll.relative_line
  local distance = math.abs(scroll:lines_to_scroll())
  scroll.distance = distance
  -- A pre-hook may change the window geometry before the first frame.
  local initial = not config.pre_hook and data
  local anchor
  local direction = scroll:lines_to_scroll() > 0 and 1 or -1
  local function render_rows(progress, immediate)
    -- Move the first row immediately. Later frames catch up to elapsed time,
    -- yielding after 4 ms of row operations so input can run between batches.
    local due = math.min(distance, 1 + math.floor((distance - 1) * progress))
    local deadline = vim.uv.hrtime() + FRAME_BUDGET_NS
    local before
    if scroll.session.resized then
      anchor = nil
    end
    while math.abs(scroll.relative_line - origin) < due do
      local left = scroll:lines_to_scroll()
      -- Even within one frame, a single step can expose EOF or put the
      -- cursor inside 'scrolloff'. Recheck before issuing the next motion.
      local geometry = initial or window.get_data(0)
      initial = nil
      anchor = anchor or cursor_anchor(geometry)
      local move_window, move_cursor =
        logic.who_scrolls(geometry, opts.move_cursor, left, opts.cursor_only)
      if not (move_window or move_cursor) then
        return false
      end
      -- Within a batch the previous step's final view is the next step's
      -- starting point. Re-read it after each yield to the editor.
      local rows
      rows, before = advance(
        before or vim.fn.winsaveview(),
        geometry,
        anchor,
        direction,
        move_window,
        move_cursor
      )
      if rows == 0 then
        return false
      end
      scroll.relative_line = scroll.relative_line + direction * math.min(rows, math.abs(left))
      if not scroll.session or (not immediate and vim.uv.hrtime() >= deadline) then
        break
      end
    end
    return scroll:lines_to_scroll() ~= 0
  end
  -- Skip hooks and timers for a new motion that cannot take its first step.
  if not scroll.session then
    local move_window, move_cursor =
      logic.who_scrolls(data, opts.move_cursor, lines, opts.cursor_only)
    if not (move_window or move_cursor) then
      return
    end
  end
  -- Run every native step in a batch within one window context.
  scroll:start(function(progress, immediate)
    return window.call(winid, function()
      return render_rows(progress, immediate)
    end)
  end)
end

return { move = move }
