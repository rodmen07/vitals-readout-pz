-- VitalsReadout_Format.lua
-- Turns a snapshot into the exact list of rows the HUD draws.
--
-- Pure: no engine calls, no clock, no player, no drawing.  buildModel() takes a
-- snapshot table and returns an array of row tables, and the HUD's render loop
-- does nothing but walk that array and call drawText.  Every decision worth
-- getting right — which rows appear, what the numbers say, what colour they
-- are — therefore happens in a function that plain lua5.1 can call, and
-- tests/test_format.lua calls all of them.
--
-- This split is deliberate and is the one architectural rule of the mod: the
-- HUD must stay too dumb to be wrong.  A formatting bug found in game should be
-- reproducible in a test without launching Project Zomboid, and it is only ever
-- that way if the layer holding the logic never touches ISUI.
--
-- Row shapes produced:
--   { kind = "header", label = <string> }
--   { kind = "row",    label, value, rate, eta, r, g, b }
--   { kind = "sub",    label }                     -- indented detail line
--   { kind = "note",   label }                     -- dimmed status message

VitalsReadout_Format = {}
local F = VitalsReadout_Format
local C = VitalsReadout_Constants

-- ── Numbers ─────────────────────────────────────────────────────────────────

--- Position of `value` inside `lo..hi`, as 0..100.  Clamped, because the engine
--- does occasionally report a value a hair outside the range it advertises and
--- "-0.3%" in the HUD is a worse answer than "0.0%".
function F.pct(value, lo, hi)
    if type(value) ~= "number" or type(lo) ~= "number"
        or type(hi) ~= "number" or hi <= lo then
        return nil
    end
    local t = (value - lo) / (hi - lo) * 100
    if t < 0 then return 0 end
    if t > 100 then return 100 end
    return t
end

--- How bad this value is, 0 (healthy) to 1 (worst), honouring def.goodHigh.
--- One scale for every row is what lets a single colour rule cover the whole
--- panel: the player learns "green good, red bad" once and it holds for
--- endurance (where 100% is good) and hunger (where it is not) alike.
function F.badness(def, value, lo, hi)
    -- neutral: the engine offers no basis for calling this value good or bad,
    -- so the mod declines to.  nil flows to F.color's neutral fallback, and the
    -- row renders in the plain label colour with its bar length intact -- the
    -- number and the length are facts, the colour would have been a guess.
    if def and def.neutral then return nil end
    local p = F.pct(value, lo, hi)
    if p == nil then return nil end
    local t = p / 100
    -- There is deliberately no `goodMid` (bad at both ends, healthy in the
    -- middle).  It existed for exactly one def -- body weight -- and scored
    -- badness as distance from the midpoint of the range, which declared 80 kg
    -- healthy on the authority of a debug slider's bounds and nothing else.
    -- No kg band for the weight traits is discoverable in the readable tree,
    -- so weight is `neutral` now and the mechanism went with it: a facility
    -- whose only user was an invented threshold is an invitation to invent
    -- another one.  Re-add it only alongside a band read out of the engine.
    if def and def.goodHigh then return 1 - t end
    return t
end

--- Bar fill as 0..1: where the value sits in its range.
---
--- Deliberately independent of goodHigh.  A bar answers "how much of this is
--- there", and the answer for endurance 76% is three quarters full whether or
--- not high endurance is good news; the colour is what says good or bad.
--- @return number|nil  nil when there is no usable range, so no bar is drawn
function F.fill(value, lo, hi)
    local p = F.pct(value, lo, hi)
    if p == nil then return nil end
    return p / 100
end

local function _lerp(a, b, t) return a + (b - a) * t end

--- Colour for a badness in 0..1: good -> warn at the midpoint -> bad.
--- @return number r, number g, number b
function F.color(badness)
    if type(badness) ~= "number" then
        return C.COLOR_LABEL.r, C.COLOR_LABEL.g, C.COLOR_LABEL.b
    end
    if badness < 0 then badness = 0 end
    if badness > 1 then badness = 1 end
    local from, to, t
    if badness < 0.5 then
        from, to, t = C.COLOR_GOOD, C.COLOR_WARN, badness / 0.5
    else
        from, to, t = C.COLOR_WARN, C.COLOR_BAD, (badness - 0.5) / 0.5
    end
    return _lerp(from.r, to.r, t), _lerp(from.g, to.g, t), _lerp(from.b, to.b, t)
end

--- The value column: a percentage of range, or a raw number with the def's
--- decimals and suffix.
function F.formatValue(def, value, lo, hi)
    if type(value) ~= "number" then return "--" end
    -- "8.6 / 15.0": both halves matter and neither implies the other. Carry
    -- weight is the case -- the load alone is meaningless without the capacity,
    -- and the capacity is a property of the character rather than a constant,
    -- so it cannot live in the label.
    if def.fmt == "ratio" then
        local dec = def.dec or 1
        if type(hi) ~= "number" then
            return string.format("%." .. dec .. "f", value)
        end
        return string.format("%." .. dec .. "f / %." .. dec .. "f", value, hi)
    end
    if def.fmt == "num" then
        local dec = def.dec or 0
        return string.format("%." .. dec .. "f%s", value, def.suffix or "")
    end
    local p = F.pct(value, lo, hi)
    if p == nil then return string.format("%.2f", value) end
    return string.format("%.1f%%", p)
