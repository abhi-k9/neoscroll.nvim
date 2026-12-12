local health = {}

function health.check()
  local report = vim.health
  report.start("Neoscroll")
  if vim.fn.has("nvim-0.12") == 0 then
    report.error("Neovim 0.12.0 or newer is required")
    return
  end
  report.ok("Neovim " .. tostring(vim.version()))
  local config = require("neoscroll.config")
  if not config.configured then
    report.warn("setup() has not run. Direct Lua motions still use the defaults.")
    return
  end
  local ok, err = pcall(config.validate, config.opts)
  if not ok then
    report.error(tostring(err))
    return
  end
  report.ok("Configuration is valid")
  local mappings = require("neoscroll.mappings")
  local conflicts = {}
  for _, key in ipairs(config.opts.mappings) do
    for _, mode in ipairs({ "n", "x" }) do
      if not mappings.owns(key, mode) then
        table.insert(conflicts, (":verbose %smap %s"):format(mode, key))
      end
    end
  end
  if #conflicts > 0 then
    report.warn("Some configured keys are missing or overridden in this buffer", conflicts)
  elseif #config.opts.mappings == 0 then
    report.info("Built-in mappings are disabled")
  else
    report.ok("Configured Normal and Visual mappings are active")
  end
  if config.opts.reduced_motion or config.opts.duration_multiplier == 0 then
    report.info("Animations are disabled globally by timing settings")
  end
  if config.excluded(0) then
    report.info("The current buffer is excluded from animation")
  end
end

return health
