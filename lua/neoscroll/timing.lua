-- Pure timing rules shared by the scheduler and setup validation.
local timing = {}
local easing_functions = {
  quadratic = function(t)
    return 1 - (1 - t) ^ 2
  end,
  cubic = function(t)
    return 1 - (1 - t) ^ 3
  end,
  quartic = function(t)
    return 1 - (1 - t) ^ 4
  end,
  quintic = function(t)
    return 1 - (1 - t) ^ 5
  end,
  circular = function(t)
    return math.sqrt(1 - (1 - t) ^ 2)
  end,
  sine = function(t)
    return math.sin(t * math.pi / 2)
  end,
}

function timing.is_easing(value)
  return type(value) == "function" or value == "linear" or easing_functions[value] ~= nil
end

function timing.progress(curve, t)
  -- Always land exactly at the destination even for an imperfect curve.
  if t >= 1 then
    return 1
  end
  if not curve or curve == "linear" then
    return t
  end
  local fn = type(curve) == "function" and curve or easing_functions[curve]
  assert(fn, "Unknown Neoscroll easing: " .. tostring(curve))
  local value = fn(t)
  assert(
    type(value) == "number" and value >= 0 and value <= 1,
    "easing must return a number in [0, 1]"
  )
  return value
end

-- The per-motion callback takes precedence over a global duration policy.
-- The policy sees the requested duration before the global speed multiplier.
function timing.duration(motion, config)
  local request = motion.opts.duration
  local callback = type(request) == "function" and request or config.duration
  local ms = type(request) == "function" and 250 or request or 250
  if callback then
    ms = callback({
      duration = ms,
      distance = motion.distance,
      repeats = motion.repeats,
      winid = motion.winid,
      height = vim.api.nvim_win_get_height(motion.winid),
      kind = motion.command or motion.kind or "scroll",
    })
  end
  assert(
    type(ms) == "number" and ms >= 0 and ms < math.huge,
    "duration must be finite and nonnegative"
  )
  local speed = 1 + math.min(1, motion.repeats * config.repeat_acceleration)
  local duration = ms * config.duration_multiplier / speed
  assert(duration < math.huge, "duration is too large")
  return duration
end

return timing
