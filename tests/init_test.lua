local harness = require("harness")
local fake_rex = require("fake_rex")
local plugin = require("rex-ssh-picker")
local test, eq = harness.test, harness.eq

local CONFIG = "tests/fixtures/config"

-- Loads the plugin into a fake Rex.
local function setup(opts, answer)
  local fake = fake_rex(answer)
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

test("passes the name to ssh as its own argument", function()
  local fake = setup({ config = CONFIG }, "web")
  run(fake)
  eq(fake.opened[1].layout.block.options.command, { "ssh", "-F", CONFIG, "--", "web" })
end)

test("leaves the config to ssh unless one is set", function()
  local tabs = require("rex-ssh-picker.tabs")
  local fake = setup()
  tabs.open("web", nil)
  eq(fake.opened[1].layout.block.options.command, { "ssh", "--", "web" })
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
