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

local TERMINAL = "com.superlogical.terminal"

-- An app asks for a size when it first draws a terminal.
local function is_drawn(block_id, client_id)
  local size = rex.block.call(TERMINAL, "size", { block_id = block_id })
  for _, request in ipairs(size and size.desired or {}) do
    if request.client_id == client_id then return true end
  end
  return false
end

-- The app learns about a new tab a moment after the server makes it. Asked too early,
-- it stays where it is and still reports success, so ask until the tab is on screen.
local function show_new(ctx, window_id, block_id)
  local target = { session_id = ctx.session_id, window_id = window_id }
  for _ = 1, 10 do
    local answer = rex.call("client.perform", {
      client_id = ctx.client_id,
      action = "session.select",
      args = target,
      timeout_ms = 1000,
    })
    -- The app refuses when Remote Control is off in its settings.
    if answer == nil then break end
    rex.exec({ "sleep", "0.05" })
    if is_drawn(block_id, ctx.client_id) then return end
  end
  -- An app always accepts this from its own action, but only once the action is over,
  -- when it is too late to check. Give the app time to learn about the tab.
  rex.exec({ "sleep", "0.3" })
  rex.client.queue("session.select", target)
end

-- `config` is the file to pass to ssh, or nil for ssh's own default.
function M.open(ctx, host, config)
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
      flavor = TERMINAL .. ".shell",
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
  show_new(ctx, window.window_id, window.block_ids[1])
end

return M
