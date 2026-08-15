-- tests/harness.lua
-- A ~60-line test runner, deliberately not a dependency.
--
-- The mod's pure layers (Constants, Rates, Format) make no engine calls at all,
-- not even at load, so they can be dofile'd straight into plain lua5.1 and
-- exercised for real. There is no PZ mock in this directory and there should
-- never need to be one: the moment a test requires stubbing getPlayer(), the
-- logic under test has leaked out of the pure layer and into the engine-facing
-- one, and the fix is to move it back rather than to grow a mock.

local M = {}

local passed, failed = 0, 0
local failures = {}
local currentSuite = "?"

function M.describe(name, fn)
    currentSuite = name
    fn()
end

function M.it(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
    else
        failed = failed + 1
        failures[#failures + 1] = string.format("%s > %s\n    %s",
            currentSuite, name, tostring(err))
    end
end

local function fmt(v)
    if type(v) == "string" then return string.format("%q", v) end
    return tostring(v)
end

function M.assertEquals(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%sexpected %s, got %s",
            msg and (msg .. ": ") or "", fmt(expected), fmt(actual)), 2)
    end
end

function M.assertNear(actual, expected, tol, msg)
    tol = tol or 1e-6
    if type(actual) ~= "number" then
        error(string.format("%sexpected a number near %s, got %s",
            msg and (msg .. ": ") or "", fmt(expected), fmt(actual)), 2)
    end
    if math.abs(actual - expected) > tol then
        error(string.format("%sexpected %s (+/- %s), got %s",
            msg and (msg .. ": ") or "", fmt(expected), fmt(tol), fmt(actual)), 2)
    end
end

function M.assertNil(actual, msg)
    if actual ~= nil then
        error(string.format("%sexpected nil, got %s",
            msg and (msg .. ": ") or "", fmt(actual)), 2)
    end
end

function M.assertTrue(actual, msg)
    if not actual then
        error((msg and (msg .. ": ") or "") .. "expected truthy, got "
            .. fmt(actual), 2)
    end
end

function M.report()
    print(string.format("\n%d passed, %d failed", passed, failed))
    for _, f in ipairs(failures) do
        print("\nFAIL  " .. f)
    end
    return failed == 0
end

return M