end

--- The rate column.  Percentage-formatted stats report percentage POINTS per
--- game hour (so "+6.2%/h" on hunger means 6.2 points of the bar per hour, not
--- 6.2% of the current value — the compounding reading would be wrong and is
--- the easy mistake here).  Raw stats report raw units per hour.
function F.formatRate(def, rate, lo, hi)
    if type(rate) ~= "number" then return nil end
    if def.fmt == "num" then
        local dec = def.dec or 0
        if math.abs(rate) < (10 ^ -dec) / 2 then return nil end
        return string.format("%+." .. dec .. "f/h", rate)
    end
    if type(lo) ~= "number" or type(hi) ~= "number" or hi <= lo then
        return nil
    end
    local pctPerHour = rate / (hi - lo) * 100
    if math.abs(pctPerHour) < C.RATE_EPSILON then return nil end
    return string.format("%+.1f%%/h", pctPerHour)
end

--- The ETA column.  Sub-hour arrivals are printed in minutes because "in 0.3h"
--- is a number the player has to convert before it means anything.
function F.formatEta(hours, bound, lo)
    if type(hours) ~= "number" then return nil end
    local which = (bound ~= nil and lo ~= nil and bound <= lo) and "min" or "max"
    if hours < 1 then
        return string.format("%s in %dm", which, math.max(1, math.floor(hours * 60)))
    end
    return string.format("%s in %.1fh", which, hours)
end

-- ── Model ───────────────────────────────────────────────────────────────────

--- Should this row be omitted under the "hide healthy zeros" option?
---
--- Only defs marked zeroOK are eligible: those are the stats whose healthy
--- state IS zero (pain, poison, zombie fever).  Hunger is never hidden at 0,
--- because "hunger 0%" is information the player asked for.
local function _isHiddenZero(def, value, lo, hi, opts)
    if not opts.hideZeros then return false end
    if not def.zeroOK then return false end
    local p = F.pct(value, lo, hi)
    if p ~= nil then return p < 0.05 end
    -- A rangeless def has no percentage to test, so "zero" falls back to the
    -- printed number: hidden exactly when the value would render as 0 at the
    -- def's own decimals.  Anything the player could actually read survives.
    if type(value) ~= "number" then return false end
    return math.abs(value) < (10 ^ -(def.dec or 0)) / 2
end

