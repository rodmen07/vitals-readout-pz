-- VitalsReadout_Rates.lua
-- Per-stat rate of change, in units per IN-GAME hour.
--
-- Pure arithmetic over plain numbers: this file never touches the engine, never
-- reads a clock, and never reads a player.  Time arrives as an argument (the
-- world-age hours the caller captured), so every function here is exercisable
-- from plain lua5.1 — see tests/test_rates.lua, which feeds it synthetic ramps
-- and asserts the fitted slope.
--
-- ── Why a fitted slope and not (last - first) / dt ─────────────────────────
-- PZ stats do not move smoothly.  Hunger ticks up in discrete steps, eating
-- drops it in one jump, and the sampler catches whatever the value happens to
-- be at that instant.  An endpoint difference is entirely at the mercy of those
-- two samples: land one right after a step and the reported rate doubles.  A
-- least-squares fit over the whole window uses every sample, so a single step
-- boundary moves the answer by roughly 1/n instead of by half.
--
-- The cost is that a fit is wrong in a different way — it lags a genuine change
-- in conditions, averaging the old regime with the new for as long as both are
-- in the window.  That is why the window is one game hour rather than the whole
-- session (see RATE_WINDOW_HOURS): long enough to average out the step noise,
-- short enough that sitting down to rest shows up in the endurance rate while
-- the player is still sitting there.

VitalsReadout_Rates = {}
local R = VitalsReadout_Rates
local C = VitalsReadout_Constants

-- _series[id] = { {h = <hours>, v = <value>}, ... } oldest first.
local _series = {}

--- Drop every retained sample.  Called when the character changes (death,
--- respawn, a new game) — carrying the old character's hunger curve into the
--- new one's HUD would be worse than showing nothing.
function R.reset()
    _series = {}
end

--- Record one observation.
---
--- Samples must arrive with non-decreasing `hours`; one that goes backwards
--- means the world clock was reset under us (a load into an earlier save),
--- and the series is dropped rather than fitted across the discontinuity.
--- @param id    string
--- @param hours number  in-game hours, monotonic
--- @param value number
function R.push(id, hours, value)
    if type(id) ~= "string" or type(hours) ~= "number"
        or type(value) ~= "number" then
        return
    end

    local s = _series[id]
    if not s then
        s = {}
        _series[id] = s
    end

    local last = s[#s]
    if last and hours < last.h then
        -- Clock went backwards: everything retained describes a world that is
        -- no longer this one.
        s = {}
        _series[id] = s
    end

    s[#s + 1] = { h = hours, v = value }

    -- Evict by age first, then by count.  Age is the meaningful bound (it is
    -- what makes the slope describe "the last game hour"); the count cap only
    -- exists so a very short sample interval cannot grow the table without
    -- limit.
    local cutoff = hours - C.RATE_WINDOW_HOURS
    local firstKept = 1
    while firstKept < #s and s[firstKept].h < cutoff do
        firstKept = firstKept + 1
    end
    if firstKept > 1 then
        local trimmed = {}
        for i = firstKept, #s do trimmed[#trimmed + 1] = s[i] end
        s = trimmed
        _series[id] = s
    end
    while #s > C.RATE_MAX_SAMPLES do
        table.remove(s, 1)
    end
end

--- Push every rate-enabled def out of a snapshot in one call.
--- @param snapshot table  as produced by VitalsReadout_Data.snapshot
function R.pushSnapshot(snapshot)
    if type(snapshot) ~= "table" or type(snapshot.values) ~= "table" then
        return
    end
    local hours = snapshot.hours or 0
    for _, group in ipairs(C.GROUPS) do
        for _, def in ipairs(group.stats) do
            if def.rate then
                local v = snapshot.values[def.id]
                if v ~= nil then R.push(def.id, hours, v) end
            end
        end
    end
end

--- Least-squares slope of a stat's retained samples, in value units per hour.
---
--- Returns nil — deliberately, rather than 0 — when the series cannot support a
--- claim about the trend: too few samples, or samples spanning too little game
--- time.  nil means "no answer yet" and the HUD leaves the column blank; 0
--- would mean "measured, and it is flat", which is a different and possibly
--- false statement.
--- @param id string
--- @return number|nil
function R.slope(id)
    local s = _series[id]
    if not s or #s < C.RATE_MIN_SAMPLES then return nil end

    local n = #s
    local span = s[n].h - s[1].h
    if span < C.RATE_MIN_SPAN_HOURS then return nil end

    -- x is measured from the first sample rather than from world epoch: after a
    -- few in-game months getWorldAgeHours() is in the thousands, and squaring
    -- raw x values throws away float precision exactly where the fit needs it.
    local x0 = s[1].h
    local sx, sy, sxy, sxx = 0, 0, 0, 0
    for i = 1, n do
        local x = s[i].h - x0
        local y = s[i].v
        sx  = sx + x
        sy  = sy + y
        sxy = sxy + x * y
        sxx = sxx + x * x
    end

    local denom = n * sxx - sx * sx
    if denom == 0 then return nil end
    return (n * sxy - sx * sy) / denom
end

--- Hours until `value`, moving at `rate`, reaches whichever bound it is headed
--- for.  Returns hours and the bound reached, or nil when there is no useful
--- answer: no rate, a rate too small to mean anything, an already-reached
--- bound, or an arrival so far out that printing it would be noise.
--- @param value number
--- @param rate  number|nil  units per hour
--- @param lo    number
--- @param hi    number
--- @return number|nil hours, number|nil bound
function R.eta(value, rate, lo, hi)
    if type(rate) ~= "number" or type(value) ~= "number" then return nil end
    if lo == nil or hi == nil or hi <= lo then return nil end

    -- Scale-free flatness test: RATE_EPSILON is expressed in percent-of-range
    -- per hour, so one threshold governs hunger (range 0..1) and panic (range
    -- 0..100) identically instead of needing a per-stat epsilon.
    local pctPerHour = (rate / (hi - lo)) * 100
    if math.abs(pctPerHour) < C.RATE_EPSILON then return nil end

    local bound = (rate > 0) and hi or lo
    local hours = (bound - value) / rate
    if hours <= 0 then return nil end
    if hours > C.ETA_MAX_HOURS then return nil end
    return hours, bound
end

--- How many samples are retained for a stat.  Used by the tests and by the
--- HUD's "warming up" state; not otherwise interesting.
--- @return number
function R.sampleCount(id)
    local s = _series[id]
    return s and #s or 0
end
