-- Opens SSH tabs.

local M = {}

-- `config` is the file to pass to ssh, or nil for ssh's own default. Returns the new
-- window's ID.
function M.open(host, config)
  -- A list, so no shell reads the name. The -- stops ssh reading it as an option.
  local command = { "ssh" }
  if config then
    command[#command + 1] = "-F"
    command[#command + 1] = config
  end
  command[#command + 1] = "--"
  command[#command + 1] = host

  local window, err = rex.session.new_window({
    window_label = host,
    layout = rex.layout.block({
      flavor = "com.superlogical.terminal.shell",
      options = {
        command = command,
        -- Read ~/.zshrc and the like first, so that ssh finds what it would find
        -- when typed at a prompt, such as SSH_AUTH_SOCK or a ProxyCommand program.
        interactive = true,
      },
    }),
  })
  if window == nil then error(err, 0) end
  return window.window_id
end

return M
