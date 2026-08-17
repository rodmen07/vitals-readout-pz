-- VitalsReadout_Data.lua
-- The ONLY file in this mod that talks to the game engine.
--
-- It turns a live player into a plain Lua table of numbers — no Java objects,
-- no userdata, nothing that needs a running game to inspect.  Everything
-- downstream (rate fitting, formatting, layout) consumes that table, which is
-- what lets those layers be unit-tested under plain lua5.1 with no PZ at all.
--
-- The engine is treated as hostile throughout: every accessor is wrapped, and a
-- stat that does not resolve is simply absent from the snapshot rather than a
-- nil that detonates three layers later.  That is not paranoia about this
-- build — it is what makes the mod survive the NEXT one.  B42 already deleted
-- the whole getHunger()/getThirst() family that B41 mods were written against;
-- a mod that reads 24 stats should degrade to reading 23 when the 24th is
-- renamed, not fail to load.

VitalsReadout_Data = {}
local D = VitalsReadout_Data
local C = VitalsReadout_Constants

-- ── Enum resolution ─────────────────────────────────────────────────────────
-- CharacterStat members are resolved once and cached.  A miss is cached too
-- (as `false`), so a stat this build does not have costs one lookup per
-- session rather than one per frame.
local _statCache = {}

--- Resolve a CharacterStat member by name.
--- @param name string|nil  e.g. "HUNGER"
--- @return userdata|nil    the enum member, or nil if this build lacks it
function D.resolveStat(name)
    if type(name) ~= "string" then return nil end
    local cached = _statCache[name]
    if cached ~= nil then
        return cached or nil
    end
    local ok, member = pcall(function() return CharacterStat[name] end)
    if not ok or member == nil then
        _statCache[name] = false
        return nil
    end
    _statCache[name] = member
    return member
end

-- Ranges are asked of the enum once per stat and cached: they are compiled into
-- the build and cannot change mid-session.
local _rangeCache = {}

--- The display range for a def.
---
--- For a CharacterStat the engine is asked for its own bounds
--- (getMinimumValue/getMaximumValue, verified in ISStatsAndBody.lua:157-158),
--- which is why no CharacterStat range is hard-coded anywhere in this mod.  For
--- nutrition and body-damage defs the literals on the def are used, because
--- those Java beans expose no range accessors.
---
--- A def marked `rangeless` returns NOTHING, on purpose.  Before that flag
--- existed this function answered 0..1 for any def it could not resolve, which
--- was fine while every def had a resolvable range and becomes a lie the
--- moment one does not: a fake 0..1 turns into a fake bar and a fake colour
--- three layers up.  nil here means the snapshot stores no range, Format draws
--- no bar and claims no colour, and the row is just the number -- which is all
--- the engine actually offered.
--- @param def table
--- @return number|nil min, number|nil max
function D.rangeOf(def)
    if def.rangeless then return nil end
    if def.min and def.max then return def.min, def.max end
    local cached = _rangeCache[def.id]
    if cached then return cached[1], cached[2] end

    local lo, hi = 0, 1
    local member = D.resolveStat(def.stat)
    if member then
        local ok, a, b = pcall(function()
            return member:getMinimumValue(), member:getMaximumValue()
        end)
        if ok and type(a) == "number" and type(b) == "number" and b > a then
            lo, hi = a, b
        end
    end
    _rangeCache[def.id] = { lo, hi }
    return lo, hi
end

-- ── Single-value reads ──────────────────────────────────────────────────────

