-- Editor resources have different scopes. Events belong to a window,
-- the visible cursor belongs to the focused window, and syntax belongs
-- to a buffer which may be shared across several simultaneous animations.
local config = require("neoscroll.config").opts
local window = require("neoscroll.window")
local state = {}
local hidden_cursor = "a:NeoscrollHiddenCursor"
local highlights = {}

local function pause_highlighting(buf)
  if highlights[buf] then
    highlights[buf].users = highlights[buf].users + 1
    return
  end
  local saved = { users = 1, syntax = vim.bo[buf].syntax }
  highlights[buf] = saved
  vim.bo[buf].syntax = "OFF"
  if highlights[buf] ~= saved then
    return
  end
  local highlighter = vim.treesitter.highlighter.active[buf]
  if highlighter then
    saved.language = highlighter.tree:lang()
    vim.treesitter.stop(buf)
  end
end

local function resume_highlighting(buf)
  local saved = highlights[buf]
  saved.users = saved.users - 1
  if saved.users > 0 then
    return
  end
  highlights[buf] = nil
  if not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  if vim.bo[buf].syntax == "OFF" then
    vim.bo[buf].syntax = saved.syntax
  end
  if saved.language and not vim.treesitter.highlighter.active[buf] then
    vim.treesitter.start(buf, saved.language)
  end
end

function state.acquire(winid, session, move_cursor)
  -- OptionSet handlers can cancel the motion synchronously. Record each
  -- change before setting the option and stop acquiring resources on release.
  if
    config.hide_cursor
    and move_cursor
    and winid == vim.api.nvim_get_current_win()
    and vim.o.termguicolors
    and vim.o.guicursor ~= ""
  then
    session.cursor_style = vim.o.guicursor
    vim.o.guicursor = hidden_cursor
    if session.released then
      return
    end
  end

  -- Record only the entries we add. An unrelated plugin can change the
  -- list during a scroll, so overwriting it with a saved copy would lose data.
  local ignored = vim.split(vim.wo[winid].eventignorewin, ",", { trimempty = true })
  local added = {}
  if not vim.tbl_contains(ignored, "all") then
    for _, event in ipairs(config.ignored_events) do
      if not vim.tbl_contains(ignored, event) then
        table.insert(ignored, event)
        added[event] = true
      end
    end
  end
  if next(added) then
    session.events = added
    vim.wo[winid].eventignorewin = table.concat(ignored, ",")
    if session.released then
      return
    end
  end

  local performance_mode = vim.b[session.buf].neoscroll_performance_mode
  if performance_mode == nil then
    performance_mode = vim.g.neoscroll_performance_mode
  end
  if performance_mode and move_cursor then
    session.performance = true
    window.call(winid, function()
      pause_highlighting(session.buf)
    end)
  end
end

-- A split inherits window options before WinLeave is sent. Restore this
-- option separately so WinNewPre never has to invoke a user's post-hook.
function state.release_events(winid, session)
  if session.events and vim.api.nvim_win_is_valid(winid) then
    local ignored = vim.split(vim.wo[winid].eventignorewin, ",", { trimempty = true })
    local keep = vim.tbl_filter(function(event)
      return not session.events[event]
    end, ignored)
    vim.wo[winid].eventignorewin = table.concat(keep, ",")
  end
  session.events = nil
end

function state.release(winid, session)
  session.released = true
  if session.cursor_style and vim.o.guicursor == hidden_cursor then
    vim.o.guicursor = session.cursor_style
  end
  state.release_events(winid, session)
  if session.performance then
    resume_highlighting(session.buf)
  end
end

return state
