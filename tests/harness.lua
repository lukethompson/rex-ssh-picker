-- A minimal test runner, so the tests need nothing but luajit.

local M = { passed = 0, failed = 0 }

local function show(value)
  if type(value) ~= "table" then
    return type(value) == "string" and string.format("%q", value) or tostring(value)
  end
  local keys, parts = {}, {}
  for key in pairs(value) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for i, key in ipairs(keys) do parts[i] = tostring(key) .. "=" .. show(value[key]) end
  return "{" .. table.concat(parts, ", ") .. "}"
end

function M.test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    M.passed = M.passed + 1
  else
    M.failed = M.failed + 1
    io.stderr:write("FAIL ", name, "\n", err, "\n\n")
  end
end

-- Compares by value, tables included.
function M.eq(actual, expected)
  local a, e = show(actual), show(expected)
  if a ~= e then error("expected " .. e .. "\n     got " .. a, 2) end
end

return M
