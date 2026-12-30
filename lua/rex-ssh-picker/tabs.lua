-- Opens, finds and shows SSH tabs, which close on logout and stay open when ssh fails.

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

-- The name the shell runs under. It marks the tabs this plugin opened.
local MARK = "rex-ssh-picker"

-- The arguments after RUN_SSH. The -- stops ssh reading the host as an option.
local function arguments(host, config)
  if config then return { MARK, "-F", config, "--", host } end
  return { MARK, "--", host }
end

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

-- Finds a tab of this session that this plugin opened for `host` and whose ssh is
-- still running. Returns its window and block IDs, or nil.
--
-- The proof is the command line of the running program. Unlike a label, it can't be
-- renamed or shared with another tab, it survives a config reload, and it is gone
-- once ssh ends.
function M.find(host, config)
  local view, err = rex.session.view({})
  if view == nil then error(err, 0) end

  local tabs, pids = {}, {}
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        -- Fails for a block that isn't a terminal, or that has just closed.
        local process = block.creator_name == TERMINAL
          and rex.block.call(TERMINAL, "process", { block_id = block.block_id })
        if process and process.child and not process.last_exit then
          tabs[#tabs + 1] = { pid = process.child.pid, window_id = window.window_id, block_id = block.block_id }
          pids[#pids + 1] = string.format("%d", process.child.pid)
        end
      end
    end
  end
  if #tabs == 0 then return nil end

  local result, ps_err = rex.exec({ "ps", "-ww", "-o", "pid=,args=", "-p", table.concat(pids, ",") })
  if result == nil then error(ps_err, 0) end
  local ending, matches = " " .. table.concat(arguments(host, config), " "), {}
  for line in result.stdout:gmatch("[^\n]+") do
    if line:sub(-#ending) == ending then matches[tonumber(line:match("%d+"))] = true end
  end
  for _, tab in ipairs(tabs) do
    if matches[tab.pid] then return tab.window_id, tab.block_id end
  end
end

function M.show(ctx, window_id, block_id)
  local _, err = rex.session.focus_block({ block_id = block_id })
  if err ~= nil then error(err, 0) end
  -- The app has known this tab for a while, so there is nothing to wait for.
  rex.client.queue("session.select", { session_id = ctx.session_id, window_id = window_id })
end

-- `config` is the file to pass to ssh, or nil for ssh's own default.
function M.open(ctx, host, config)
  -- The shell gets the host as an argument, never as code to read.
  local command = { "/bin/sh", "-c", RUN_SSH }
  for _, argument in ipairs(arguments(host, config)) do command[#command + 1] = argument end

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
