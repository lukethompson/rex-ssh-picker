-- A stand-in for the `rex` global. It records what the plugin asks for and answers
-- from the fields a test sets.

local M = {}

-- Quotes a word for the shell.
function M.quote(arg)
  return "'" .. arg:gsub("'", "'\\''") .. "'"
end

-- Returns a fresh fake. `answer` is what the person picks.
function M.new(answer)
  local fake = { actions = {}, bindings = {}, picks = {}, opened = {}, asked = {}, queued = {}, slept = 0 }
  -- How often the app is asked to show a new tab before it does. Set `refuses` for an
  -- app with Remote Control off.
  fake.misses = 0

  fake.rex = {
    action = function(action) fake.actions[action.name] = action end,
    bind = function(key, name) fake.bindings[key] = name end,
    layout = { block = function(block) return { block = block } end },
    ui = {
      pick = function(options)
        fake.picks[#fake.picks + 1] = options
        if answer == nil then return nil, "cancelled" end
        return answer
      end,
    },
    session = {
      new_window = function(args)
        if fake.open_error then return nil, fake.open_error end
        fake.opened[#fake.opened + 1] = args
        return { window_id = "window:" .. #fake.opened, block_ids = { "block:" .. #fake.opened } }
      end,
    },
    call = function(method, args)
      assert(method == "client.perform", method)
      if fake.refuses then return nil, "refused" end
      fake.asked[#fake.asked + 1] = args
      return { performed_by = args.client_id }
    end,
    block = {
      call = function(_, method, args)
        assert(method == "size", method)
        local drawn = #fake.asked > fake.misses
        return { desired = drawn and { { client_id = "client:1", block_id = args.block_id } } or {} }
      end,
    },
    client = {
      queue = function(name, args) fake.queued[#fake.queued + 1] = { name = name, args = args } end,
    },
    -- Really runs the command, except for pauses.
    exec = function(argv)
      if argv[1] == "sleep" then
        fake.slept = fake.slept + tonumber(argv[2])
        return { stdout = "", stderr = "", code = 0, ok = true }
      end
      local words = {}
      for i, arg in ipairs(argv) do words[i] = M.quote(arg) end
      local pipe = io.popen(table.concat(words, " "))
      local stdout = pipe:read("*a")
      pipe:close()
      return { stdout = stdout, stderr = "", code = 0, ok = true }
    end,
  }
  return fake
end

return M
