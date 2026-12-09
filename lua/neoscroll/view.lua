-- Centered half-pages, half-pages inside a clipped wrap, and buffer jumps
-- share this path because Neovim can compute their exact destination.
local animations = require("neoscroll.scroll")
local config = require("neoscroll.config").opts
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
  if not winid or winid == 0 then winid = vim.api.nvim_get_current_win() end
  if not vim.api.nvim_win_is_valid(winid) then return end
  local animation = animations.get(winid)
  if animation and (not animation:valid() or animation.kind ~= kind) then
    animation:tear_down()
    -- Teardown calls the user's post-hook, which may start a replacement here.
    if animations.get(winid) then return end
    animation = nil
  end
  local function plan()
    -- Extend a repeated half-page from its pending destination. A native jump
    -- records the visible origin in the jumplist, so plan it from that origin.
    local origin = vim.fn.winsaveview()
    if animation and kind ~= "jump" then vim.fn.winrestview(animation.destination) end
    -- normal! bypasses the plugin's own mappings while resolving the target.
    local ok, err = pcall(vim.cmd.normal, { bang = true, args = { keys } })
    local destination = vim.fn.winsaveview()
    -- Restore the starting view in the same callback, before any frame draws.
    vim.fn.winrestview(origin)
    if not ok then error(err) end
    return { origin, destination }
  end
  local views = window.call(winid, plan)
  local origin, destination = views[1], views[2]
  if not animation and vim.deep_equal(origin, destination) then return end

  animation = animation or animations.new(winid)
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
  local function start()
    if not animation.session then animation:set_up() end
    if animation.session then
      animation:animate((opts.duration or 250) * config.duration_multiplier, opts.easing, render)
    end
  end
  local ok, err = pcall(start)
  if not ok then
    animation:tear_down()
    error(err)
  end
end

return { move = move }
