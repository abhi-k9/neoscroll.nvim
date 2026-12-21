-- Both motion paths use this per-window timer. The caller renders each frame
-- and reports whether it has work left. The session owns cleanup in either case.
local settings = require("neoscroll.config")
local config = settings.opts
local window = require("neoscroll.window")
local state = require("neoscroll.state")
local FRAME_MS = 16
local timing = require("neoscroll.timing")

local scroll = {}
scroll.__index = scroll
-- Each window owns one active animation. Its buffer can change while the
-- window ID stays valid, so each frame checks both against the stored session.
local active = {}

function scroll.get(winid)
  return active[winid]
end

---Resolve a motion's target once. Window zero means the current split at
---call time. A running session can only be extended by a compatible motion.
---@param opts neoscroll.ScrollOpts
---@param kind? string Nil for relative row movement.
function scroll.prepare(opts, kind)
  local winid = opts.winid
  if not winid or winid == 0 then
    winid = vim.api.nvim_get_current_win()
  end
  if not window.can_move(winid) then
    return
  end
  local motion = active[winid]
  if motion then
    if motion:valid() then
      -- An alignment after a native page places the pending cursor, even
      -- if the visible cursor hasn't reached its new line yet.
      if motion.kind == "page" and kind == "align" then
        opts.move_cursor = true
        return motion
      end
      if
        motion.kind == kind
        and motion.opts.move_cursor == opts.move_cursor
        and motion.opts.cursor_only == opts.cursor_only
      then
        return motion
      end
    end
    local buf = vim.api.nvim_win_get_buf(winid)
    motion:tear_down()
    -- A post-hook can close the window, replace the buffer or start a new
    -- motion. Never overwrite the result with this older request.
    if active[winid] or not window.can_move(winid) or vim.api.nvim_win_get_buf(winid) ~= buf then
      return
    end
  end
  return setmetatable({ winid = winid, kind = kind, relative_line = 0, target_line = 0 }, scroll)
end

---Check that the active session still owns the window and buffer it started in.
function scroll:valid()
  local session = self.session
  if
    not session
    or not window.can_move(self.winid)
    or vim.api.nvim_win_get_buf(self.winid) ~= session.buf
  then
    return false
  end
  -- A user can scroll the view without moving the cursor (e.g. normal! zt).
  if not session.view then
    return true
  end
  local view = window.call(self.winid, vim.fn.winsaveview)
  -- Closing another split can reflow this view around the same cursor.
  session.resized = session.height ~= vim.api.nvim_win_get_height(self.winid)
    or session.width ~= vim.api.nvim_win_get_width(self.winid)
  return not session.interrupted
    and not window.cursor_moved(session.view, view)
    and (session.resized or not window.viewport_moved(session.view, view))
    and vim.api.nvim_buf_get_changedtick(session.buf) == session.tick
end

-- Both positions are signed row offsets from the start of the session.
function scroll:lines_to_scroll()
  return self.target_line - self.relative_line
end

function scroll:set_up(immediate)
  local session = self.session
  session.started = true
  if not immediate and self.kind == "jump" then
    -- CTRL-O can return to the origin before the first frame has moved.
    -- Cursor coordinates alone cannot distinguish that from inactivity.
    local back = vim.keycode("<C-o>")
    session.listener = vim.on_key(function(key)
      if key == back and vim.api.nvim_get_current_win() == self.winid then
        session.interrupted = true
      end
    end)
  end
  -- Capture the matching cleanup before calling user code. The pre-hook
  -- may stop this session, close the window, change setup or raise an error.
  session.post_hook = config.post_hook
  if config.pre_hook then
    window.call(self.winid, function()
      config.pre_hook(session.info)
    end)
  end
  if self.session ~= session then
    return
  end
  if not self:valid() then
    self:tear_down()
    return
  end

  if not immediate then
    state.acquire(self.winid, session, self.opts.move_cursor)
  end
end

function scroll:tear_down()
  local session = self.session
  if not session then
    return
  end
  -- Detach before running user code. A post-hook can immediately start a new
  -- motion in this same window.
  self.session = nil
  self.frame = nil
  active[self.winid] = nil
  if session.listener then
    vim.on_key(nil, session.listener)
  end
  if self.timer then
    self.timer:stop()
    self.timer:close()
  end
  -- A highlighter can fail to restart if its parser disappeared mid-motion.
  -- The user's cleanup must still run in that case.
  local released, err = pcall(state.release, self.winid, session)
  if session.post_hook then
    -- A closed preview or a buffer switch can invalidate the original
    -- window context. Give the hook its original buffer whenever possible.
    local hook = function()
      session.post_hook(session.info)
    end
    if
      vim.api.nvim_win_is_valid(self.winid)
      and vim.api.nvim_win_get_buf(self.winid) == session.buf
    then
      window.call(self.winid, hook)
    elseif vim.api.nvim_buf_is_loaded(session.buf) then
      vim.api.nvim_buf_call(session.buf, hook)
    else
      hook()
    end
  end
  if not released then
    error(err)
  end
