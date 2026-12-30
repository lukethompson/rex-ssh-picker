-- Reads hosts from an SSH client config. No `rex` calls, so it can be tested alone.
--
-- `ssh -G NAME` would give exact values without connecting, but it can run
-- `Match exec` commands and costs one process per host.

local M = {}

-- Splits a value into words the way OpenSSH does: quotes group, a backslash
-- escapes a quote, a backslash or a space, and a word starting with # is a comment.
local function split(value)
  local words, i = {}, 1
  while true do
    i = value:find("%S", i)
    if i == nil or value:sub(i, i) == "#" then return words end
    local word, quote = {}, nil
    while i <= #value do
      local c, following = value:sub(i, i), value:sub(i + 1, i + 1)
      if c == "\\" and (following:find("[\"'\\]") or (following == " " and quote == nil)) then
        word[#word + 1] = following
        i = i + 1
      elseif c == quote then
        quote = nil
      elseif quote == nil and (c == '"' or c == "'") then
        quote = c
      elseif quote == nil and c:find("%s") then
        break
      else
        word[#word + 1] = c
      end
      i = i + 1
    end
    words[#words + 1] = table.concat(word)
  end
end

-- Turns the words of a Host line into Lua patterns.
local function compile(words)
  local patterns = {}
  for i, word in ipairs(words) do
    local negated = word:sub(1, 1) == "!"
    local text = (negated and word:sub(2) or word):gsub("%W", "%%%0"):gsub("%%%*", ".*"):gsub("%%%?", ".")
    patterns[i] = { negated = negated, text = "^" .. text .. "$" }
  end
  return patterns
end

-- A negated match rules the whole Host line out.
local function covers(patterns, name)
  local found = false
  for _, pattern in ipairs(patterns) do
    if name:find(pattern.text) then
      if pattern.negated then return false end
      found = true
    end
  end
  return found
end

-- The name becomes an argument of ssh, so accept only plain names. A leading -
-- would be read as an option. A name without a letter is a bare IP address.
local function is_listable(name)
  return name:find("^[%w._-]+$") ~= nil and name:find("%a") ~= nil and name:sub(1, 1) ~= "-"
end

-- Collects the Host names and the settings of a config, in order. Each has the
-- patterns it is limited to, or nil when it applies to every host.
local function parse(text)
  local names, settings, patterns = {}, {}, nil
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local key, value = line:match("^%s*(%w+)%s*=?(.*)$")
    key = key and key:lower()
    if key == "host" then
      local words = split(value)
      patterns = compile(words)
      if words[1] and is_listable(words[1]) then
        names[#names + 1] = { name = words[1], patterns = patterns }
      end
    elseif key == "match" then
      -- Other conditions can't be judged here, so they never apply.
      local words = split(value)
      patterns = #words == 1 and words[1]:lower() == "all" and compile({ "*" }) or {}
    elseif key == "hostname" or key == "user" then
      settings[#settings + 1] = { key = key, value = split(value)[1], patterns = patterns }
    end
  end
  return names, settings
end

-- The hosts of the config at `path`, in the order they first appear. Each is a
-- table with `name`, `hostname` and, if set, `user`. Returns nil and an error when
-- the config can't be read.
--
-- `fs.read(path)` returns a file's text, or nil and an error.
function M.hosts(path, fs)
  local text, err = fs.read(path)
  if text == nil then return nil, err end
  local names, settings = parse(text)

  -- SSH uses the first value it finds.
  local function resolve(name, key)
    for _, setting in ipairs(settings) do
      if setting.key == key and (setting.patterns == nil or covers(setting.patterns, name)) then
        return setting.value
      end
    end
  end

  local hosts, seen = {}, {}
  for _, entry in ipairs(names) do
    local name = entry.name
    if not seen[name] and covers(entry.patterns, name) then
      seen[name] = true
      local hostname, user = resolve(name, "hostname"), resolve(name, "user")
      -- An entry without a HostName usually only holds shared settings, and User git is
      -- for Git remotes, not logins.
      if hostname and user ~= "git" then
        hostname = hostname:gsub("%%([%%h])", { ["%"] = "%", h = name })
        hosts[#hosts + 1] = { name = name, hostname = hostname, user = user }
      end
    end
  end
  return hosts
end

return M
