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

-- A scope is what a line is limited to: the patterns of its Host line and, in an
-- included file, the scope of the Include. No scope means every host.
local function applies(scope, name)
  while scope do
    if not covers(scope.patterns, name) then return false end
    scope = scope.parent
  end
  return true
end

-- Real configs use a handful of files. The limit stops files that include each
-- other in many combinations.
local MAX_FILES = 1000

-- As in OpenSSH, a relative Include path starts in ~/.ssh, not in the folder of the
-- file it is written in.
local function included(path, fs)
  if path:sub(1, 2) == "~/" then
    path = fs.home .. path:sub(2)
  elseif path:sub(1, 1) ~= "/" then
    path = fs.home .. "/.ssh/" .. path
  end
  return path:find("[*?%[]") and fs.glob(path) or { path }
end

-- Adds the Host names and the settings of a config to `out`, in order, each with
-- its scope. `open` holds the files being read, to stop an Include loop.
local function parse(text, fs, out, parent, open)
  local scope = parent
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local key, value = line:match("^%s*(%w+)%s*=?(.*)$")
    key = key and key:lower()
    if key == "host" then
      local words = split(value)
      scope = { patterns = compile(words), parent = parent }
      if words[1] and is_listable(words[1]) then
        out.names[#out.names + 1] = { name = words[1], scope = scope }
      end
    elseif key == "match" then
      -- Other conditions can't be judged here, so they never apply.
      local words = split(value)
      local all = #words == 1 and words[1]:lower() == "all"
      scope = { patterns = all and compile({ "*" }) or {}, parent = parent }
    elseif key == "hostname" or key == "user" then
      out.settings[#out.settings + 1] = { key = key, value = split(value)[1], scope = scope }
    elseif key == "include" then
      for _, word in ipairs(split(value)) do
        for _, path in ipairs(included(word, fs)) do
          if not open[path] and out.files < MAX_FILES then
            out.files = out.files + 1
            -- Like ssh, carry on without a file that isn't there.
            local more = fs.read(path)
            if more then
              open[path] = true
              parse(more, fs, out, scope, open)
              open[path] = nil
            end
          end
        end
      end
    end
  end
end

-- The hosts of the config at `path`, in the order they first appear. Each is a
-- table with `name`, `hostname` and, if set, `user`. Returns nil and an error when
-- the config can't be read.
--
-- `fs` is how files are reached: `fs.read(path)` returns a file's text, or nil and
-- an error, `fs.glob(pattern)` returns a list of paths, and `fs.home` is the home
-- directory.
function M.hosts(path, fs)
  local text, err = fs.read(path)
  if text == nil then return nil, err end
  local out = { names = {}, settings = {}, files = 0 }
  parse(text, fs, out, nil, { [path] = true })

  -- SSH uses the first value it finds.
  local function resolve(name, key)
    for _, setting in ipairs(out.settings) do
      if setting.key == key and applies(setting.scope, name) then
        return setting.value
      end
    end
  end

  local hosts, seen = {}, {}
  for _, entry in ipairs(out.names) do
    local name = entry.name
    if not seen[name] and applies(entry.scope, name) then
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