end

---Start or retarget a motion. A pre-hook can close the window during setup.
---@param frame fun(progress: number, immediate?: boolean): boolean
function scroll:start(frame)
  -- Publish ownership before invoking a timing callback or a hook. Either
  -- can cancel or replace the request, including on the same session.
  if not self.session then
    self.session = { buf = vim.api.nvim_win_get_buf(self.winid), info = self.opts.info }
    active[self.winid] = self
  end
  self.frame = frame
  local ok, err = pcall(function()
    -- A macro's next command must see the finished motion, even if a long
    -- relative scroll would normally span several frame budgets.
    local immediate = config.reduced_motion
      or self.opts.duration == 0
      or config.duration_multiplier == 0
      or vim.fn.reg_executing() ~= ""
      or settings.excluded(self.session.buf)
    -- A duration policy cannot re-enable explicitly disabled animation.
    local duration = immediate and 0 or timing.duration(self, config)
    if self.frame ~= frame then
      return
    end
    immediate = duration == 0
    if not self.session.started then
      if not self:valid() then
        self:tear_down()
        return
      end
      self:set_up(immediate)
    end
    if self.frame ~= frame then
      return
    end
    if immediate then
      if self:valid() then
        frame(1, true)
      end
      if self.frame == frame then
        self:tear_down()
      end
    else
      self.timer = self.timer or vim.uv.new_timer()
      self:animate(duration, self.opts.easing, frame)
    end
  end)
  if not ok then
    if self.frame == frame then
      self:tear_down()
    end
    error(err)
  end
end

-- Schedule the next one-shot timer after the current frame returns. A queued
-- callback checks the frame identity so a retargeted animation owns its timer.
---@param duration number Milliseconds after applying the duration multiplier.
---@param easing? neoscroll.Easing
---@param frame fun(progress: number): boolean Receives eased progress from 0 to 1. Return true if work remains.
function scroll:animate(duration, easing, frame)
  local start = vim.uv.hrtime()
  local curve = easing or config.easing
  local function advance(t)
    local progress = timing.progress(curve, t)
    if self.frame ~= frame or not self:valid() then
      return false
    end
    return frame(progress)
  end
  local scheduled
  local function render()
    if self.frame ~= frame or not self.session then
      return
    end
    local elapsed = (vim.uv.hrtime() - start) / 1e6
    local t = math.min(1, elapsed / duration)
    -- Linear easing uses t directly. A relative scroll may still have rows
    -- to process at t == 1 if it exhausted its work budget on the last frame.
    local ok, more = pcall(advance, t)
    if self.frame ~= frame or not self.session then
      return
    end
    if not ok or not more then
      self:tear_down()
      if not ok then
        error(more)
      end
      return
    end
    self.session.view = window.call(self.winid, window.rendered_view)
    self.session.height = vim.api.nvim_win_get_height(self.winid)
    self.session.width = vim.api.nvim_win_get_width(self.winid)
    self.session.tick = vim.api.nvim_buf_get_changedtick(self.session.buf)
    -- libuv timers run outside Neovim's main API context. schedule_wrap
    -- brings the next render back to a context where it can move the view.
    local now = vim.uv.hrtime()
    if self.kind == "page" then
      self.session.page_frame = now
    end
    local remaining = duration - (now - start) / 1e6
    local delay = FRAME_MS
    if not self.kind and curve == "linear" and self.distance > 1 then
      -- A two-row scroll has only one frame left. Sleep until the next
      -- row is due instead of waking every 16 ms to do nothing.
      local next_row = self.distance - math.abs(self:lines_to_scroll())
      delay = math.max(delay, math.ceil(duration * next_row / (self.distance - 1) - elapsed))
    end
    self.timer:start(math.max(1, math.min(delay, math.ceil(remaining))), 0, scheduled)
  end
  scheduled = vim.schedule_wrap(render)
  -- Faster-than-frame page repeats must not keep postponing the first
  -- visible step. Carry only the time since the last frame into the new
  -- segment. A reversal or a different key starts its own easing curve.
  local previous = self.session.page_frame
  if previous and self.repeats > 0 then
    local elapsed = (start - previous) / 1e6
    start = math.max(previous, start - FRAME_MS * 1e6)
    local wait = math.min(FRAME_MS, duration) - elapsed
    if wait > 0 then
      self.timer:start(math.ceil(wait), 0, scheduled)
      return
    end
  end
  render()
end

return scroll
