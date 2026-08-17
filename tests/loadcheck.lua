-- tests/loadcheck.lua — run with:  lua tests/loadcheck.lua   (from repo root)
--
-- NOT a unit test, and deliberately kept separate from run.lua.
--
-- run.lua exercises the pure layers with no mock at all. This file does the
-- opposite job: it loads ALL SEVEN modules, including the engine-facing ones,
-- against a minimal stub of the game, and then drives one real snapshot through
-- VitalsReadout_Data into VitalsReadout_Format.
--
-- Two failure classes justify the stubs:
--
--  1. A load-time error. PZ loads a mod's client Lua alphabetically, and a file
--     that throws while loading takes every alphabetically-later file with it,
--     silently. A typo in Options (6th of 7) would leave Rates unloaded and the
--     symptom would be "rates never appear", pointing at the wrong file. Only
--     actually loading all seven catches that, and luacheck cannot: it parses,
--     it does not execute, so `UIFont.Small` at file scope is invisible to it.
--
--  2. A wrong accessor name in Data. Data dispatches on def.stat / def.get /
--     def.body, and every one of those calls is inside a pcall — which is
--     correct for robustness and terrible for feedback, because a misspelled
--     getter degrades to "that row is missing" rather than to an error. Driving
--     a real snapshot and asserting the expected ids are PRESENT converts that
--     silent degradation into a failure.

local ok = true
local function check(cond, msg)
    if cond then
        print("  ok   " .. msg)
    else
        ok = false
        print("  FAIL " .. msg)
    end
end

-- ── Minimal engine stub ─────────────────────────────────────────────────────
-- Only what the seven files touch. Anything absent is left absent on purpose:
-- the modules are written to tolerate a missing global, and this is where that
-- claim gets tested.

require = function() end          -- luacheck: ignore 121
UIFont = { Small = "Small" }

-- The HUD is an ISCollapsableWindow now (owner decision 2026-08-15: match the
-- other in-game menus), so the stub is one too. titleBarHeight is the member
-- that matters here: the layout arithmetic subtracts it, and a stub returning
-- nil would make every height silently wrong rather than loudly broken.
ISCollapsableWindow = {}
function ISCollapsableWindow:derive(name)
    local o = {}
    o.__index = o
    o.Type = name
    setmetatable(o, { __index = self })
    return o
end
function ISCollapsableWindow:new(x, y, w, h)
    return { x = x, y = y, width = w, height = h }
end
function ISCollapsableWindow.createChildren() end
function ISCollapsableWindow.render() end
function ISCollapsableWindow.onMouseMove() end
function ISCollapsableWindow.onMouseMoveOutside() end
function ISCollapsableWindow.setResizable() end
function ISCollapsableWindow.titleBarHeight() return 17 end

-- Events / PZAPI / Keyboard are left NIL: this is the "mod loaded before the
-- engine finished bringing its Lua up" case, and every file must survive it.

local function statMember(lo, hi)
    return {
        getId = function() return "stub" end,
        getMinimumValue = function() return lo end,
        getMaximumValue = function() return hi end,
    }
end

CharacterStat = {
    HUNGER = statMember(0, 1), THIRST = statMember(0, 1),
    FATIGUE = statMember(0, 1), ENDURANCE = statMember(0, 1),
    FITNESS = statMember(-1, 1), INTOXICATION = statMember(0, 1),
    ANGER = statMember(0, 1), PAIN = statMember(0, 100),
    PANIC = statMember(0, 100), MORALE = statMember(0, 1),
    STRESS = statMember(0, 1), NICOTINE_WITHDRAWAL = statMember(0, 1),
    BOREDOM = statMember(0, 100), IDLENESS = statMember(0, 1),
    UNHAPPINESS = statMember(0, 100), SANITY = statMember(0, 1),
    DISCOMFORT = statMember(0, 100), WETNESS = statMember(0, 100),
    TEMPERATURE = statMember(-10, 10), SICKNESS = statMember(0, 1),
    ZOMBIE_INFECTION = statMember(0, 100), ZOMBIE_FEVER = statMember(0, 100),
    FOOD_SICKNESS = statMember(0, 100), POISON = statMember(0, 100),
}

local statValues = {
    [CharacterStat.HUNGER] = 0.62, [CharacterStat.THIRST] = 0.28,
    [CharacterStat.FATIGUE] = 0.45, [CharacterStat.ENDURANCE] = 0.88,
    [CharacterStat.PAIN] = 12, [CharacterStat.PANIC] = 0,
    [CharacterStat.WETNESS] = 23, [CharacterStat.TEMPERATURE] = 0.2,
}

local parts = {
    {
        _fields = { getBleedingTime = 42, getBandageLife = 71 },
        getHealth = function() return 78 end,
        getType = function() return "RightForeArm" end,
    },
    {
        _fields = {},
        getHealth = function() return 100 end,
        getType = function() return "Head" end,
    },
}
for _, p in ipairs(parts) do
    for _, f in ipairs({ "getBleedingTime", "getScratchTime", "getCutTime",
        "getDeepWoundTime", "getBiteTime", "getBurnTime", "getFractureTime",
        "getStiffness", "getBandageLife", "getWoundInfectionLevel" }) do
        local v = p._fields[f] or 0
        p[f] = function() return v end
    end
end

BodyPartType = {
    MAX = "MAX",
    ToIndex = function() return #parts end,
    getDisplayName = function(t)
        return t == "RightForeArm" and "Right Forearm" or tostring(t)
    end,
}

