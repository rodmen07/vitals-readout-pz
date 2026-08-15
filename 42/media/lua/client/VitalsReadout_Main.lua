-- VitalsReadout_Main.lua
-- Lifecycle: sampling loop, keybind, and the snapshot cache the HUD renders.
--
-- The mod is entirely read-only.  Nothing here calls a setter, queues a timed
-- action, or sends a command to a server — it reads the character and draws
-- numbers.  That is worth stating plainly because it is what makes the mod safe
-- to leave on: there is no code path by which a display bug can alter a save.
--
-- ── Sampling cadence ───────────────────────────────────────────────────────
-- OnTick fires once per rendered frame.  The snapshot is taken every
-- SAMPLE_EVERY_TICKS frames and cached; the HUD's per-frame render reads the
-- cache.  Two dozen Java accessors at 60 Hz to redraw numbers that move once a
-- game minute would be waste with no upside, and the cache is what keeps the
-- panel's cost independent of how many stats are enabled.

VitalsReadout_Main = {}
local M = VitalsReadout_Main
local C = VitalsReadout_Constants

local _ticks = 0
local _snapshot = nil
local _started = false

--- The most recent snapshot, or nil before the first sample.
--- The HUD tolerates nil (Format renders a "no data" note), so there is no
--- ordering requirement between the first render and the first sample.
function M.getSnapshot()
    return _snapshot
end

--- Take a snapshot now and feed the rate buffers.  Exposed so the options page
--- can force a refresh after a save changes which groups are visible.
function M.sample()
    local player = VitalsReadout_Data.player()
    if not player then return end
    local snap = VitalsReadout_Data.snapshot(player)
    _snapshot = snap
    VitalsReadout_Rates.pushSnapshot(snap)
end

-- ── Tick ────────────────────────────────────────────────────────────────────

local function onTick()
    -- Options are applied from the tick rather than at file load because
    -- PZAPI.ModOptions is not reliably present when mod files run; see the long
    -- note in VitalsReadout_Options.  applyOnce is a no-op after the first call.
    if VitalsReadout_Options and VitalsReadout_Options.applyOnce then
        pcall(VitalsReadout_Options.applyOnce)
    end

    _ticks = _ticks + 1
    if _ticks < C.SAMPLE_EVERY_TICKS then return end
    _ticks = 0

    pcall(M.sample)
end

-- ── Keybind ─────────────────────────────────────────────────────────────────

--- Resolve the configured toggle key, falling back to F7.
---
--- F7 is the default because this machine's other B42 mod (AutoPilot) already
--- owns F10 and F11, and a fresh install that silently fights an existing
--- keybind is a bad first impression.
local function _toggleKey()
    local fallback = 0
    pcall(function() fallback = Keyboard.KEY_F7 end)
    if VitalsReadout_Options and VitalsReadout_Options.getKey then
        local ok, k = pcall(VitalsReadout_Options.getKey, "toggleKey", fallback)
        if ok and type(k) == "number" and k ~= 0 then return k end
    end
    return fallback
end

local function onKeyPressed(key)
    if key == _toggleKey() then
        VitalsReadout_HUD.toggle()
    end
end

-- ── Session boundaries ──────────────────────────────────────────────────────

local function onGameStart()
    if _started then return end
    _started = true
    VitalsReadout_Rates.reset()
    pcall(M.sample)
    if C.SHOW_ON_START ~= 0 then
        pcall(VitalsReadout_HUD.open)
    end
end

--- A new character means the retained slopes describe someone else.  Keeping
--- them would show the dead character's hunger curve on the new one's HUD for a
--- full game hour, which is a subtly wrong answer rather than a missing one.
local function onCreatePlayer()
    VitalsReadout_Rates.reset()
    _snapshot = nil
    pcall(M.sample)
end

local function onPlayerDeath()
    VitalsReadout_Rates.reset()
    _snapshot = nil
end

-- Events.X is checked for existence before .Add: not every event is present in
-- every load path (a mod loaded into an already-running game during an MP
-- connect misses some entirely), and indexing an absent event throws, which
-- would abort this file's load and take the whole mod with it.
if Events then
    if Events.OnTick and Events.OnTick.Add then
        Events.OnTick.Add(onTick)
    end
    if Events.OnKeyPressed and Events.OnKeyPressed.Add then
        Events.OnKeyPressed.Add(onKeyPressed)
    end
    if Events.OnGameStart and Events.OnGameStart.Add then
        Events.OnGameStart.Add(onGameStart)
    end
    if Events.OnCreatePlayer and Events.OnCreatePlayer.Add then
        Events.OnCreatePlayer.Add(onCreatePlayer)
    end
    if Events.OnPlayerDeath and Events.OnPlayerDeath.Add then
        Events.OnPlayerDeath.Add(onPlayerDeath)
    end
end