--- Read one def's current value off the player.
---
--- Six kinds of def are supported and dispatched here rather than by the
--- caller, so adding a seventh source later touches this function only:
---   def.stat   -> player:getStats():get(CharacterStat[name])
---   def.get    -> player:getNutrition()[get](...)
---   def.inv    -> player:getInventory()[inv](...)
---   def.body   -> player:getBodyDamage()[body](...)
---   def.thermo -> player:getBodyDamage():getThermoregulator()[thermo](...)
---                 (the chain vanilla's climate debug builds,
---                 PlayerClimateDebug.lua:84)
---   def.pget   -> player[pget](player)  -- a getter on the player itself
--- @return number|nil
function D.readValue(player, def)
    if not player or not def then return nil end

    if def.stat then
        local member = D.resolveStat(def.stat)
        if not member then return nil end
        local ok, v = pcall(function() return player:getStats():get(member) end)
        return (ok and type(v) == "number") and v or nil
    end

    if def.get then
        local ok, v = pcall(function()
            local n = player:getNutrition()
            return n and n[def.get](n) or nil
        end)
        return (ok and type(v) == "number") and v or nil
    end

    if def.inv then
        local ok, v = pcall(function()
            local inv = player:getInventory()
            return inv and inv[def.inv](inv) or nil
        end)
        return (ok and type(v) == "number") and v or nil
    end

    if def.body then
        local ok, v = pcall(function()
            local b = player:getBodyDamage()
            return b and b[def.body](b) or nil
        end)
        return (ok and type(v) == "number") and v or nil
    end

    if def.thermo then
        local ok, v = pcall(function()
            local b = player:getBodyDamage()
            local t = b and b:getThermoregulator() or nil
            return t and t[def.thermo](t) or nil
        end)
        return (ok and type(v) == "number") and v or nil
    end

    if def.pget then
        local ok, v = pcall(function() return player[def.pget](player) end)
        return (ok and type(v) == "number") and v or nil
    end

    return nil
end

-- ── Injuries ────────────────────────────────────────────────────────────────