-- Moodle levels 0-4; only 1+ are reported. The stub deliberately defines a
-- SUBSET of C.MOODLES' 26 members: the 11 the engine's own Lua references,
-- plus HUNGRY (a member the mod infers from the translation file -- the
-- fixture proves an inference that resolves produces a row) and CANT_SPRINT
-- (active at a level whose translation key does not exist, proving the
-- key-echo guard). Every OTHER inferred member -- NOXIOUS_SMELL, ZOMBIE,
-- DEAD... -- is left ABSENT on purpose: the snapshot below must produce no
-- row and no error for them, which is the pcall guard that makes carrying
-- inferred member names safe at all.
MoodleType = {}                                     -- luacheck: ignore 111
for _, m in ipairs({ "HEAVY_LOAD", "ENDURANCE", "TIRED", "PAIN", "PANIC",
    "STRESS", "UNHAPPY", "DRUNK", "FOOD_EATEN", "HYPOTHERMIA",
    "HYPERTHERMIA", "HUNGRY", "CANT_SPRINT" }) do
    MoodleType[m] = { id = m }
end
local moodleLevels = {
    [MoodleType.HEAVY_LOAD] = 3,
    [MoodleType.PAIN] = 1,
    [MoodleType.TIRED] = 0,
    [MoodleType.HUNGRY] = 1,
    [MoodleType.CANT_SPRINT] = 2,   -- CantSprint has only a _lvl1 key
    [MoodleType.FOOD_EATEN] = 2,    -- the evidence-backed positive moodle
}

local player = {
    getStats = function()
        return { get = function(_, member) return statValues[member] end }
    end,
    -- Carry weight: load off the inventory, capacity off the player. Both are
    -- real accessors (ISHotbar.lua:572, ISInventoryPage.lua:637).
    getInventory = function()
        return { getCapacityWeight = function() return 8.6 end }
    end,
    getMaxWeight = function() return 15 end,
    getMoodles = function()
        return {
            getMoodleLevel = function(_, t) return moodleLevels[t] or 0 end,
        }
    end,
    getNutrition = function()
        return {
            getCalories = function() return 1842 end,
            getCarbohydrates = function() return 220 end,
            getLipids = function() return 95 end,
            getProteins = function() return 140 end,
            getWeight = function() return 82.4 end,
        }
    end,
    getBodyDamage = function()
        return {
            getOverallBodyHealth = function() return 94.2 end,
            getBodyParts = function()
                return { get = function(_, i) return parts[i + 1] end }
            end,
            -- The common cold pair (PlayerClimateDebug.lua:133-134 register
            -- both on the BodyDamage object).
            getColdStrength = function() return 12 end,
            getCatchACold = function() return 0.42 end,
            -- The thermoregulator hangs off BodyDamage
            -- (PlayerClimateDebug.lua:84); the three getters are the ones the
            -- environment group reads.
            getThermoregulator = function()
                return {
                    getCoreCelcius = function() return 36.9 end,
                    getTemperatureAir = function() return 8.5 end,
                    getTemperatureAirAndWind = function() return 6.2 end,
                }
            end,
        }
    end,
    -- A getter on the player itself (pget dispatch): vanilla's health panel
    -- prints this as "Antibiotic level" (ISHealthPanel.lua:480).
    getReduceInfectionPower = function() return 3.5 end,
}

getPlayer = function() return player end            -- luacheck: ignore 111
getSpecificPlayer = function() return player end    -- luacheck: ignore 111
getGameTime = function()                            -- luacheck: ignore 111
    return { getWorldAgeHours = function() return 8760.5 end }
end
getTextManager = function()                         -- luacheck: ignore 111
    return { getFontHeight = function() return 14 end }
end

-- ── Load every module, in the order PZ would ────────────────────────────────

local here = arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]*$") or "tests"
local client = here .. "/../42/media/lua/client/"

local MODULES = {
    "VitalsReadout_Constants", "VitalsReadout_Data", "VitalsReadout_Format",
    "VitalsReadout_HUD", "VitalsReadout_Main", "VitalsReadout_Options",
    "VitalsReadout_Rates",
}

print("Loading modules (alphabetical, as PZ does):")
for _, name in ipairs(MODULES) do
    local loaded, err = pcall(dofile, client .. name .. ".lua")
    check(loaded, name .. (loaded and "" or "  -> " .. tostring(err)))
end
for _, name in ipairs(MODULES) do
    check(_G[name] ~= nil, name .. " defined its global")
end

-- ── Every declared CharacterStat is REAL, checked against the engine ────────
-- The circularity trap this avoids: the stub above DEFINES CharacterStat, so
-- asserting a def "resolves" against it proves only that the stub is
-- self-consistent. A misspelled member would resolve here and return nil in the
-- game, where Data.readValue's pcall would swallow it and the row would simply
-- never appear -- silent, and invisible to every other check in this file.
--
-- So the authority is the ENGINE's own file: vanilla's debug panel
-- (client/DebugUIs/DebugMenu/General/ISStatsAndBody.lua) touches every stat the
-- build exposes, which is why Constants cites it as the source of the 24 names.
-- Comparing against that catches a typo today and a stat RENAMED by a future
-- build tomorrow -- exactly the B42 breakage class that deleted the whole
-- getHunger()/getThirst() family this mod was written after.

print("\nDeclared stats vs the engine:")
local PZ_LUA = os.getenv("VITALS_PZ_LUA")
    or "D:/SteamLibrary/steamapps/common/ProjectZomboid/media/lua"
local statsPanel = PZ_LUA
    .. "/client/DebugUIs/DebugMenu/General/ISStatsAndBody.lua"

