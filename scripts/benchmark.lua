-- Run in an isolated editor with the checkout on runtimepath. Wall time
-- includes requested sleeps and yields, and varies with the host scheduler.
local n = require("neoscroll")
local api = vim.api
local iterations = 7
n.setup({ mappings = {} })
vim.o.swapfile = false
api.nvim_buf_set_lines(0, 0, -1, false, vim.fn["repeat"]({ "text" }, 3000))
local main = api.nvim_get_current_win()
vim.cmd("vsplit")
local other = api.nvim_get_current_win()
api.nvim_set_current_win(main)

local function time_motion(win, distance, duration)
  api.nvim_win_call(win, function()
    vim.cmd("normal! 100Gzz")
  end)
  vim.cmd.redraw()
  local start = vim.uv.hrtime()
  n.scroll(distance, { winid = win, duration = duration })
  assert(vim.wait(5000, function()
    return not n.is_scrolling(win)
  end, 1))
  local elapsed = (vim.uv.hrtime() - start) / 1e6
  assert(api.nvim_get_current_win() == main)
  assert(api.nvim_win_get_cursor(win)[1] == 100 + distance)
  return elapsed
end

print("Neovim " .. tostring(vim.version()) .. ", median of " .. iterations .. " runs")
for _, win in ipairs({ main, other }) do
  for _, distance in ipairs({ 10, 100, 1000 }) do
    for _, duration in ipairs({ 0, 100 }) do
      time_motion(win, distance, duration) -- Warm up LuaJIT and caches.
      local times = {}
      for i = 1, iterations do
        times[i] = time_motion(win, distance, duration)
      end
      table.sort(times)
      print(
        ("%-10s %4d rows %3d ms requested %8.2f ms elapsed"):format(
          win == main and "focused" or "background",
          distance,
          duration,
          times[math.ceil(iterations / 2)]
        )
      )
    end
  end
end
