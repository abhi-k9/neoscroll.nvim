-- Buffer overrides take precedence even when explicitly false. Keep the
-- historical global command spellings for existing mappings.
local commands = {}
local installed = false

function commands.install()
  if installed then
    return
  end
  local function register(name, scope, value)
    vim.api.nvim_create_user_command("Neoscroll" .. name, function()
      scope.neoscroll_performance_mode = value
    end, { desc = "Neoscroll: " .. name })
  end
  register("EnablePM", vim.b, true)
  register("EnableBufferPM", vim.b, true)
  register("DisablePM", vim.b, false)
  register("DisableBufferPM", vim.b, false)
  register("EnableGlobalPM", vim.g, true)
  register("DisableGlobalPM", vim.g, false)
  register("DisableGlobalePM", vim.g, false)
  register("DisablGlobalePM", vim.g, false)
  installed = true
end

return commands
