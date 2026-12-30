-- A stand-in for the `rex` global. It records what the plugin asks for and answers
-- from the fields a test sets.

local M = {}

-- Quotes a word for the shell.
function M.quote(arg)
  return "'" .. arg:gsub("'", "'\\''") .. "'"
end

-- Returns a fresh fake. `answer` is what the person picks in the first question, and
-- `fake.second` what they pick in the next one.
function M.new(answer)
  local fake = { actions = {}, bindings = {}, picks = {}, opened = {}, asked = {}, queued = {}, slept = 0 }
  -- How often the app is asked to show a new tab before it does. Set `refuses` for an
  -- app with Remote Control off.
  fake.misses = 0
  -- Open terminals, each `{ label, args, exited }`. Their process IDs are 101, 102 and
  -- so on, and their windows and blocks are numbered the same way.
  fake.tabs, fake.focused = {}, {}

  fake.rex = {
    action = function(action) fake.actions[action.name] = action end,
    bind = function(key, name) fake.bindings[key] = name end,
    layout = { block = function(block) return { block = block } end },
    ui = {
      pick = function(options)
        fake.picks[#fake.picks + 1] = options
        local picked = answer
        if #fake.picks > 1 then picked = fake.second end
        if fake.on_pick then fake.on_pick(#fake.picks) end
        if picked == nil then return nil, "cancelled" end
        return picked
      end,
    },
    session = {
      view = function()
        local windows = {}
        for i, tab in ipairs(fake.tabs) do
          local block = { block_id = "block:" .. 100 + i, creator_name = "com.superlogical.terminal" }
          windows[i] = { window_id = "window:" .. 100 + i, label = tab.label, layers = { { blocks = { block } } } }
        end
        return { windows = windows }
      end,
      focus_block = function(args)
        fake.focused[#fake.focused + 1] = args.block_id
        return {}
      end,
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
        if method == "process" then
          local pid = tonumber(args.block_id:match("%d+"))
          return {
            child = { pid = pid, name = "sh" },
            last_exit = fake.tabs[pid - 100].exited and { exit_code = 255 } or nil,
          }
        end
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
      if argv[1] == "ps" then
        local lines = {}
        for pid in argv[#argv]:gmatch("%d+") do
          lines[#lines + 1] = "  " .. pid .. " " .. fake.tabs[tonumber(pid) - 100].args .. "\n"
        end
        return { stdout = table.concat(lines), stderr = "", code = 0, ok = true }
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
