local harness = require("harness")
local ssh_config = require("rex-ssh-picker.ssh_config")
local test, eq = harness.test, harness.eq

local function parse(text)
  return ssh_config.hosts("config", {
    read = function() return text end,
  })
end

-- Each host as "name user@hostname", to keep the expectations short.
local function list(text)
  local lines = {}
  for i, host in ipairs(assert(parse(text))) do
    lines[i] = host.name .. " " .. (host.user and host.user .. "@" or "") .. host.hostname
  end
  return lines
end

test("lists hosts in order with their address and user", function()
  eq(parse([[
Host web
  HostName 192.0.2.10
  User deploy

Host db
  HostName db.example.com
]]), {
    { name = "web", hostname = "192.0.2.10", user = "deploy" },
    { name = "db", hostname = "db.example.com" },
  })
end)

test("reports a config that can't be read", function()
  local hosts, err = ssh_config.hosts("config", {
    read = function() return nil, "no such file" end,
  })
  eq(hosts, nil)
  eq(err, "no such file")
end)

test("needs a HostName", function()
  eq(list("Host web\n  User deploy\n"), {})
end)

test("skips bare IP addresses", function()
  eq(list("Host 192.0.2.10\n  HostName 192.0.2.10\n"), {})
end)

test("uses the first name of a Host line", function()
  eq(list("Host web web.example.com www\n  HostName 192.0.2.10\n"), { "web 192.0.2.10" })
end)

test("skips wildcard and negated patterns", function()
  eq(list([[
Host *
  HostName 192.0.2.1
Host web-?
  HostName 192.0.2.2
Host !web
  HostName 192.0.2.3
]]), {})
end)

test("skips Match blocks and what they set", function()
  eq(list([[
Match host web
  HostName 192.0.2.1
Match exec "true"
  User nobody
Host web
  HostName 192.0.2.2
]]), { "web 192.0.2.2" })
end)

test("Match all applies to every host", function()
  eq(list("Host web\n  HostName 192.0.2.1\nMatch all\n  User deploy\n"), { "web deploy@192.0.2.1" })
end)

test("skips entries with User git", function()
  eq(list([[
Host forge
  HostName forge.example.com
  User git
Host web
  HostName 192.0.2.1
]]), { "web 192.0.2.1" })
end)

test("reads keywords in any case, with a space or an equals sign", function()
  eq(list([[
host=web
	HOSTNAME = 192.0.2.1
  user=deploy
HOST db
  hostname 192.0.2.2
]]), { "web deploy@192.0.2.1", "db 192.0.2.2" })
end)

test("reads quotes, comments and Windows line endings", function()
  eq(list('# Host old\n#HostName 192.0.2.9\nHost "web" # main\r\n  HostName "192.0.2.1"\r\n  User de\\"ploy\r\n'),
    { 'web de"ploy@192.0.2.1' })
end)

test("lists a host covered by several blocks once, with the first values", function()
  eq(list([[
Host web
  HostName 192.0.2.1
Host web db
  IdentityFile ~/.ssh/example
  User deploy
Host web
  HostName 192.0.2.2
  User other
]]), { "web deploy@192.0.2.1" })
end)

test("takes values from wildcard blocks and from above the first Host", function()
  eq(list([[
User fallback
Host web-1
  HostName 192.0.2.1
]]), { "web-1 fallback@192.0.2.1" })
  eq(list([[
Host web-1
  HostName 192.0.2.1
Host db
  HostName 192.0.2.2
Host web-* !web-2
  User deploy
]]), { "web-1 deploy@192.0.2.1", "db 192.0.2.2" })
end)

test("a negated pattern rules a block out", function()
  eq(list("Host web\n  HostName 192.0.2.1\nHost * !web\n  User deploy\n"), { "web 192.0.2.1" })
end)

test("treats Lua pattern characters in a Host pattern as text", function()
  eq(list("Host web.1\n  HostName 192.0.2.1\nHost web%a1 w.b.1\n  User deploy\n"), { "web.1 192.0.2.1" })
end)

test("expands %h in a HostName", function()
  eq(list("Host web\n  HostName %h.example.com\n"), { "web web.example.com" })
end)

test("rejects hostile names", function()
  for _, name in ipairs({
    "-oProxyCommand=evil", "-web", "web;reboot", "$(reboot)", "`reboot`", "web|cat", "web&", "a/b",
    "user@web", '"web reboot"', "'web'x\\\"", "web\1", "w\195\169b",
  }) do
    eq(list("Host " .. name .. "\n  HostName 192.0.2.1\n"), {})
  end
end)
