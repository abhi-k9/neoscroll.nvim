-- Native pages, alignments, counted motions, clipped half-pages and jumps
-- share this path because Neovim can compute their exact destination.
local animations = require("neoscroll.scroll")
local window = require("neoscroll.window")

local function between(first, last, progress)
  return math.floor(first + (last - first) * progress + 0.5)
end

-- A closed fold may cover thousands of buffer lines but occupies one
-- display row. Ask Neovim for the row containing each intermediate step.
-- Limit the lookup so large counts never require walking the whole buffer.
local function row_path(first, last, limit)
  if first == last then
    return
  end
  local low, high = math.min(first, last), math.max(first, last)
  local range = { start_row = low - 1, end_row = high - 2, max_height = limit }
  local height = vim.api.nvim_win_text_height(0, range).all
  if height == high - low or height >= limit then
    return
  end
  return function(progress)
    local row = between(0, height, first == low and progress or 1 - progress)
    if row == height then
      return high
    end
    range.max_height = row + 1
    return vim.api.nvim_win_text_height(0, range).end_row + 1
  end,
    height
end

-- Neovim adjusts partial characters and partial screen rows on redraw.
-- Resolve those offsets now so the next frame sees the same view and
-- doesn't mistake the adjustment for a manual cursor or viewport change.
local function restore_frame(view, winid)
  if view.skipcol > 0 then
    local info = vim.fn.getwininfo(winid)[1]
    local first = math.max(1, info.width - info.textoff)
    local width = first
    -- With 'cpoptions' flag n, continuation rows use the number column.
    if vim.o.cpoptions:find("n") and (vim.wo.number or vim.wo.relativenumber) then
      local last = vim.wo.number and vim.fn.line("$") or info.height
      width = width + math.max(vim.wo.numberwidth, #tostring(last) + 1)
    end
    local rows = math.floor((view.skipcol - first) / width + 0.5)
    view.skipcol = rows < 0 and 0 or first + rows * width
  end
  if view.col > 0 then
    -- cursor() snaps a byte offset to the start of its character.
    vim.fn.cursor(view.lnum, view.col + 1)
    view.col = vim.fn.col(".") - 1
  end
  vim.fn.winrestview(view)
end

-- Let Neovim resolve folds, scrolloff and cursor columns once. Both axes then
-- approach the saved destination together, including at the buffer edges.
---@param keys string Native Normal-mode command with any count and translated control keys.
---@param opts neoscroll.ScrollOpts
---@param kind string Identifies motions that can reuse the active animation in this window.
---@param command? string Specific key when different commands share a session.
local function move(keys, opts, kind, command)
  local animation = animations.prepare(opts, kind)
  if not animation then
    return
  end
  local winid = animation.winid
  local extend = animation.session and animation.kind ~= "jump" and animation.kind ~= "align"
  local function plan()
    -- Plan page keys in input order, including reversals. Neovim resolves
    -- counts, folds and boundaries from the pending destination. The visible
    -- view is only the starting point of the next animation segment.
    local origin = vim.fn.winsaveview()
    local row = vim.fn.winline()
    if extend then
      vim.fn.winrestview(animation.destination)
    end
    -- normal! bypasses the plugin's own mappings while resolving the target.
    local ok, err = pcall(vim.cmd.normal, { bang = true, args = { keys } })
    local rows = math.abs(vim.fn.winline() - row)
    local destination = vim.fn.winsaveview()
    -- Restore the starting view in the same callback, before any frame draws.
    vim.fn.winrestview(origin)
    if not ok then
      error(err)
    end
    local views = { origin = origin, destination = destination, rows = rows }
    if animation.kind == "page" then
      local limit = 4 * vim.api.nvim_win_get_height(winid)
      views.top, views.top_rows = row_path(origin.topline, destination.topline, limit)
      views.cursor, views.cursor_rows = row_path(origin.lnum, destination.lnum, limit)
    end
    return views
  end
  local views = window.call(winid, plan)
  local origin, destination = views.origin, views.destination
  if origin.lnum == destination.lnum and vim.deep_equal(origin, destination) then
    -- Opposite keys may cancel all travel before the first frame moves.
    animation:tear_down()
    return
  end

  if kind == "align" and opts.duration == nil then
    -- Measure the effective screen-row change after Neovim has constrained
    -- the margin. Counted commands can also move to a distant buffer line.
    local height = vim.api.nvim_win_get_height(winid)
    local distance =
      math.max(views.rows, math.min(height, math.abs(destination.lnum - origin.lnum)))
    opts.duration = (opts.half_win_duration or 250) * distance / (height / 2)
  end
  command = command or kind
  local repeated = extend and kind ~= "align" and animation.command == command
  animation.repeats = repeated and animation.repeats + 1 or 0
  animation.command = command
  animation.distance = math.max(
    views.rows,
    views.cursor_rows or math.abs(destination.lnum - origin.lnum),
    views.top_rows or math.abs(destination.topline - origin.topline)
  )
  -- A screenful can travel within one wrapped line. Its buffer line and
  -- cursor row may both stay fixed even as the clipped text changes.
  if
    animation.kind == "page"
    and origin.topline == destination.topline
    and origin.skipcol ~= destination.skipcol
  then
    local width = vim.api.nvim_win_get_width(winid)
    local rows = math.ceil(math.abs(destination.skipcol - origin.skipcol) / width)
    animation.distance = math.max(animation.distance, rows)
  end
  animation.destination = destination
  animation.opts = opts
  local function render(progress)
    window.call(winid, function()
      -- Use the native view verbatim at the endpoint, including the saved
      -- preferred column and offsets within wrapped lines.
      if progress >= 1 then
        vim.fn.winrestview(destination)
      else
        local view = {}
        for field, value in pairs(destination) do
          view[field] = between(origin[field], value, progress)
        end
        if views.top then
          view.topline = views.top(progress)
        end
        if views.cursor then
          view.lnum = views.cursor(progress)
        end
        if animation.kind == "page" and origin.topline ~= destination.topline then
          -- A wrapped offset only belongs to the line it was saved on.
          if origin.skipcol > 0 and view.lnum == origin.topline then
            view.topline = origin.topline
          elseif destination.skipcol > 0 and view.lnum == destination.topline then
            view.topline = destination.topline
          else
            view.skipcol = 0
          end
        end
        restore_frame(view, winid)
      end
    end)
    return progress < 1
  end
  animation:start(render)
end

return { move = move }
