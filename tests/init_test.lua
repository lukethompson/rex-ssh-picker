local harness = require("harness")
local fake_rex = require("fake_rex")
local plugin = require("rex-ssh-picker")
local test, eq = harness.test, harness.eq

local CONFIG = "tests/fixtures/config"

-- Loads the plugin into a fake Rex.
local function setup(opts, answer)
  local fake = fake_rex.new(answer)
  _G.rex = fake.rex
  plugin.setup(opts)
  return fake
end

local function run(fake, ctx)
  return pcall(fake.actions.ssh_picker.run, ctx or { session_id = "session:1", client_id = "client:1" }, {})
end

test("setup registers the action and no shortcut", function()
  local fake = setup()
  eq(fake.actions.ssh_picker.name, "ssh_picker")
  eq(fake.bindings, {})
end)

test("setup binds the shortcut it is given", function()
  eq(setup({ key = "ctrl+s" }).bindings, { ["ctrl+s"] = "ssh_picker" })
end)

test("setup doesn't open any file", function()
  local open, opened = io.open, {}
  io.open = function(...)
    opened[#opened + 1] = ...
    return open(...)
  end
  setup({ config = CONFIG })
  io.open = open
  eq(opened, {})
end)

test("the picker lists hosts with their user and address", function()
  local fake = setup({ config = CONFIG })
  eq({ run(fake) }, { true })
  eq(fake.picks[1].items, {
    { id = "web", subtitle = "deploy@192.0.2.10", icon = "server" },
    { id = "db", subtitle = "db.example.com", icon = "server" },
  })
end)

test("closing the picker opens nothing", function()
  local fake = setup({ config = CONFIG })
  eq({ run(fake) }, { true })
  eq(fake.opened, {})
end)

test("a config that can't be read or has no hosts is an error", function()
  local fake = setup({ config = "tests/fixtures/missing" })
  local ok, err = run(fake)
  eq(ok, false)
  eq(err:find("can't read the SSH config", 1, true), 1)
  -- A folder opens, but can't be read.
  eq((run(setup({ config = "tests/fixtures" }))), false)
  eq({ run(setup({ config = "/dev/null" })) }, { false, "no hosts to list in /dev/null" })
end)

test("a picker that can't be shown is an error", function()
  local fake = setup({ config = CONFIG })
  fake.rex.ui.pick = function() return nil, "busy" end
  eq({ run(fake) }, { false, "no host picked: busy" })
end)

test("refuses a session on another machine", function()
  local fake = setup({ config = CONFIG }, "web")
  eq((run(fake, { session_id = "session:1", server = "studio" })), false)
  eq(fake.opened, {})
end)

test("opens a tab named after the host", function()
  local fake = setup({ config = CONFIG }, "web")
  eq({ run(fake) }, { true })
  eq(#fake.opened, 1)
  eq(fake.opened[1].window_label, "web")
end)

local SELECT = { session_id = "session:1", window_id = "window:1" }

test("switches to the new tab, asking again until the app shows it", function()
  for misses = 0, 3 do
    local fake = setup({ config = CONFIG }, "web")
    fake.misses = misses
    eq({ run(fake) }, { true })
    eq(#fake.asked, misses + 1)
    eq(fake.asked[1], { client_id = "client:1", action = "session.select", args = SELECT, timeout_ms = 1000 })
    eq(fake.queued, {})
  end
end)

test("queues the switch when the app refuses to be asked or never answers", function()
  local fake = setup({ config = CONFIG }, "web")
  fake.refuses = true
  eq({ run(fake) }, { true })
  eq(fake.queued, { { name = "session.select", args = SELECT } })
  eq(fake.slept, 0.3)

  fake = setup({ config = CONFIG }, "web")
  fake.misses = 100
  eq({ run(fake) }, { true })
  eq(#fake.asked, 10)
  eq(#fake.queued, 1)
end)

-- Runs the command a tab was opened with, with a stand-in for ssh that prints its
-- arguments one per line and exits with `status`, or with no ssh at all if that is nil.
-- Returns the output and the exit status.
local function run_command(options, status)
  local dir = os.tmpname()
  os.remove(dir)
  os.execute("mkdir " .. dir)
  local path = dir
  if status then
    path = dir .. ":$PATH"
    local file = assert(io.open(dir .. "/ssh", "w"))
    file:write("#!/bin/sh\nprintf '%s\\n' \"$@\"\nexit ", status, "\n")
    file:close()
    os.execute("chmod +x " .. dir .. "/ssh")
  end
  local words = {}
  for i, arg in ipairs(options.command) do words[i] = fake_rex.quote(arg) end
  local pipe = io.popen("PATH=" .. path .. " " .. table.concat(words, " ")
    .. " 2>&1; echo status $?; rm -r " .. dir)
  local output = pipe:read("*a")
  pipe:close()
  return output:match("^(.*)status (%d+)\n$")
end

test("passes the name to ssh as its own argument", function()
  local fake = setup({ config = CONFIG }, "web")
  run(fake)
  eq((run_command(fake.opened[1].layout.block.options, 0)), "-F\n" .. CONFIG .. "\n--\nweb\n")
end)

test("leaves the config to ssh unless one is set", function()
  local fake = setup()
  require("rex-ssh-picker.tabs").open({}, "web", nil)
  eq((run_command(fake.opened[1].layout.block.options, 0)), "--\nweb\n")
end)

test("the tab's command fails only when ssh itself fails", function()
  local fake = setup({ config = CONFIG }, "web")
  run(fake)
  local options = fake.opened[1].layout.block.options
  for status, expected in pairs({ [0] = "0", [1] = "0", [127] = "0", [130] = "0", [255] = "255" }) do
    local _, actual = run_command(options, status)
    eq(actual, expected)
  end
  eq(options.exit, { on_completion = true, quick_exit_threshold_ms = 4294967295 })
end)

test("the tab's command fails when ssh is missing", function()
  local fake = setup({ config = CONFIG }, "web")
  run(fake)
  eq({ run_command(fake.opened[1].layout.block.options, nil) }, { "ssh: command not found\n", "255" })
end)

test("reports a tab that can't be opened", function()
  local fake = setup({ config = CONFIG }, "web")
  fake.open_error = "session not found"
  eq({ run(fake) }, { false, "session not found" })
end)

test("expands globs in Include, including names with spaces", function()
  -- The fixture needs an absolute path, so write it here.
  local pwd = io.popen("pwd"):read("*l")
  local path = os.tmpname()
  local file = assert(io.open(path, "w"))
  file:write('Include "', pwd, '/tests/fixtures/glob dir/*.conf"\n')
  file:close()
  local fake = setup({ config = path })
  local ok, err = run(fake)
  os.remove(path)
  eq({ ok, err }, { true })
  local names = {}
  for i, item in ipairs(fake.picks[1].items) do names[i] = item.id end
  eq(names, { "glob-a", "glob-b" })
end)

test("a glob is never run as a command", function()
  local path, marker = os.tmpname(), os.tmpname()
  os.remove(marker)
  local file = assert(io.open(path, "w"))
  file:write("Include /tmp/*$(touch${IFS}", marker, ")*;touch\\ ", marker, "\n")
  file:write("Host web\n  HostName 192.0.2.1\n")
  file:close()
  eq({ run(setup({ config = path })) }, { true })
  os.remove(path)
  eq(io.open(marker), nil)
end)
