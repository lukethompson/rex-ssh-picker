-- Pick a host from the SSH config and connect to it in a new tab.

local ssh_config = require("rex-ssh-picker.ssh_config")
local tabs = require("rex-ssh-picker.tabs")

local M = {}

local fs = { home = os.getenv("HOME") }

function fs.read(path)
  local file, err = io.open(path, "r")
  if file == nil then return nil, err end
  -- Reading fails for a folder, which opens without an error.
  local text, read_err = file:read("*a")
  file:close()
  return text, read_err
end

-- The shell expands $1 because it is unquoted, but doesn't run what is in it. An
-- empty IFS keeps a path with spaces whole.
local GLOB = [[IFS=; for f in $1; do [ -f "$f" ] && printf '%s\n' "$f"; done; :]]

function fs.glob(pattern)
  local result, err = rex.exec({ "/bin/sh", "-c", GLOB, "sh", pattern })
  if result == nil then error(err, 0) end
  local paths = {}
  for path in result.stdout:gmatch("[^\n]+") do paths[#paths + 1] = path end
  return paths
end

-- Asks for a host. Returns nil when the person closes the picker.
local function pick(path)
  local hosts, err = ssh_config.hosts(path, fs)
  if hosts == nil then error("can't read the SSH config: " .. err, 0) end
  if #hosts == 0 then error("no hosts to list in " .. path, 0) end

  local items = {}
  for i, host in ipairs(hosts) do
    items[i] = {
      id = host.name,
      subtitle = (host.user and host.user .. "@" or "") .. host.hostname,
      icon = "server",
    }
  end
  local name, why, detail = rex.ui.pick({ title = "SSH to", placeholder = "Filter hosts", items = items })
  if name == nil and why ~= "cancelled" then error("no host picked: " .. (detail or why), 0) end
  return name
end

-- Options:
--   key     Shortcut for the picker. None by default.
--   config  SSH config to read, and to pass to ssh. Defaults to ~/.ssh/config.
--
-- Rex calls this on every load, reload and check, so it only registers things.
function M.setup(opts)
  opts = opts or {}
  local config = opts.config and opts.config:gsub("^~/", function() return fs.home .. "/" end)

  rex.action({
    name = "ssh_picker",
    title = "SSH to Host…",
    description = "Pick a host from your SSH config and connect to it in a new tab.",
    keywords = "ssh connect remote server host",
    run = function(ctx)
      -- The config and its host names belong to this machine, but the tab would
      -- open on the machine that owns the session.
      if ctx.server then error("the SSH picker only works in a session on this machine", 0) end
      local host = pick(config or fs.home .. "/.ssh/config")
      if host == nil then return end
      tabs.open(ctx, host, config)
    end,
  })
  if opts.key then rex.bind(opts.key, "ssh_picker") end
end

return M