--- Every wounded body part, as plain tables.
---
--- "Wounded" means at least one INJURY_FIELDS getter reports a non-zero value.
--- Health alone does not qualify: a part at 99/100 from a healed scratch is not
--- something the player needs a row about, and including it would push the real
--- wounds off the bottom of the panel.
--- @return table  array of { name, health, fields = { {label, value}, ... } }
function D.readInjuries(player)
    local out = {}
    if not player then return out end

    local ok, parts = pcall(function()
        return player:getBodyDamage():getBodyParts()
    end)
    if not ok or not parts then return out end

    -- BodyPartType.ToIndex(BodyPartType.MAX) is the vanilla idiom for "how many
    -- body parts are there" (used the same way in ISHealthPanel and in the
    -- ClientCommands wound sync).  Iterating parts:size() directly would work
    -- too, but this matches what the engine's own code does.
    local okMax, maxIndex = pcall(function()
        return BodyPartType.ToIndex(BodyPartType.MAX)
    end)
    if not okMax or type(maxIndex) ~= "number" then return out end

    for i = 0, maxIndex - 1 do
        local part = nil
        pcall(function() part = parts:get(i) end)
        if part then
            local fields = {}
            for _, f in ipairs(C.INJURY_FIELDS) do
                local okv, v = pcall(function() return part[f.get](part) end)
                if okv and type(v) == "number" and v > 0 then
                    fields[#fields + 1] = { label = f.label, value = v }
                end
            end
            if #fields > 0 then
                local name = "part " .. tostring(i)
                pcall(function()
                    name = BodyPartType.getDisplayName(part:getType())
                end)
                local health = nil
                local okh, h = pcall(function() return part:getHealth() end)
                if okh and type(h) == "number" then health = h end
                out[#out + 1] = {
                    name = name, health = health, fields = fields,
                }
            end
        end
    end
    return out
end

-- ── Snapshot ────────────────────────────────────────────────────────────────

--- The whole readable state of the character as one plain table.
---
--- Shape (all keys optional except `hours`):
---   {
---     hours    = <number>,             -- getWorldAgeHours() at capture
---     values   = { [defId] = number },
---     ranges   = { [defId] = {min, max} },
---     injuries = { {name, health, fields}, ... },
---   }
---
--- Ranges travel INSIDE the snapshot rather than being looked up by the
--- formatter, which is the seam that keeps Format engine-free: given a
--- snapshot, every percentage in the HUD can be recomputed with no game
--- running, which is exactly what the tests do.
function D.snapshot(player)
    local snap = { values = {}, ranges = {}, injuries = {} }

    local okT, hours = pcall(function()
        return getGameTime():getWorldAgeHours()
    end)
    snap.hours = (okT and type(hours) == "number") and hours or 0

    if not player then return snap end

    for _, group in ipairs(C.GROUPS) do
        for _, def in ipairs(group.stats) do
            local v = D.readValue(player, def)
            if v ~= nil then
                snap.values[def.id] = v
                -- A rangeless def gets NO entry in snap.ranges -- storing the
                -- old 0..1 fallback here would hand Format a fake bar and a
                -- fake colour for a value the engine never bounded.
                local lo, hi = D.rangeOf(def)
                if lo ~= nil then
                    -- A def whose ceiling is a property of the CHARACTER
                    -- rather than of the build -- carry capacity moves with
                    -- traits and Strength -- names the player method that
                    -- supplies it. Read per snapshot, never cached: the whole
                    -- point is that it changes. A failed read leaves the def's
                    -- literal in place rather than dropping the row.
                    if def.maxFrom then
                        local okM, m = pcall(function()
                            return player[def.maxFrom](player)
                        end)
                        if okM and type(m) == "number" and m > lo then hi = m end
                    end
                    snap.ranges[def.id] = { lo, hi }
                end
            end
        end
    end

    snap.injuries = D.readInjuries(player)
    snap.moodles = D.readMoodles(player)
    return snap
end

--- The game's own status name for a moodle at a level, or nil.
---
--- "Peckish", "Well Fed", "Massive Blood Loss" -- the per-level display names
--- vanilla itself shows, fetched exactly the way vanilla's health panel does:
--- getText("Moodles_<key>_lvl<level>") (ISHealthPanel.lua:472). Nil means "no
--- name available" and the caller falls back to the def's static label.
---
--- Two failure shapes are guarded, both real:
---   * getText missing entirely (the engine not up yet) -- pcall eats it.
---   * getText ECHOING THE KEY, which is what the Translator does for a key
---     with no translation. That is a normal state, not an error: CantSprint
---     has only a lvl1 name, Dead and Zombie only lvl4, so a level between
---     gets the echo and must read as "no name", never as a row that prints
---     "Moodles_Dead_lvl2" at the player.
--- @param m table      a C.MOODLES entry
--- @param level number 1..4
--- @return string|nil
function D.moodleName(m, level)
    if not m or type(m.key) ~= "string" then return nil end
    local key = "Moodles_" .. m.key .. "_lvl" .. tostring(level)
    local ok, name = pcall(function() return getText(key) end)
    if not ok or type(name) ~= "string" then return nil end
    if name == "" or name == key then return nil end
    return name
end

--- Active moodles and their exact levels.
---
--- Only moodles at level 1+ are returned: level 0 means the moodle is not
--- showing at all, and a list of twenty-six zeroes is not information. The
--- icons already tell the player a moodle is present; the LEVEL is the number
--- they only imply, and is the reason this block exists.
---
--- A MoodleType member this build does not have simply yields nothing, exactly
--- like an absent CharacterStat -- the guard that lets C.MOODLES carry the 15
--- member names inferred from the translation file (see the note there): a
--- wrong inference costs a missing row, never an error.
--- @return table  array of { label, level, name?, good? }
function D.readMoodles(player)
    local out = {}
    if not player then return out end

    local moodles = nil
    local ok = pcall(function() moodles = player:getMoodles() end)
    if not ok or not moodles then return out end

    for _, m in ipairs(C.MOODLES) do
        local okL, level = pcall(function()
            local t = MoodleType[m.type]
            if t == nil then return nil end
            return moodles:getMoodleLevel(t)
        end)
        if okL and type(level) == "number" and level > 0 then
            out[#out + 1] = {
                label = m.label,
                level = level,
                name  = D.moodleName(m, level),
                good  = m.good or nil,
            }
        end
    end
    return out
end

--- The local player, however this build wants to be asked.
---
--- getSpecificPlayer(0) is the correct call on a split-screen-capable client
--- and getPlayer() is the correct one everywhere else; asking for both in order
--- costs nothing and removes a class of "works in SP, nil in the other mode"
--- bug that is tedious to reproduce.
--- @return userdata|nil
function D.player()
    local ok, p = pcall(function() return getSpecificPlayer(0) end)
    if ok and p then return p end
    local ok2, p2 = pcall(getPlayer)
    return (ok2 and p2) or nil
end
