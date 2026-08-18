-- tests/run.lua — run with:  lua tests/run.lua   (from the repo root)
--
-- Loads the mod's pure modules straight into this interpreter. No PZ mock is
-- involved: Constants, Rates and Format make no engine call at load or at run,
-- which is the property these tests exist to keep true. If adding a module here
-- ever requires stubbing a game global, that module belongs on the other side
-- of the line and its logic should move into a pure one.

local here = arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]*$") or "tests"
local root = here .. "/.."
local client = root .. "/42/media/lua/client/"

local H = dofile(here .. "/harness.lua")

dofile(client .. "VitalsReadout_Constants.lua")
dofile(client .. "VitalsReadout_Rates.lua")
dofile(client .. "VitalsReadout_Format.lua")

dofile(here .. "/test_rates.lua")(H)
dofile(here .. "/test_format.lua")(H)
dofile(here .. "/test_readme_install.lua")(H, root)

os.exit(H.report() and 0 or 1)
