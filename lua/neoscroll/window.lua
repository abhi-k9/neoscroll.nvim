-- Measurements for one step in one window. Buffer line numbers identify the
-- text, while screen rows measure how far the cursor can travel in this view.
---@class neoscroll.WindowData
---@field win_top_line integer Line number of the topmost line of the window
---@field win_bottom_line integer Line number of the bottommost line of the window
---@field last_line integer Last line of the file
---@field first_line_visible boolean First line is visible in the window
---@field last_line_visible boolean Last line is visible in the window
---@field window_height integer Height of the window
---@field cursor_win_line integer Row number of the cursor position in the window
---@field win_lines_below_cursor integer Number of window rows below the cursor
---@field win_lines_above_cursor integer Number of window rows above the cursor
---@field lines_below_cursor integer Number of lines below the cursor until the end of file or window
---@field win_bottom_line_eof boolean The end of the file occupies the window's last screen row.
---@field scrolloff integer Effective scroll margin after resolving the window-local override.

local window = {}

---Count buffer lines below this one, treating each closed fold as one line.
---Used as a fallback when the last character has no visible screen position.
---@param line integer One-based buffer line in the current window.
---@return integer
function window.get_lines_below(line)
  local last_line = vim.fn.line("$")
  local lines_below = 0
  local last_folded_line = vim.fn.foldclosedend(line)
  if last_folded_line ~= -1 then
    line = last_folded_line
  end
  while line < last_line do
    lines_below = lines_below + 1
    line = line + 1
    last_folded_line = vim.fn.foldclosedend(line)
    if last_folded_line ~= -1 then
      line = last_folded_line
    end
  end
  return lines_below
end

function window.scrolloff()
  -- A local value of -1 inherits the global option. Zero is an explicit
  -- override and must survive even when the global margin is positive.
  local window_scrolloff = vim.wo.scrolloff
  if window_scrolloff == -1 then
    return vim.go.scrolloff
  else
    return window_scrolloff
  end
end

-- w0 and w$ are buffer line numbers. winline() and screenpos() give display
-- rows, which can differ in the presence of folds, wrapped or virtual lines.
---@return neoscroll.WindowData
local function get_data()
  local t = {
    win_top_line = vim.fn.line("w0"),
    win_bottom_line = vim.fn.line("w$"),
    last_line = vim.fn.line("$"),
    scrolloff = window.scrolloff(),
    window_height = vim.fn.winheight(0),
    cursor_win_line = vim.fn.winline(),
  }
  -- With smoothscroll, buffer line 1 can be clipped above the viewport.
  t.first_line_visible = t.win_top_line == 1 and (vim.fn.winsaveview().skipcol or 0) == 0
  t.last_line_visible = t.win_bottom_line == t.last_line
  t.win_lines_below_cursor = t.window_height - t.cursor_win_line
  t.win_lines_above_cursor = t.cursor_win_line - 1
  if t.last_line_visible then
    -- screenpos includes wrapped rows, concealment, folds and virtual lines.
    local end_col = math.max(1, vim.fn.col({ t.last_line, "$" }) - 1)
    local last_row = vim.fn.screenpos(0, t.last_line, end_col).row
    if last_row > 0 then
      local cursor_row = vim.fn.screenpos(0, vim.fn.line("."), vim.fn.col(".")).row
      t.lines_below_cursor = math.max(0, last_row - cursor_row)
    else
      t.lines_below_cursor = window.get_lines_below(vim.fn.line("."))
      if vim.wo.wrap and vim.fn.foldclosed(t.last_line) == -1 then
        -- w$ can already name the last line while its wrapped tail is still
        -- below the screen. Allow the next step to reveal that tail.
        t.last_line_visible = false
      end
    end
    t.win_bottom_line_eof = t.lines_below_cursor == t.win_lines_below_cursor
  else
    t.lines_below_cursor = t.win_lines_below_cursor
    t.win_bottom_line_eof = false
  end
  return t
end

---Run window-relative Vim functions in the target window's context.
---@generic T
---@param winid integer
---@param fn fun(): T
---@return T
function window.call(winid, fn)
  if winid == 0 or winid == vim.api.nvim_get_current_win() then
    return fn()
  end
  return vim.api.nvim_win_call(winid, fn)
end

---@param winid integer
---@return neoscroll.WindowData
function window.get_data(winid)
  return window.call(winid, get_data)
end

return window
