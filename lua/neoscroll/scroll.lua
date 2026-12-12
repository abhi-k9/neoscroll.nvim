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
    if
      motion:valid()
      and motion.kind == kind
      and motion.opts.move_cursor == opts.move_cursor
      and motion.opts.cursor_only == opts.cursor_only
    then
      return motion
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
  -- Compare with the last rendered position even while CursorMoved is muted.
  if not session.cursor then
    return true
  end
  local pos = vim.api.nvim_win_get_cursor(self.winid)
  return not session.interrupted
    and pos[1] == session.cursor[1]
    and pos[2] == session.cursor[2]
    and vim.api.nvim_buf_get_changedtick(session.buf) == session.tick
end

-- Both positions are signed row offsets from the start of the session.
function scroll:lines_to_scroll()
  return self.target_line - self.relative_line
end

function scroll:set_up(immediate)
  local session = { buf = vim.api.nvim_win_get_buf(self.winid), info = self.opts.info }
  -- Register this motion before the hook so closing the window from inside
  -- the hook can find the session and tear it down.
  self.session = session
  active[self.winid] = self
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
  active[self.winid] = nil
  if session.listener then
    vim.on_key(nil, session.listener)
  end
  if self.timer then
    self.timer:stop()
    self.timer:close()
  end
  state.release(self.winid, session)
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
end

---Start or retarget a motion. A pre-hook can close the window during setup.
---@param frame fun(progress: number, immediate?: boolean): boolean
function scroll:start(frame)
  local ok, err = pcall(function()
    -- A macro's next command must see the finished motion, even if a long
    -- relative scroll would normally span several frame budgets.
    local immediate = config.reduced_motion
      or self.opts.duration == 0
      or config.duration_multiplier == 0
      or vim.fn.reg_executing() ~= ""
      or settings.excluded(vim.api.nvim_win_get_buf(self.winid))
    -- A duration policy cannot re-enable explicitly disabled animation.
    local duration = immediate and 0 or timing.duration(self, config)
    immediate = duration == 0
    if not self.session then
      self:set_up(immediate)
    end
    if not self.session then
      return
    end
    if immediate then
      if self:valid() then
        frame(1, true)
      end
      self:tear_down()
    else
      self.timer = self.timer or vim.uv.new_timer()
      self:animate(duration, self.opts.easing, frame)
    end
  end)
  if not ok then
    self:tear_down()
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
    self.session.cursor = vim.api.nvim_win_get_cursor(self.winid)
    self.session.tick = vim.api.nvim_buf_get_changedtick(self.session.buf)
    -- libuv timers run outside Neovim's main API context. schedule_wrap
    -- brings the next render back to a context where it can move the view.
    local remaining = duration - (vim.uv.hrtime() - start) / 1e6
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
  self.frame = frame
  render()
end

return scroll
