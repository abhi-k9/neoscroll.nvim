-- Relative motions accumulate signed screen rows for one target window.
local animations = require("neoscroll.scroll")
local window = require("neoscroll.window")
local config = require("neoscroll.config").opts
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

---Apply one native scroll step and credit the displayed rows it traversed.
---@param lines_to_scroll integer
---@param scroll_window boolean
---@param scroll_cursor boolean
---@return boolean advanced False at a blocked motion or when the view and cursor both stayed put.
local function step(self, lines_to_scroll, scroll_window, scroll_cursor)
  local direction = lines_to_scroll > 0 and 1 or -1
  local function move()
    local before = vim.fn.winsaveview()
    local row = vim.fn.winline()
    local function normal(keys)
      vim.cmd.normal({ bang = true, args = { keys } })
    end
    -- Scrolling the view can already displace the cursor. Measure its new
    -- row before using gj/gk to bring it back to the anchor.
    if scroll_window then
      normal(direction > 0 and ctrl_e or ctrl_y)
    end
    if scroll_cursor then
      local rows = 1
      if scroll_window then
        rows = direction * (self.initial_cursor_win_line - vim.fn.winline())
      end
      if rows > 0 then
        normal(tostring(rows) .. (direction > 0 and "gj" or "gk"))
      end
    end
    local after = vim.fn.winsaveview()
    local cursor_moved = before.lnum ~= after.lnum
      or before.col ~= after.col
      or before.coladd ~= after.coladd
    local view_moved = before.topline ~= after.topline
      or before.skipcol ~= after.skipcol
      or before.topfill ~= after.topfill
    if not cursor_moved and not view_moved then
      return 0
    end
    -- A stationary cursor is a screen-row reference when a wrapped line or
    -- virtual text moves through the viewport in a single native scroll.
    if not cursor_moved then
      return math.max(1, math.abs(vim.fn.winline() - row))
    end
    return 1
  end
  -- Let the frame's protected call report errors after releasing resources.
  local rows = move()
  if rows == 0 then
    return false
  end
  self.relative_line = self.relative_line + direction * math.min(rows, math.abs(lines_to_scroll))
  return true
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
  require("neoscroll.config").validate_motion(opts)
  -- In the Neovim API, 0 means the window that is current at the time of the
  -- call. Keep its actual ID so later frames still address the same split.
  local winid = opts.winid == 0 and vim.api.nvim_get_current_win() or opts.winid
  if not window.can_move(winid) then
    return
  end
  opts.winid = winid
  local scroll = animations.get(winid)
  -- Relative input can extend an existing row target. A saved-view motion
  -- (kind is set) or a change to move_cursor needs a fresh session.
  if
    scroll
    and (
      not scroll:valid()
      or scroll.kind
      or scroll.opts.move_cursor ~= opts.move_cursor
      or scroll.opts.cursor_only ~= opts.cursor_only
    )
  then
    local buf = vim.api.nvim_win_get_buf(winid)
    scroll:tear_down()
    -- A post-hook may already have started a newer motion.
    if
      animations.get(winid)
      or not window.can_move(winid)
      or vim.api.nvim_win_get_buf(winid) ~= buf
    then
      return
    end
    scroll = nil
  end
  scroll = scroll or animations.new(winid)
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
  -- Anchor the cursor to a screen row while the view moves. Near a margin,
  -- use the row Neovim allows under 'scrolloff'.
  local data = window.get_data(winid)
  local half_window = math.floor(data.window_height / 2)
  if data.scrolloff >= half_window then
    scroll.initial_cursor_win_line = half_window
  elseif data.win_lines_above_cursor <= data.scrolloff then
    scroll.initial_cursor_win_line = data.scrolloff + 1
  elseif data.win_lines_below_cursor <= data.scrolloff then
    scroll.initial_cursor_win_line = data.window_height - data.scrolloff
  else
    scroll.initial_cursor_win_line = data.cursor_win_line
  end
  local origin = scroll.relative_line
  local distance = math.abs(scroll:lines_to_scroll())
  scroll.distance = distance
  -- A pre-hook may change the window geometry before the first frame.
  local initial = not config.pre_hook and data
  local function render_rows(progress, immediate)
    -- Move the first row immediately. Later frames catch up to elapsed time,
    -- yielding after 4 ms of row operations so input can run between batches.
    local due = math.min(distance, 1 + math.floor((distance - 1) * progress))
    local deadline = vim.uv.hrtime() + FRAME_BUDGET_NS
    while math.abs(scroll.relative_line - origin) < due do
      local left = scroll:lines_to_scroll()
      -- Even within one frame, a single step can expose EOF or put the
      -- cursor inside 'scrolloff'. Recheck before issuing the next motion.
      local geometry = initial or window.get_data(0)
      initial = nil
      local move_window, move_cursor =
        logic.who_scrolls(geometry, opts.move_cursor, left, opts.cursor_only)
      if not (move_window or move_cursor) or not step(scroll, left, move_window, move_cursor) then
        return false
      end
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
  -- Enter a background window once per frame. All the native steps and
  -- geometry queries in that batch run in the same window context.
  scroll:start(function(progress, immediate)
    return window.call(winid, function()
      return render_rows(progress, immediate)
    end)
  end)
end

return { move = move }
