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
local function move(keys, opts, kind)
  local winid = opts.winid
  if not winid or winid == 0 then
    winid = vim.api.nvim_get_current_win()
  end
  if not window.can_move(winid) then
    return
  end
  local animation = animations.get(winid)
  if animation and (not animation:valid() or animation.kind ~= kind) then
    local buf = vim.api.nvim_win_get_buf(winid)
    animation:tear_down()
    -- Teardown calls the user's post-hook, which may start a replacement here.
    if
      animations.get(winid)
      or not window.can_move(winid)
      or vim.api.nvim_win_get_buf(winid) ~= buf
    then
      return
    end
    animation = nil
  end
  local function plan()
    -- Extend a repeated half-page from its pending destination. A native jump
    -- records the visible origin in the jumplist, so plan it from that origin.
    local origin = vim.fn.winsaveview()
    local row = vim.fn.winline()
    if animation and kind ~= "jump" and kind ~= "align" then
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
  if not animation and vim.deep_equal(origin, destination) then
    return
  end

  if kind == "align" then
    -- Measure the effective screen-row change after Neovim has constrained
    -- the margin. Counted commands can also move to a distant buffer line.
    local height = vim.api.nvim_win_get_height(winid)
    local distance = math.max(views[3], math.min(height, math.abs(destination.lnum - origin.lnum)))
    opts.duration = (opts.half_win_duration or 250) * distance / (height / 2)
  end
  local extend = animation and kind ~= "jump" and kind ~= "align"
  animation = animation or animations.new(winid)
  animation.repeats = extend and animation.repeats + 1 or 0
  animation.distance = math.max(
    views[3],
    math.abs(destination.lnum - origin.lnum),
    math.abs(destination.topline - origin.topline)
  )
  animation.kind = kind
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