do
    local src
    do
        local fh = io.open(statsPanel, "r")
        if fh then src = fh:read("*a"); fh:close() end
    end
    -- Deliberately a hard failure, not a skip. This suite runs on the machine
    -- that owns the install; "the authority was unreadable so we passed" is the
    -- fail-silent shape this file exists against. Set VITALS_PZ_LUA if the
    -- install moves. (Consequence for anyone cloning the public repo without a
    -- PZ install: this check fails hard rather than skipping. Deliberate.)
    check(src ~= nil, "engine debug panel readable at " .. statsPanel)

    if src then
        local engine = {}
        local n = 0
        for name in src:gmatch("CharacterStat%.([A-Z_]+)") do
            if not engine[name] then engine[name] = true; n = n + 1 end
        end
        -- A guard on the guard: if the file's shape changed and nothing matched,
        -- every membership test below would fail loudly rather than pass
        -- vacuously -- but say so directly, because "0 names found" and "24
        -- names found, all matching" must never look alike.
        check(n > 0, "extracted " .. n .. " CharacterStat names from the engine file")

        local missing = {}
        local declared = 0
        for _, g in ipairs(VitalsReadout_Constants.GROUPS) do
            for _, def in ipairs(g.stats) do
                if def.stat then
                    declared = declared + 1
                    if not engine[def.stat] then
                        missing[#missing + 1] = def.id .. " -> " .. def.stat
                    end
                end
            end
        end
        check(#missing == 0, #missing == 0
            and ("all " .. declared .. " declared stats exist in the engine")
            or ("stat names the engine does NOT have: "
                .. table.concat(missing, ", ")))
    end
end

-- ── Declared moodles vs the engine's own translation file ───────────────────
-- C.MOODLES claims to be "the full set the game names", and that claim decays
-- silently: a moodle the game adds next build would simply never render, and a
-- key it renames would turn one row's status names off with no error anywhere.
-- So both directions are held equal against the SAME file the game's UI reads
-- (getText("Moodles_Pain_lvl"..level), ISHealthPanel.lua:472). The engine set
-- is derived fresh from the file each run -- no count is hard-coded here, so
-- the check needs no editing when the game's set changes; it just fails until
-- C.MOODLES agrees again.

print("\nDeclared moodles vs the engine's translation file:")
local moodleTranslations = {}
do
    local jsonPath = PZ_LUA .. "/shared/Translate/EN/Moodles.json"
    local src
    do
        local fh = io.open(jsonPath, "r")
        if fh then src = fh:read("*a"); fh:close() end
    end
    -- Hard failure, same doctrine as the stats panel above: "the authority was
    -- unreadable so we passed" is the fail-silent shape this file exists
    -- against.
    check(src ~= nil, "engine moodle translations readable at " .. jsonPath)

    if src then
        -- Every per-level display name, kept for the getText stub below so
        -- the snapshot's status names are pinned against the ENGINE's file
        -- rather than against values this fixture invented.
        for k, v in src:gmatch('"(Moodles_[A-Za-z]+_lvl[1-4])"%s*:%s*"([^"]*)"') do
            moodleTranslations[k] = v
        end
        -- The distinct moodle names. [A-Za-z]+ cannot cross an underscore, so
        -- the _desc_ keys can never match this pattern.
        local engine = {}
        local n = 0
        for name in src:gmatch('"Moodles_([A-Za-z]+)_lvl[1-4]"') do
            if not engine[name] then engine[name] = true; n = n + 1 end
        end
        check(n > 0, "extracted " .. n .. " moodle names from the engine file"
            .. " -- 0 and 'all matching' must never look alike")

        local declared = {}
        for _, m in ipairs(VitalsReadout_Constants.MOODLES) do
            declared[m.key] = true
        end
        -- Direction 1: every declared key exists in the file. Catches a typo
        -- in C.MOODLES and a moodle RENAMED by a future build.
        local phantom = {}
        for _, m in ipairs(VitalsReadout_Constants.MOODLES) do
            if not engine[m.key] then phantom[#phantom + 1] = m.key end
        end
        check(#phantom == 0, #phantom == 0
            and "every declared moodle key exists in the engine file"
            or ("declared keys the engine does NOT name: "
                .. table.concat(phantom, ", ")))
        -- Direction 2: every name in the file is declared. Catches the game
        -- ADDING a moodle, which would otherwise silently shrink "the full
        -- set the game names" into last build's set.
        local absent = {}
        for name in pairs(engine) do
            if not declared[name] then absent[#absent + 1] = name end
        end
        table.sort(absent)
        check(#absent == 0, #absent == 0
            and "every engine moodle name is declared in C.MOODLES"
            or ("engine names C.MOODLES does NOT declare: "
                .. table.concat(absent, ", ")))
    end
end

-- The translator, stubbed the way the engine behaves: the translation for a
-- known key, THE KEY ITSELF for an unknown one (that echo is what
-- Data.moodleName must recognise as "no name"). Backed by the real file parsed
-- above, so the names asserted on the snapshot below are the engine's own.
getText = function(key)                             -- luacheck: ignore 111
    return moodleTranslations[key] or key
end

-- Give every declared stat a value, so the snapshot below exercises ALL of
-- them rather than the eight the fixture happened to name. `mind` and
-- `environment` are OFF by default, so their 14 rows have never been drawn in a
-- running game and never reached this file either -- including TEMPERATURE and
-- FITNESS, the only two `fmt = "num"` CharacterStat defs, whose formatting path
-- the rendered set never touches.
for _, g in ipairs(VitalsReadout_Constants.GROUPS) do
    for _, def in ipairs(g.stats) do
        if def.stat then
            local m = CharacterStat[def.stat]
            if m and statValues[m] == nil then
                local lo, hi = m.getMinimumValue(), m.getMaximumValue()
                statValues[m] = lo + (hi - lo) * 0.4
            end
        end
    end
end

-- ── Drive a real snapshot through the real Data code ────────────────────────

print("\nSnapshot through VitalsReadout_Data:")
local snap = VitalsReadout_Data.snapshot(player)

check(type(snap) == "table", "snapshot is a table")
check(snap.hours == 8760.5, "captured the world-age clock")

-- Every def whose source the stub provides must appear. A misspelled getter in
-- Data.readValue would drop the id silently; this is what makes it loud.
for _, id in ipairs({ "hunger", "thirst", "fatigue", "endurance", "pain",
    "wetness", "temp", "calories", "carbs", "lipids", "proteins", "weight",
    "health", "cold", "coldcatch", "antibiotic", "coretemp", "airtemp",
    "feelslike" }) do
    check(snap.values[id] ~= nil, "read '" .. id .. "'")
end

check(snap.values.calories == 1842, "nutrition getter dispatch")
check(snap.values.health == 94.2, "body-damage getter dispatch")
check(snap.values.coretemp == 36.9, "thermoregulator (thermo) getter dispatch")
check(snap.values.antibiotic == 3.5, "player-direct (pget) getter dispatch")
check(snap.ranges.cold and snap.ranges.cold[2] == 100,
    "cold range came from the def literal")
check(snap.ranges.coretemp == nil,
    "a rangeless def stores NO range -- a fake 0..1 would draw a fake bar")
check(snap.ranges.hunger and snap.ranges.hunger[2] == 1,
    "hunger range came from the enum")
check(snap.ranges.pain and snap.ranges.pain[2] == 100,
    "pain range came from the enum, not assumed 0..1")
check(snap.ranges.calories and snap.ranges.calories[1] == -2200,
    "nutrition range came from the def literal")

check(#snap.injuries == 1, "only the wounded part is reported")

-- Carry weight, and the dynamic ceiling that makes it different from every
-- other def: the range's max comes off the PLAYER, not from a literal.
check(snap.values.carry == 8.6, "carry load read from the inventory")
check(snap.ranges.carry and snap.ranges.carry[2] == 15,
    "carry capacity resolved from player:getMaxWeight(), not a literal")

-- Moodles: only levels 1+ are reported, so the level-0 entry must be absent.
check(#snap.moodles == 5,
    "only ACTIVE moodles reported (got " .. #snap.moodles .. " of 6 set)")
do
    local seen, names = {}, {}
    for _, m in ipairs(snap.moodles) do
        seen[m.label] = m.level
        names[m.label] = m.name
    end
    check(seen["Heavy load"] == 3, "Heavy load reported at its exact level")
    check(seen["Pain"] == 1, "Pain reported at its exact level")
    check(seen["Tired"] == nil, "a level-0 moodle is not reported at all")

    -- An INFERRED member (HUNGRY is not referenced anywhere in the engine's
    -- Lua) resolves and produces a row like any verified one.
    check(seen["Hungry"] == 1, "an inferred member that resolves produces a row")
    -- ...and every inferred member the stub does NOT define yields no row and
    -- no error. NOXIOUS_SMELL stands in for all 13 absent ones; reaching this
    -- line at all proves none of them threw.
    check(seen["Noxious smell"] == nil,
        "a member this build lacks yields NO row, silently")

    -- The per-level status name came through Data from the ENGINE's own file
    -- (the getText stub serves the parsed Moodles.json, so this pins the key
    -- construction and the echo guard, not fixture-invented prose).
    local wantHungry = moodleTranslations["Moodles_Hungry_lvl1"]
    check(wantHungry ~= nil,
        "the engine file names Hungry lvl1 (" .. tostring(wantHungry) .. ")")
    check(names["Hungry"] ~= nil and names["Hungry"] == wantHungry,
        "Hungry's status name is the engine's own ("
        .. tostring(names["Hungry"]) .. ")")

    -- CANT_SPRINT is active at level 2, a level whose key does not exist
    -- (CantSprint has only _lvl1), so getText echoes the key back -- which
    -- must read as NO name, never reach the player as "Moodles_...".
    check(seen["Can't sprint"] == 2,
        "Can't sprint reported at its exact level")
    check(names["Can't sprint"] == nil,
        "a key echo from getText reads as NO name, not as a raw key")

    -- The good flag travels with the snapshot in BOTH directions: set on the
    -- one evidence-backed positive moodle, absent on every other. Format
    -- colours on this flag, so a flag that failed to travel would repaint
    -- Well Fed red again with every test still green -- exactly the bug this
    -- expansion fixed.
    check(seen["Food eaten"] == 2, "Food eaten reported at its exact level")
    local wantFed = moodleTranslations["Moodles_FoodEaten_lvl2"]
    check(wantFed ~= nil and names["Food eaten"] == wantFed,
        "Food eaten's status name is the engine's own ("
        .. tostring(names["Food eaten"]) .. ")")
    for _, m in ipairs(snap.moodles) do
        if m.label == "Food eaten" then
            check(m.good == true, "Food eaten carries its good flag")
        else
            check(m.good == nil, m.label .. " carries no good flag")
        end
    end
end
check(snap.injuries[1] and snap.injuries[1].name == "Right Forearm",
    "wounded part resolved its display name")

-- Every declared def now has a value, so a missing id means Data.readValue's
-- dispatch dropped it -- which its pcall would otherwise hide as a row that
-- silently never appears.
do
    local missing = {}
    local total = 0
    for _, g in ipairs(VitalsReadout_Constants.GROUPS) do
        for _, def in ipairs(g.stats) do
            total = total + 1
            if snap.values[def.id] == nil then
                missing[#missing + 1] = g.id .. "/" .. def.id
            end
        end
    end
    check(#missing == 0, #missing == 0
        and ("all " .. total .. " declared defs produced a value")
        or ("defs that produced NO value: " .. table.concat(missing, ", ")))
end

-- ── Every declared def formats to something a player could read ─────────────
-- The 14 rows in `mind` and `environment` are off by default and have never
-- been drawn in a running game. TEMPERATURE and FITNESS matter most here: they
-- are the only two `fmt = "num"` CharacterStat defs, so the rendered set never
-- exercises that formatting branch at all.

print("\nEvery declared row formats:")
do
    local rows = VitalsReadout_Format.buildModel(snap, {
        groups = {},          -- every group visible: nothing is `false`
        hideZeros = false,
        rateFn = function() return nil end,
    })
    local byLabel = {}
    for _, r in ipairs(rows) do
        if r.kind == "row" then byLabel[r.label] = r end
    end

    local bad = {}
    local checked = 0
    for _, g in ipairs(VitalsReadout_Constants.GROUPS) do
        for _, def in ipairs(g.stats) do
            checked = checked + 1
            local row = byLabel[def.label]
            if not row then
                bad[#bad + 1] = def.id .. " (no row)"
            elseif row.value == "--" or row.value == "" then
                bad[#bad + 1] = def.id .. " (value '" .. tostring(row.value) .. "')"
            end
        end
    end
    check(#bad == 0, #bad == 0
        and ("all " .. checked .. " rows formatted a readable value")
        or ("rows that failed to format: " .. table.concat(bad, ", ")))

    -- The two num-formatted CharacterStat defs, named explicitly because they
    -- are the branch the default panel never reaches.
    local temp = byLabel["Temperature"]
    local fit  = byLabel["Fitness"]
    check(temp and temp.value:match("^%-?%d+%.%d%d$") ~= nil,
        "Temperature formats as a 2dp number (" .. tostring(temp and temp.value) .. ")")
    check(fit and fit.value:match("^%-?%d+%.%d%d$") ~= nil,
        "Fitness formats as a 2dp number, negative range included ("
        .. tostring(fit and fit.value) .. ")")

    -- The rangeless rows: the number and unit survive with no range behind
    -- them, rather than degrading to "--" or a fake percentage.
    local core = byLabel["Core temp"]
    check(core and core.value == "36.9 C",
        "Core temp formats with its unit ("
        .. tostring(core and core.value) .. ")")
    local feels = byLabel["Feels like"]
    check(feels and feels.value == "6.2 C",
        "Feels like formats with its unit ("
        .. tostring(feels and feels.value) .. ")")
end

-- ── And through Format, end to end ──────────────────────────────────────────

print("\nModel through VitalsReadout_Format:")
VitalsReadout_Rates.pushSnapshot(snap)
local rows = VitalsReadout_Format.buildModel(snap, {
    groups = VitalsReadout_Constants.GROUP_VISIBLE,
    hideZeros = true,
})
check(#rows > 0, "built " .. #rows .. " rows")

local sawNeeds, sawInjury = false, false
for _, r in ipairs(rows) do
    if r.kind == "header" and r.label == "Needs" then sawNeeds = true end
    if r.kind == "row" and r.label == "Right Forearm" then sawInjury = true end
end
check(sawNeeds, "Needs section rendered")
check(sawInjury, "injury row rendered")

-- The moodle rows, end to end: the game's status name reaches the rendered
-- label, and the good flag reaches the colour. Both cross the Data -> Format
-- seam, which no unit test crosses.
do
    local byLabel = {}
    for _, r in ipairs(rows) do
        if r.kind == "row" then byLabel[r.label] = r end
    end
    local hungry = "Hungry - " .. tostring(moodleTranslations["Moodles_Hungry_lvl1"])
    check(byLabel[hungry] ~= nil,
        "moodle row renders label plus the engine's status name ("
        .. hungry .. ")")
    local fed = "Food eaten - "
        .. tostring(moodleTranslations["Moodles_FoodEaten_lvl2"])
    local fedRow = byLabel[fed]
    check(fedRow ~= nil, "Food eaten row rendered (" .. fed .. ")")
    if fedRow then
        local G = VitalsReadout_Constants.COLOR_GOOD
        check(math.abs(fedRow.r - G.r) < 1e-6
            and math.abs(fedRow.g - G.g) < 1e-6,
            "Food eaten renders GOOD at level 2, not half-bad")
    end
    check(byLabel["Can't sprint"] ~= nil,
        "a moodle with no status name renders its plain label")
end

-- ── Column geometry never overflows the panel ───────────────────────────────
-- The bar lives between the label and the value column, so its width is a
-- residual: enabling the ETA column has to shrink the bar, not push the last
-- column past the panel edge. That was exactly the failure of the previous
-- fixed-offset layout, and it is invisible in a screenshot until a row is long
-- enough to run off.

print("\nColumn geometry:")
local CO = VitalsReadout_Constants
local function geom(w, rates, eta)
    return VitalsReadout_HUD.columns(w, rates, eta)
end

do
    local c = geom(360, true, false)
    check(c.barX == CO.PAD + CO.LABEL_W, "bar starts after the label column")
    check(c.barW >= CO.BAR_MIN_W, "default layout has a usable bar (" .. c.barW .. "px)")
    check(c.valueRight <= 360 - CO.PAD, "value column inside the panel")
    check(c.rateRight <= 360 - CO.PAD, "rate column inside the panel")

    local withEta = geom(360, true, true)
    check(withEta.barW < c.barW,
        "enabling the ETA narrows the bar (" .. c.barW .. " -> " .. withEta.barW .. ")")
    check(withEta.etaLeft + CO.ETA_W <= 360 - CO.PAD + 4,
        "ETA column still inside the panel")

    -- Narrowest the width slider allows, everything switched on.
    local tight = geom(240, true, true)
    check(tight.barW >= 0, "narrow panel never yields a negative bar width")
    check(tight.barW < CO.BAR_MIN_W,
        "narrow panel drops the bar rather than smearing it over the labels")
    check(tight.valueRight <= 240 - CO.PAD, "value column inside a narrow panel")

    -- Widest the slider allows: the bar should absorb the extra room.
    local wide = geom(640, true, true)
    check(wide.barW > withEta.barW, "extra panel width goes to the bar")
end

-- ── Clamp policy, including the panel that does not fit ─────────────────────
-- The panel's height is a function of how many rows there are, and the row
-- count is not bounded: every wounded body part contributes two rows. Both
-- in-game observations so far had exactly ONE wounded part, so the interesting
-- case -- a panel taller than the screen -- has never actually happened, and
-- the policy for it lived only in a comment.
--
-- That case is reachable, not hypothetical: heightFor asserts below that a
-- fully-populated panel exceeds a 1080-high screen.
--
-- The policy being pinned: clamp the bottom/right edges first, then the
-- top-left corner LAST. On an over-tall panel the first rule alone would push
-- y negative to bring the bottom on screen, scrolling the title and the first
-- section off the top. Losing the tail is better than losing the header, so
-- the corner clamp wins.

print("\nClamp policy:")
getCore = function()                                -- luacheck: ignore 111
    return {
        getScreenWidth  = function() return 1920 end,
        getScreenHeight = function() return 1080 end,
    }
end

local function clamped(x, y, w, h)
    local p = {
        _x = x, _y = y, _w = w, _h = h,
        getX      = function(s) return s._x end,
        getY      = function(s) return s._y end,
        getWidth  = function(s) return s._w end,
        getHeight = function(s) return s._h end,
        setX      = function(s, v) s._x = v end,
        setY      = function(s, v) s._y = v end,
    }
    p.clampToScreen = VitalsReadout_HUD.clampToScreen
    p:clampToScreen()
    return p._x, p._y
end

do
    local x, y = clamped(100, 100, 360, 400)
    check(x == 100 and y == 100, "a panel already on screen is left alone")

    x, y = clamped(1800, 100, 360, 400)
    check(x == 1920 - 360 and y == 100, "off the right edge is pulled left")

    x, y = clamped(100, 900, 360, 400)
    check(x == 100 and y == 1080 - 400, "off the bottom edge is pulled up")

    x, y = clamped(-50, -70, 360, 400)
    check(x == 0 and y == 0, "negative origin is pulled to the corner")

    -- The case two in-game screenshots could never have produced.
    x, y = clamped(100, 500, 360, 1400)
    check(y == 0, "a panel TALLER than the screen pins its top at 0, keeping "
        .. "the title, rather than scrolling the header off to show the tail")
    check(x == 100, "an over-tall panel's x is untouched")

    x, y = clamped(100, 100, 2200, 400)
    check(x == 0, "a panel WIDER than the screen pins its left at 0")
    check(y == 100, "an over-wide panel's y is untouched")

    -- Reachability: the over-tall case is real arithmetic, not a hypothesis.
    -- 17 body parts x 2 rows + 5 sections + headers is inside normal use.
    --
    -- The title bar height is passed EXPLICITLY rather than defaulted away:
    -- the shipped panel is an ISCollapsableWindow and always has one, so
    -- asserting the titleBarH=0 case would be pinning a configuration that does
    -- not exist. 17 is what the stub reports, matching the widget's own
    -- max(16, titleFontHgt + 1).
    local TITLE_H = 17
    local tall = VitalsReadout_HUD.heightFor(71, 16, TITLE_H)
    check(tall > 1080,
        "a fully populated panel (" .. tall .. "px) does exceed a 1080 screen")

    -- ...which is why the row budget exists. The property being pinned is that
    -- the budget GUARANTEES fit: a panel sized to maxRowsForScreen is never
    -- taller than the screen, so clampToScreen can always place it and the
    -- over-tall branch above stays a defence rather than a normal path.
    local budget = VitalsReadout_HUD.maxRowsForScreen(16, TITLE_H)
    check(type(budget) == "number" and budget > 0,
        "maxRowsForScreen returns a usable budget (" .. tostring(budget) .. " rows)")
    if type(budget) == "number" then
        local fitted = VitalsReadout_HUD.heightFor(budget, 16, TITLE_H)
        check(fitted <= 1080,
            "a budgeted panel (" .. fitted .. "px) fits the 1080 screen")
        check(VitalsReadout_HUD.heightFor(budget + 1, 16, TITLE_H) > 1080,
            "the budget is TIGHT -- one more row would not fit, so it is not "
            .. "quietly wasting half the screen")
        check(budget < 71,
            "the 71-row worst case is genuinely truncated (" .. budget
            .. " of 71 shown, the rest reported as a count)")
        -- The budget and the height must agree about the title bar. If one
        -- accounted for it and the other did not, the panel would be a title
        -- bar taller than the screen it was sized to fit -- and every
        -- assertion above would still pass.
        check(VitalsReadout_HUD.heightFor(budget, 16, TITLE_H)
              - VitalsReadout_HUD.heightFor(budget, 16, 0) == TITLE_H,
            "the title bar is accounted for in the height, not absorbed")
    end
end

-- ── Version identity: four numbers that must never disagree ─────────────────
-- The panel title renders C.VERSION, and answering "which build is actually
-- loaded" is the entire reason that title carries a version at all. If
-- C.VERSION drifts from mod.info's modversion, the HUD confidently reports a
-- version that is not running -- worse than printing nothing, because it looks
-- like an answer. This is the one lie the mod can tell that no amount of
-- looking at the screen would catch: the number is right there and wrong.
--
-- There are TWO mod.info files (root for B41-style discovery, 42/ for the
-- Build 42 payload) and they are copies, so they drift the moment one is
-- edited alone. pzversion is checked for the same reason and is likewise a
-- claim about reality -- it already went stale once, sitting at 42.19.0 on a
-- 42.20.2 install until the owner's screenshot showed the real build.
--
-- A source scan rather than a value check: C.VERSION is reachable from the
-- loaded module, but modversion lives in a plain text file no Lua reads.

print("\nVersion identity:")
local function read_file(p)
    local fh = io.open(p, "r")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

do
    local root = here .. "/.."
    local constants = read_file(client .. "VitalsReadout_Constants.lua")
    local infoRoot  = read_file(root .. "/mod.info")
    local info42    = read_file(root .. "/42/mod.info")

    check(constants and infoRoot and info42, "all three version files readable")

    if constants and infoRoot and info42 then
        local vLua  = constants:match('C%.VERSION%s*=%s*"([^"]+)"')
        local vRoot = infoRoot:match('modversion=([^\r\n]+)')
        local v42   = info42:match('modversion=([^\r\n]+)')
        local pRoot = infoRoot:match('pzversion=([^\r\n]+)')
        local p42   = info42:match('pzversion=([^\r\n]+)')

        -- Each pattern must MATCH before the comparison means anything: two
        -- nils compare equal, so an unparseable file would otherwise read as
        -- agreement. That is the fail-silent shape this whole file exists
        -- against.
        check(vLua ~= nil,  "C.VERSION parsed from Constants (" .. tostring(vLua) .. ")")
        check(vRoot ~= nil, "modversion parsed from mod.info")
        check(v42 ~= nil,   "modversion parsed from 42/mod.info")
        check(pRoot ~= nil and p42 ~= nil, "pzversion parsed from both mod.info files")

        check(vLua == vRoot, "C.VERSION matches root mod.info modversion ("
            .. tostring(vLua) .. " vs " .. tostring(vRoot) .. ")")
        check(vRoot == v42, "the two mod.info modversions agree ("
            .. tostring(vRoot) .. " vs " .. tostring(v42) .. ")")
        check(pRoot == p42, "the two mod.info pzversions agree ("
            .. tostring(pRoot) .. " vs " .. tostring(p42) .. ")")

        -- VitalsReadout_HUD.formatTitle is what actually reaches the player's
        -- eye; assert the agreed version survives into that string rather than
        -- trusting that it does.
        local title = VitalsReadout_HUD.formatTitle(vLua)
        check(title:find(vLua, 1, true) ~= nil,
            "the panel title carries the version (" .. title .. ")")
    end
end

-- ── The changelog exists and still has somewhere to write ───────────────────
-- Deliberately a WEAK guard, and labelled as one. auto_pilot enforces
-- "shipped Lua changed => CHANGELOG changed" in CI by diffing a branch against
-- its base; this repo has no CI, and loadcheck reads the working
-- tree rather than a diff, so it cannot ask that question. Guarding only
-- existence and the [Unreleased] heading catches deletion and truncation, which
-- is worth having and is not worth dressing up as more than it is -- a gate
-- that claimed to enforce entries while checking only existence would be the
-- same kind of lie this project keeps removing from the panel.

print("\nChangelog:")
do
    local changelog = read_file(here .. "/../CHANGELOG.md")
    check(changelog ~= nil, "CHANGELOG.md exists")
    if changelog then
        check(changelog:find("## %[Unreleased%]") ~= nil,
            "CHANGELOG.md has an [Unreleased] section to write into")
    end
end

-- ── No bare '%' in any options-page string ──────────────────────────────────
-- Vanilla's mod options panel runs every label through Translator.getText,
-- which hands it to Java's String.format. A label containing "(%)" therefore
-- makes the engine parse "%)" as a format conversion and throw
-- UnknownFormatConversionException -- caught and logged, never fatal, so the
-- page still renders and the only symptom is a Java stack trace in console.txt
-- on every load. That is exactly the kind of bug that ships.
--
-- A source scan rather than a value check, because these labels are locals
-- inside Options.lua and are not reachable from a loaded module. Comment lines
-- are stripped first: the note explaining this rule necessarily contains the
-- very pattern it forbids.

print("\nOptions labels:")
local f = io.open(client .. "VitalsReadout_Options.lua", "r")
if not f then
    check(false, "could not read Options source")
else
    local src = f:read("*a")
    f:close()
    local bad = {}
    local lineNo = 0
    for line in (src .. "\n"):gmatch("([^\n]*)\n") do
        lineNo = lineNo + 1
        if not line:match("^%s*%-%-") then
            for str in line:gmatch('"([^"]*)"') do
                -- A doubled %% is the correct escape and is allowed.
                if str:gsub("%%%%", ""):find("%%") then
                    bad[#bad + 1] = lineNo .. ': "' .. str .. '"'
                end
            end
        end
    end
    check(#bad == 0, #bad == 0 and "no bare '%' in any label"
        or ("bare '%' in label(s): " .. table.concat(bad, ", ")))
end

-- ── The options page offers a toggle for every block the panel draws ────────
-- The modules were loaded at the top of this file with PZAPI, Events and
-- Keyboard all NIL -- the degraded path, which must stay tested. This section
-- is the OTHER half: bring up a faithful minimal PZAPI.ModOptions (the surface
-- documented in Options' own header, read out of client/PZAPI/ModOptions.lua),
-- reload Options so registration succeeds, and hold the page's section
-- toggles equal to C.GROUP_VISIBLE in both directions.
--
-- Why this guard exists: the moodle block shipped 2026-08-15 with visibility
-- plumbing end to end (C.GROUP_VISIBLE.moodles, Format's group check) but NO
-- tickbox. By 2026-08-16 it was the largest possible block in the panel (26
-- types) and the only one a player could not turn off, while the page's own
-- description said "Which blocks the panel draws. Turn off what you don't
-- read." A generated block is added to _sectionDefs by hand, so the next one
-- can make the same mistake; this is what fails when it does. Both producers
-- take no options or flags, so this single comparison covers the whole space.

print("\nSection toggles vs the blocks the panel draws:")
do
    local builtPage = nil
    Keyboard = { KEY_F7 = 65 }                      -- luacheck: ignore 111
    PZAPI = { ModOptions = {} }                     -- luacheck: ignore 111
    -- Dot-form with an explicit throwaway self: the page's own colon-methods
    -- carry their own implicit self, which would shadow create's under the
    -- colon form and luacheck rightly objects.
    function PZAPI.ModOptions.create(_, modId, modName)
        local page = { _options = {}, id = modId, name = modName }
        local function addOpt(id, value)
            local opt = { value = value }
            function opt:getValue() return self.value end
            function opt:setValue(v) self.value = v end
            page._options[id] = opt
            return opt
        end
        function page:addTitle(t) end               -- luacheck: ignore 212
        function page:addDescription(t) end         -- luacheck: ignore 212
        function page:addSeparator() end
        function page:addTickBox(id, name, value) return addOpt(id, value) end
        function page:addSlider(id, name, mn, mx, st, value)
            return addOpt(id, value)
        end
        function page:addKeyBind(id, name, key) return addOpt(id, key) end
        function page:getOption(id) return page._options[id] end
        builtPage = page
        return page
    end
    function PZAPI.ModOptions.load() end

    local reloaded, rerr = pcall(dofile, client .. "VitalsReadout_Options.lua")
    check(reloaded, "Options reloads with PZAPI present"
        .. (reloaded and "" or ("  -> " .. tostring(rerr))))
    check(VitalsReadout_Options.isRegistered(),
        "the settings page registered against the stub API")

    if builtPage then
        -- Both derived sets are printed in every failure message: a
        -- mis-derived set is otherwise invisible in both directions on a
        -- clean tree, and the control run is the only moment it is observed.
        local pageToggles = {}
        for id in pairs(builtPage._options) do
            local stem = id:match("^sec_(.+)$")
            if stem then pageToggles[#pageToggles + 1] = stem end
        end
        table.sort(pageToggles)
        local visKeys = {}
        for k in pairs(VitalsReadout_Constants.GROUP_VISIBLE) do
            visKeys[#visKeys + 1] = k
        end
        table.sort(visKeys)
        -- Read-nothing refusals, not count pins: the sets are derived fresh
        -- each run and the comparisons below do the real work.
        check(#visKeys > 0, "GROUP_VISIBLE yielded keys to compare")
        check(#pageToggles > 0, "the page yielded sec_* toggles to compare")

        -- Direction 1: every block the panel can draw has a toggle. This is
        -- the direction the moodle block failed for two days.
        local untoggleable = {}
        for _, k in ipairs(visKeys) do
            if builtPage._options["sec_" .. k] == nil then
                untoggleable[#untoggleable + 1] = k
            end
        end
        check(#untoggleable == 0, #untoggleable == 0
            and ("every GROUP_VISIBLE block has a section toggle ("
                .. table.concat(visKeys, ", ") .. ")")
            or ("blocks the panel draws but the page cannot toggle: "
                .. table.concat(untoggleable, ", ") .. " (page toggles: "
                .. table.concat(pageToggles, ", ") .. ")"))

        -- Direction 2: every toggle writes a real block. A sec_* option whose
        -- group key does not exist is dead UI -- ticked or not, nothing moves.
        local dead = {}
        for _, stem in ipairs(pageToggles) do
            if VitalsReadout_Constants.GROUP_VISIBLE[stem] == nil then
                dead[#dead + 1] = stem
            end
        end
        check(#dead == 0, #dead == 0
            and ("every section toggle writes a real block ("
                .. table.concat(pageToggles, ", ") .. ")")
            or ("toggles with no block behind them: "
                .. table.concat(dead, ", ") .. " (GROUP_VISIBLE keys: "
                .. table.concat(visKeys, ", ") .. ")"))

        -- The behaviour difference, not just existence: a toggle can exist,
        -- point at a misspelled key, and pass both directions above. Turning
        -- the moodle toggle off must remove the block from the model; turning
        -- it back on must restore it. Same snapshot the end-to-end checks
        -- used, which carries 5 active moodles.
        local moodleOpt =
            builtPage._options["sec_" .. VitalsReadout_Constants.MOODLE_GROUP_ID]
        check(moodleOpt ~= nil, "the moodle toggle exists to exercise")
        if moodleOpt then
            local function moodleHeaderShown()
                local m = VitalsReadout_Format.buildModel(snap, {
                    groups = VitalsReadout_Constants.GROUP_VISIBLE,
                    hideZeros = false,
                })
                for _, r in ipairs(m) do
                    if r.kind == "header" and r.label
                        == VitalsReadout_Constants.MOODLE_GROUP_TITLE then
                        return true
                    end
                end
                return false
            end
            check(moodleOpt:getValue() == true,
                "the moodle toggle defaults ON, matching GROUP_VISIBLE")
            check(moodleHeaderShown(),
                "baseline: the moodle block renders while the toggle is on")
            moodleOpt:setValue(false)
            VitalsReadout_Options.applyToConstants()
            check(VitalsReadout_Constants.GROUP_VISIBLE.moodles == false,
                "saving the toggle OFF lands in GROUP_VISIBLE")
            check(not moodleHeaderShown(),
                "toggle OFF removes the moodle block from the model")
            moodleOpt:setValue(true)
            VitalsReadout_Options.applyToConstants()
            check(VitalsReadout_Constants.GROUP_VISIBLE.moodles == true
                    and moodleHeaderShown(),
                "toggle ON restores the moodle block")
        end
    end
end

print("")
if ok then
    print("loadcheck passed")
    os.exit(0)
end
print("loadcheck FAILED")
os.exit(1)
