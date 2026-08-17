-- .luacheckrc — luacheck configuration for the Vitals Readout PZ B42 mod.
--
-- Install (Windows):  scoop install luacheck
-- Run:                luacheck 42/media/lua/client/ tests/
--
-- The globals list is not decoration: PZ injects its whole API as bare globals,
-- so without it every engine call is an "undefined variable" and the signal is
-- lost in the noise.  With it, an undefined-variable warning means a real typo
-- or a call to something this build does not have — which is the single most
-- useful thing a linter can tell a PZ modder, given the engine answers a
-- misspelled method with a silent nil rather than an error.
--
-- Every entry below was verified present in the 42.20.2 install before being
-- listed. Nothing is here "just in case".

std             = "lua51"   -- Project Zomboid embeds Lua 5.1
max_line_length = 120

globals = {
    -- Core accessors
    "getPlayer",
    "getSpecificPlayer",
    "getGameTime",
    "getTextManager",
    "getCore",
    "getFileWriter",
    -- The translator: returns the string for a key, or ECHOES THE KEY when no
    -- translation exists (vanilla reads moodle status names through it,
    -- ISHealthPanel.lua:472 -- the same call Data.moodleName makes).
    "getText",

    -- Events and input
    "Events",
    "Keyboard",

    -- Enums.  CharacterStat is B42's unified stat key; BodyPartType names the
    -- body parts the injury block iterates.
    "CharacterStat",
    "BodyPartType",
    "MoodleType",

    -- UI
    "ISCollapsableWindow",
    "ISUIElement",
    "UIFont",

    -- Mod options API (client/PZAPI/ModOptions.lua)
    "PZAPI",

    -- This mod's modules, each defined in its own file and referenced across
    -- files.  PZ loads client Lua alphabetically, so the load order is:
    --   Constants, Data, Format, HUD, Main, Options, Rates
    -- Every cross-module reference is made at call time rather than at load
    -- time, which is what makes that order irrelevant. Keep it that way: a
    -- top-level `local x = VitalsReadout_Rates.something` in Main would read
    -- nil at load and fail much later, somewhere unrelated.
    "VitalsReadout_Constants",
    "VitalsReadout_Data",
    "VitalsReadout_Format",
    "VitalsReadout_HUD",
    "VitalsReadout_Main",
    "VitalsReadout_Options",
    "VitalsReadout_Rates",
}

-- 212 (unused argument) is suppressed: functions here mirror PZ callback and
-- ISUI method signatures they do not read every parameter of, which is a fact
-- about the engine's API rather than a defect. 211 (unused local) is NOT
-- suppressed — an unused local in this codebase is a genuine mistake, usually a
-- load-time snapshot of a constant that the options page mutates at runtime.
ignore = { "212" }

-- The test harness defines its own globals and asserts with them.
files["tests/"] = {
    globals = { "describe", "it", "assertEquals", "assertNear", "assertNil" },
}
