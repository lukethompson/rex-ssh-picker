-- Run from the repository root: luajit tests/run.lua

package.path = "lua/?.lua;lua/?/init.lua;tests/?.lua;" .. package.path

local harness = require("harness")

require("ssh_config_test")
require("init_test")

print(harness.passed .. " passed, " .. harness.failed .. " failed")
os.exit(harness.failed == 0 and 0 or 1)
