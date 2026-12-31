-- Opens, finds and shows SSH tabs, which close on logout and stay open when ssh fails.
-- They share one session. If the app is showing it when its last tab closes, Rex closes
-- it and returns to the session looked at before. If not, it stays, empty, for the next
-- host to use.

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

-- Starts the label of a tab's block, which marks the tab too. Rex shows the label above
-- the terminal, so the host follows.
local LABEL_PREFIX = "ssh "

local SESSION_LABEL = "SSH"

-- The arguments after RUN_SSH. The -- stops ssh reading the host as an option.
local function arguments(host, config)
  if config then return { MARK, "-F", config, "--", host } end
  return { MARK, "--", host }
end

-- An app asks for a size when it first draws a terminal.
local function is_drawn(tab, client_id)
  local size = rex.block.call(TERMINAL, "size", { session_id = tab.session_id, block_id = tab.block_id })
  for _, request in ipairs(size and size.desired or {}) do
    if request.client_id == client_id then return true end
  end
  return false
end

-- The app learns about a new tab a moment after the server makes it. Asked too early,
-- it stays where it is and still reports success, so ask until the tab is on screen.
local function show_new(ctx, tab)
  local target = { session_id = tab.session_id, window_id = tab.window_id }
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
    if is_drawn(tab, ctx.client_id) then return end
  end
  -- An app always accepts this from its own action, but only once the action is over,
  -- when it is too late to check. Give the app time to learn about the tab.
  rex.exec({ "sleep", "0.3" })
  rex.client.queue("session.select", target)
end

-- Rex reports why a call failed only in words, so ask whether the session is still there.
local function is_open(session_id)
  local all, err = rex.call("session.list")
  if all == nil then error(err, 0) end
  for _, session in ipairs(all.sessions or {}) do
    if session.session_id == session_id then return true end
  end
  return false
end

-- An action can't reach other sessions until it has called session.attach_all.
local function sessions()
  local all, err = rex.call("session.attach_all", { event_scope = "session" })
  if all == nil then error(err, 0) end
  local views = {}
  for _, session in ipairs(all.sessions or {}) do
    local view, view_err = rex.session.view({ session_id = session.session_id })
    -- Skipping an open session could miss a connection and open a second one.
    if view == nil and is_open(session.session_id) then error(view_err, 0) end
    views[#views + 1] = view
  end
  return views
end

local function each_block(view, visit)
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do visit(block, window) end
    end
  end
end

-- Returns the ID of the session to open tabs in, or nil. The person can rename that
-- session, give its label to one of their own, or move a marked tab elsewhere. So neither
-- sign is enough alone: a session with the label must hold a marked tab or be empty, and
-- one without it must hold only marked tabs. The label wins, because the other could be
-- a session whose last tab was moved there.
local function find_session()
  local unlabelled
  for _, view in ipairs(sessions()) do
    local marked, others = false, false
    each_block(view, function(block)
      -- The command line M.find looks for is gone once ssh has failed. The label isn't.
      if (block.label or ""):sub(1, #LABEL_PREFIX) == LABEL_PREFIX then marked = true else others = true end
    end)
    if view.label == SESSION_LABEL then
      if marked or not others then return view.session_id end
    elseif marked and not others then
      unlabelled = unlabelled or view.session_id
    end
  end
  return unlabelled
end

-- Looks in every session for a tab that this plugin opened for `host` and whose ssh is
-- still running. Returns its session, window and block IDs, or nil.
--
-- The proof is the command line of the running program. Unlike a label, it can't be
-- renamed or shared with another tab, it survives a config reload, and it is gone
-- once ssh ends.
function M.find(host, config)
  local tabs, pids = {}, {}
  for _, view in ipairs(sessions()) do
    each_block(view, function(block, window)
      -- Fails for a block that isn't a terminal, or that has just closed.
      local process = block.creator_name == TERMINAL
        and rex.block.call(TERMINAL, "process", { session_id = view.session_id, block_id = block.block_id })
      if process and process.child and not process.last_exit then
        tabs[#tabs + 1] = {
          pid = process.child.pid,
          session_id = view.session_id,
          window_id = window.window_id,
          block_id = block.block_id,
        }
        pids[#pids + 1] = string.format("%d", process.child.pid)
      end
    end)
  end
  if #tabs == 0 then return nil end

  local result, ps_err = rex.exec({ "ps", "-ww", "-o", "pid=,args=", "-p", table.concat(pids, ",") })
  if result == nil then error(ps_err, 0) end
  local ending, matches = " " .. table.concat(arguments(host, config), " "), {}
  for line in result.stdout:gmatch("[^\n]+") do
    if line:sub(-#ending) == ending then matches[tonumber(line:match("%d+"))] = true end
  end
  for _, tab in ipairs(tabs) do
    if matches[tab.pid] then return tab end
  end
end

function M.show(tab)
  local _, err = rex.session.focus_block({ session_id = tab.session_id, block_id = tab.block_id })
  if err ~= nil then error(err, 0) end
  -- The app has known this tab for a while, so there is nothing to wait for.
  rex.client.queue("session.select", { session_id = tab.session_id, window_id = tab.window_id })
end

-- `config` is the file to pass to ssh, or nil for ssh's own default.
function M.open(ctx, host, config)
  -- The shell gets the host as an argument, never as code to read.
  local command = { "/bin/sh", "-c", RUN_SSH }
  for _, argument in ipairs(arguments(host, config)) do command[#command + 1] = argument end

  local layout = rex.layout.block({
    flavor = TERMINAL .. ".shell",
    label = LABEL_PREFIX .. host,
    options = {
      command = command,
      -- Read ~/.zshrc and the like first, so that ssh finds what it would find
      -- when typed at a prompt, such as SSH_AUTH_SOCK or a ProxyCommand program.
      interactive = true,
      exit = { on_completion = true, quick_exit_threshold_ms = ANY_TIME },
    },
  })

  local session_id, window, err = find_session(), nil, nil
  if session_id then
    window, err = rex.session.new_window({ session_id = session_id, window_label = host, layout = layout })
  else
    local session
    session, err = rex.call("session.create", {
      label = SESSION_LABEL,
      initial_windows = { { window_label = host, layout = layout } },
    })
    if session then session_id, window = session.session_id, session.initial_windows[1] end
  end
  if window == nil then error(err, 0) end
  show_new(ctx, { session_id = session_id, window_id = window.window_id, block_id = window.block_ids[1] })
end

return M
