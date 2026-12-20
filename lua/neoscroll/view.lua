-- Alignments, counted motions, centered or clipped half-pages and jumps
-- share this path because Neovim can compute their exact destination.
local animations = require("neoscroll.scroll")
local window = require("neoscroll.window")

local function between(first, last, progress)
  return math.floor(first + (last - first) * progress + 0.5)
end

-- Let Neovim resolve folds, scrolloff and cursor columns once. Both axes then
-- approach the saved destination together, including at the buffer edges.
---@param keys string Native Normal-mode command with any count and translated control keys.
---@param opts neoscroll.ScrollOpts
---@param kind string Identifies motions that can reuse the active animation in this window.
---@param command? string Direction-specific key for centered half-pages.
local function move(keys, opts, kind, command)
  local animation = animations.prepare(opts, kind)
  if not animation then
    return
  end
  local winid = animation.winid
  local extend = animation.session and kind ~= "jump" and kind ~= "align"
  local function plan()
    -- Plan centered keys in input order, including reversals. Neovim resolves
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
    return { origin, destination, rows }
  end
  local views = window.call(winid, plan)
  local origin, destination = views[1], views[2]
  if origin.lnum == destination.lnum and vim.deep_equal(origin, destination) then
    -- Opposite keys may cancel all travel before the first frame moves.
    animation:tear_down()
    return
  end

  if kind == "align" and opts.duration == nil then
    -- Measure the effective screen-row change after Neovim has constrained
    -- the margin. Counted commands can also move to a distant buffer line.
    local height = vim.api.nvim_win_get_height(winid)
    local distance = math.max(views[3], math.min(height, math.abs(destination.lnum - origin.lnum)))
    opts.duration = (opts.half_win_duration or 250) * distance / (height / 2)
  end
  animation.repeats = extend and animation.command == command and animation.repeats + 1 or 0
  animation.command = command
  animation.distance = math.max(
    views[3],
    math.abs(destination.lnum - origin.lnum),
    math.abs(destination.topline - origin.topline)
  )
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
        vim.fn.winrestview(view)
      end
    end)
    return progress < 1
  end
  animation:start(render)
end

return { move = move }
