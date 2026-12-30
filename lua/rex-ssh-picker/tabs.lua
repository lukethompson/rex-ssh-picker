-- Opens SSH tabs, which close on logout and stay open when ssh fails.

local M = {}

-- ssh exits with 255 for its own errors, such as a refused or dropped connection,
-- and otherwise with the status of the last remote command. Only 255 is passed on
-- as a failure, so logging out closes the tab whatever ran last. So does Ctrl-C
-- before the connection is up. A missing ssh is looked for first, because the shell's
-- status for it, 127, can also come from the last remote command.
local RUN_SSH = [[command -v ssh >/dev/null || { echo "ssh: command not found" >&2; exit 255; }; ]]
  .. [[trap 'exit 0' INT; ssh "$@"; [ $? -eq 255 ] && exit 255; exit 0]]

-- Rex keeps a terminal open when its program fails within this many milliseconds.
-- The highest value it takes, 49 days, stands for "whenever it fails".
local ANY_TIME = 4294967295

-- `config` is the file to pass to ssh, or nil for ssh's own default. Returns the new
-- window's ID.
function M.open(host, config)
  -- The shell gets the name as an argument, never as code to read. The -- stops ssh
  -- reading it as an option.
  local command = { "/bin/sh", "-c", RUN_SSH, "rex-ssh-picker" }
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
        exit = { on_completion = true, quick_exit_threshold_ms = ANY_TIME },
      },
    }),
  })
  if window == nil then error(err, 0) end
  return window.window_id
end

return M