--- Build the full row list for a snapshot.
---
--- @param snapshot table  from VitalsReadout_Data.snapshot
--- @param opts table|nil  {
---     groups   = { [groupId] = boolean },  -- visibility; default all on
---     hideZeros, showRates, showEta = boolean,
---     rateFn   = function(id) -> number|nil,  -- defaults to Rates.slope
---   }
--- @return table  array of rows
function F.buildModel(snapshot, opts)
    opts = opts or {}
    local groups = opts.groups or {}
    local rows = {}

    local rateFn = opts.rateFn
    if rateFn == nil and VitalsReadout_Rates then
        rateFn = VitalsReadout_Rates.slope
    end

    if type(snapshot) ~= "table" or type(snapshot.values) ~= "table" then
        rows[#rows + 1] = { kind = "note", label = "No character data." }
        return rows
    end

    for _, group in ipairs(C.GROUPS) do
        if groups[group.id] ~= false then
            local body = {}
            for _, def in ipairs(group.stats) do
                local value = snapshot.values[def.id]
                if value ~= nil then
                    local range = snapshot.ranges[def.id] or {}
                    local lo, hi = range[1], range[2]
                    if not _isHiddenZero(def, value, lo, hi, opts) then
                        local bad = F.badness(def, value, lo, hi)
                        local r, g, b = F.color(bad)
                        local row = {
                            kind  = "row",
                            label = def.label,
                            value = F.formatValue(def, value, lo, hi),
                            -- How full the bar is: raw position in range, NOT
                            -- badness.  Endurance at 76% draws a bar three
                            -- quarters full and coloured green; badness would
                            -- draw it a quarter full, which reads as "nearly
                            -- empty" for a stat that is nearly full.  Colour
                            -- carries good/bad, length carries how much.
                            fill  = F.fill(value, lo, hi),
                            -- No opinion available, so the row must LOOK like
                            -- it has none.  Observed in game: drawing these
                            -- bars in the label colour made them the brightest
                            -- thing in the panel -- louder than the judged
                            -- rows, which is exactly backwards.  The HUD draws
                            -- a flagged row recessive.
                            neutral = (bad == nil) or nil,
                            r = r, g = g, b = b,
                        }
                        if def.rate and rateFn then
                            local slope = rateFn(def.id)
                            if opts.showRates ~= false then
                                row.rate = F.formatRate(def, slope, lo, hi)
                            end
                            if opts.showEta ~= false and VitalsReadout_Rates then
                                local h, bound =
                                    VitalsReadout_Rates.eta(value, slope, lo, hi)
                                row.eta = F.formatEta(h, bound, lo)
                            end
                        end
                        body[#body + 1] = row
                    end
                end
            end
            -- A group whose every row was hidden contributes no header either;
            -- a lone "Condition" heading over nothing is worse than silence.
            if #body > 0 then
                rows[#rows + 1] = { kind = "header", label = group.title }
                for _, r in ipairs(body) do rows[#rows + 1] = r end
            end
        end
    end

    if groups[C.MOODLE_GROUP_ID] ~= false then
        local moodles = snapshot.moodles or {}
        if #moodles > 0 then
            rows[#rows + 1] = { kind = "header", label = C.MOODLE_GROUP_TITLE }
            for _, m in ipairs(moodles) do
                -- Level 1-4. Fill is level/MAX -- how much of the moodle
                -- there is, a fact either way. Colour is a judgement and
                -- follows the entry's evidence: the default reading is
                -- bad-as-it-rises, but a moodle marked `good` in C.MOODLES
                -- (Well Fed, whose level names carry no negative language at
                -- any level) is good news, so it renders GOOD at every level.
                -- The old premise here -- "a moodle showing at all is bad
                -- news by definition" -- was false the whole time FOOD_EATEN
                -- was in the list, and painted a well-fed character red for
                -- the best nutrition state in the game.
                local t = m.level / C.MOODLE_MAX_LEVEL
                local r, g, b = F.color(m.good and 0 or t)
                -- The game's own per-level status name, when Data could fetch
                -- one: "Hungry - Peckish" reads as the game speaking, a bare
                -- "Hungry 1 / 4" as the mod summarising. Collapsed when the
                -- name merely repeats the label ("Pain - Pain" says less than
                -- "Pain"). ASCII hyphen, not an em dash: nothing has proven
                -- PZ's Small font renders one (the degree-sign doctrine).
                local label = m.label
                if type(m.name) == "string" and m.name ~= ""
                    and m.name ~= m.label then
                    label = m.label .. " - " .. m.name
                end
                rows[#rows + 1] = {
                    kind  = "row",
                    label = label,
                    value = string.format("%d / %d", m.level, C.MOODLE_MAX_LEVEL),
                    fill  = t,
                    r = r, g = g, b = b,
                }
            end
        end
    end

    if groups[C.INJURY_GROUP_ID] ~= false then
        local inj = snapshot.injuries or {}
        if #inj > 0 then
            rows[#rows + 1] = { kind = "header", label = C.INJURY_GROUP_TITLE }
            for _, part in ipairs(inj) do
                local r, g, b = F.color(
                    part.health and (1 - (part.health / 100)) or 0.5)
                rows[#rows + 1] = {
                    kind  = "row",
                    label = part.name,
                    value = part.health
                        and string.format("%.0f hp", part.health) or "--",
                    fill  = part.health and F.fill(part.health, 0, 100) or nil,
                    r = r, g = g, b = b,
                }
                local bits = {}
                for _, f in ipairs(part.fields) do
                    bits[#bits + 1] = string.format("%s %.0f", f.label, f.value)
                end
                if #bits > 0 then
                    rows[#rows + 1] = {
                        kind = "sub", label = table.concat(bits, "  "),
                    }
                end
            end
        end
    end

    if #rows == 0 then
        -- ASCII hyphen, like every string this mod authors: nothing has proven
        -- PZ's Small font renders an em dash (the degree-sign doctrine), and a
        -- note is drawn in exactly that font.
        rows[#rows + 1] = { kind = "note", label = "Nothing to show - enable a section in Options > Mods." }
    end

    -- Budget the rows to what the panel can actually show, and SAY what did not
    -- fit.  A fully populated panel is 1172px on a 1080px screen (measured, not
    -- estimated: 17 body parts at two rows each plus five sections), so without
    -- this the tail is simply lost -- and a view that silently drops rows reads
    -- as complete when it is not, which is the failure this whole mod exists
    -- against.
    --
    -- maxRows is passed IN rather than computed here: the screen size is an
    -- engine question and this layer stays pure.  Rows fall off the END in
    -- engine order; no severity ranking decides what survives, because any such
    -- ranking would be exactly the invented judgement this mod has removed
    -- twice already.
    if type(opts.maxRows) == "number" and opts.maxRows > 0
        and #rows > opts.maxRows then
        local kept = {}
        -- One slot is spent on the note itself, so the note can never be the
        -- thing that gets truncated away.
        for i = 1, opts.maxRows - 1 do kept[i] = rows[i] end
        -- `dropped` is always at least 2 by construction: truncation keeps
        -- maxRows-1 content rows, so the smallest overflow (#rows = maxRows+1)
        -- already loses two -- the row that did not fit plus the row the note
        -- displaced.  There is deliberately no singular "+1 more row" branch
        -- for a string that cannot print; a unit test pins the minimum.
        -- ASCII hyphen for the same reason as the note above: the em dash is
        -- unproven in the font this line renders in.
        local dropped = #rows - #kept
        kept[#kept + 1] = {
            kind = "note",
            label = string.format("+%d more rows - panel is at the screen edge",
                dropped),
        }
        return kept
    end

    return rows
end
