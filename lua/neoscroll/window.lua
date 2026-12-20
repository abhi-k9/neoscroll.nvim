-- Measurements for one step in one window. Buffer line numbers identify the
-- text, while screen rows measure how far the cursor can travel in this view.
---@class neoscroll.WindowData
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

-- winsaveview() also includes curswant, which can change on redraw even
-- when both the cursor and the viewport stayed in place.
function window.cursor_moved(before, after)
  return before.lnum ~= after.lnum or before.col ~= after.col or before.coladd ~= after.coladd
end

function window.viewport_moved(before, after)
  return before.topline ~= after.topline
    or before.topfill ~= after.topfill
    or before.leftcol ~= after.leftcol
    or before.skipcol ~= after.skipcol
end

-- winrestview() can leave 'scrolloff' adjustments pending until redraw.
-- Resolve them before recording the view used to detect user input.
function window.rendered_view()
  vim.fn.winline()
  return vim.fn.winsaveview()
end

-- In Select mode a printable Normal command such as "1gj" replaces text.
-- A preview in another split may still scroll while the user types here.
function window.can_move(winid)
  if not vim.api.nvim_win_is_valid(winid) then
    return false
  end
  if winid ~= 0 and winid ~= vim.api.nvim_get_current_win() then
    return true
  end
  local mode = vim.fn.mode(1)
  return mode == "n" or mode == "v" or mode == "V" or mode == vim.keycode("<C-v>")
end

-- w0 and w$ are buffer line numbers. winline() and screenpos() give display
-- rows, which can differ in the presence of folds, wrapped or virtual lines.
---@return neoscroll.WindowData
local function get_data()
  local last_line = vim.fn.line("$")
  local t = {
    -- vim.o resolves the target window's local override or inherited global value.
    scrolloff = vim.o.scrolloff,
    window_height = vim.fn.winheight(0),
    cursor_win_line = vim.fn.winline(),
  }
  -- With smoothscroll, buffer line 1 can be clipped above the viewport.
  t.first_line_visible = vim.fn.line("w0") == 1 and vim.fn.winsaveview().skipcol == 0
  t.last_line_visible = vim.fn.line("w$") == last_line
  t.win_lines_below_cursor = t.window_height - t.cursor_win_line
  t.win_lines_above_cursor = t.cursor_win_line - 1
  if t.last_line_visible then
    -- screenpos includes wrapped rows, concealment, folds and virtual lines.
    local end_col = math.max(1, vim.fn.col({ last_line, "$" }) - 1)
    local last_row = vim.fn.screenpos(0, last_line, end_col).row
    if last_row > 0 then
      local cursor_row = vim.fn.screenpos(0, vim.fn.line("."), vim.fn.col(".")).row
      t.lines_below_cursor = math.max(0, last_row - cursor_row)
    else
      -- The last character can be inside a fold or a partially clipped
      -- wrapped line. Count screen rows from the cursor's wrapped segment,
      -- excluding filler above it and virtual rows below the last line.
      local height = vim.api.nvim_win_text_height(0, {
        start_row = vim.fn.line(".") - 1,
        start_vcol = vim.fn.virtcol(".") - 1,
        end_row = last_line - 1,
        max_height = t.window_height + 1,
      })
      t.lines_below_cursor = math.max(0, height.all - 1)
      t.last_line_visible = t.lines_below_cursor <= t.win_lines_below_cursor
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
