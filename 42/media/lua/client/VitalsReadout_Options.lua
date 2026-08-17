-- VitalsReadout_Options.lua
-- The in-game settings page (Options > Mods > Vitals Readout), built on
-- 42.20.2's PZAPI.ModOptions.
--
-- ── The verified API, read out of the install ──────────────────────────────
-- client/PZAPI/ModOptions.lua defines these on the object create() returns:
--     :addTitle(name)
--     :addDescription(text)
--     :addSeparator()
--     :addTickBox(id, name, value, tooltip)        -- value/getValue: BOOLEAN
--     :addSlider(id, name, min, max, step, value, tooltip)   -- number
--     :addComboBox(id, name, tooltip)              -- items are NOT an argument
--     :addTextEntry(id, name, value, tooltip)
--     :addColorPicker(id, name, r, g, b, a, tooltip)
--     :addKeyBind(id, name, key, tooltip)
--     :addButton(id, name, tooltip, fn, target, ...)
--     :getOption(id) -> option ; option:getValue() / option:setValue(v)
-- and on the module: PZAPI.ModOptions:create/getOptions/save/load.
--
-- The combo box is worth spelling out because its shape is not guessable and
-- getting it wrong fails SILENTLY.  The third parameter is a TOOLTIP, not an
-- items array; items are added afterwards through a method on the returned
-- option, and getValue() yields the selected INDEX, not the text:
--     local cb = o:addComboBox("id", "Label", "tooltip")
--     cb:addItem("First", true)   -- second arg selects it
--     cb:addItem("Second")
-- Passing an array as the third argument type-checks fine, throws nothing, and
-- renders an empty dropdown — which is exactly the failure mode to expect if a
-- combo box ever shows up blank here.
--
-- ── Why registration retries ───────────────────────────────────────────────
-- PZAPI.ModOptions is vanilla client Lua, but it is NOT reliably loaded before
-- mod files run on a real 42.20.2 client.  Registering as a bare file-load side
-- effect therefore works on some launches and silently does nothing on others,
-- leaving every option on its compiled-in default with no page in the menus and
-- no error anywhere.  Registration below is idempotent and retries on events
-- until it succeeds, and isRegistered() reports the outcome so the failure is
-- observable instead of invisible.

VitalsReadout_Options = {}
local O = VitalsReadout_Options
local C = VitalsReadout_Constants

local _opts = nil
local _registered = false
local _appliedOnce = false
local _ticks = 0
local RETRY_TICKS = 200

-- ── Control definitions ─────────────────────────────────────────────────────

-- Boolean controls whose value lands directly in a VitalsReadout_Constants key.
local TICKS_DEF = {
    { id = "locked",    key = "LOCKED",
      name = "Lock position (also lets clicks pass through the panel)" },
    { id = "hideZeros", key = "HIDE_ZEROS",
      name = "Hide healthy zeros (pain, poison, fever... when at 0)" },
    { id = "showBars",  key = "SHOW_BARS",
      name = "Show a bar behind each value" },
    { id = "showRates", key = "SHOW_RATES",
      name = "Show rate of change per game hour" },
    -- Off by default: this and the bar compete for the same middle space, so
    -- turning it on visibly narrows the bars.  The label says so rather than
    -- leaving the player to wonder why their bars shrank.
    { id = "showEta",   key = "SHOW_ETA",
      name = "Show time until a stat hits its limit (narrows the bars)" },
}

-- Numeric controls.  `scale` converts the slider's integer to the constant's
-- real unit, so the slider can stay on whole numbers (which is the only thing
-- it renders nicely) while the constant keeps its natural scale.
--
-- NO LABEL ON THIS PAGE MAY CONTAIN A BARE `%`.  Vanilla's mod options panel
-- runs every option name through Translator.getText, which passes it to Java's
-- String.format, so a label reading "Background opacity (%)" makes the engine
-- try to parse `%)` as a format conversion and throw
-- UnknownFormatConversionException. Confirmed in this install's console.txt:
-- the exception count went from 12 to 13 the first time this page was loaded
-- with a "(%)" label, and back to 12 with it removed. It is caught and logged
-- rather than fatal, which is why it is easy to ship -- the page still renders,
-- it just quietly spams a Java stack trace per load.
-- (The other 12 are auto_pilot's six "(%)" labels; same bug, same fix.)
-- Say "0-100" or "percent"; never "%".
local SLIDERS_DEF = {
    { id = "bgAlpha",    key = "BG_ALPHA",
      name = "Background opacity (0-100)",
      min = 0, max = 100, step = 5, scale = 0.01 },
    { id = "panelWidth", key = "PANEL_W",
      name = "Panel width (pixels)",
      min = 240, max = 640, step = 20 },
    { id = "sampleTicks", key = "SAMPLE_EVERY_TICKS",
      name = "Sample every N frames (lower = more responsive, more work)",
      min = 5, max = 120, step = 5 },
    { id = "rateWindow", key = "RATE_WINDOW_HOURS",
      name = "Rate averaging window (quarter game hours)",
      min = 1, max = 16, step = 1, scale = 0.25 },
}

--- Section tickboxes: one per declared group, plus the two GENERATED blocks
--- (moodles, then injuries — the order the panel draws them).  Built from
--- C.GROUPS so a group added to Constants gets its toggle for free.
---
--- The generated blocks must be listed HERE BY HAND, and forgetting one is a
--- real shipped bug, not a hypothetical: from 2026-08-15 to 2026-08-17 the
--- moodle block — by then the largest possible block in the panel, 26 types —
--- was the only rendered block with no toggle, while this page's own
--- description promised "Which blocks the panel draws."  The visibility
--- plumbing existed end to end (C.GROUP_VISIBLE.moodles, Format's group
--- check); only the tickbox was missing.  tests/loadcheck.lua now holds this
--- list equal to C.GROUP_VISIBLE in both directions, so the next generated
--- block fails the gate instead of silently shipping untoggleable.
local function _sectionDefs()
    local out = {}
    for _, g in ipairs(C.GROUPS) do
        out[#out + 1] = { id = "sec_" .. g.id, group = g.id, name = g.title }
    end
    out[#out + 1] = {
        id = "sec_" .. C.MOODLE_GROUP_ID,
        group = C.MOODLE_GROUP_ID,
        name = C.MOODLE_GROUP_TITLE,
    }
    out[#out + 1] = {
        id = "sec_" .. C.INJURY_GROUP_ID,
        group = C.INJURY_GROUP_ID,
        name = C.INJURY_GROUP_TITLE,
    }
    return out
end

-- ── Applying saved values ───────────────────────────────────────────────────

--- Copy every saved option value into VitalsReadout_Constants.
---
--- Every constant written here is re-read at its point of use rather than
--- cached at load, so saving the options screen retunes the running HUD on the
--- next frame with no reload: opacity, width, which sections show, and the
--- sampling cadence all take effect immediately.
function O.applyToConstants()
    if not _opts then return end
    pcall(function()
        for _, d in ipairs(TICKS_DEF) do
            local opt = _opts:getOption(d.id)
            if opt then
                local v = opt:getValue()
                if type(v) == "boolean" then C[d.key] = v end
            end
        end

        for _, d in ipairs(SLIDERS_DEF) do
            local opt = _opts:getOption(d.id)
            if opt then
                local v = tonumber(opt:getValue())
                if v then C[d.key] = d.scale and (v * d.scale) or v end
            end
        end

        for _, d in ipairs(_sectionDefs()) do
            local opt = _opts:getOption(d.id)
            if opt then
                local v = opt:getValue()
                if type(v) == "boolean" then C.GROUP_VISIBLE[d.group] = v end
            end
        end

        local start = _opts:getOption("showOnStart")
        if start then
            local v = start:getValue()
            if type(v) == "boolean" then C.SHOW_ON_START = v and 1 or 0 end
        end
    end)

    -- A live panel has to be told: lock state changes its mouse behaviour, and
    -- width is read at construction rather than per frame.
    pcall(function()
        if VitalsReadout_HUD and VitalsReadout_HUD.refreshLock then
            VitalsReadout_HUD.refreshLock()
        end
        if VitalsReadout_HUD and VitalsReadout_HUD.instance then
            VitalsReadout_HUD.instance:setWidth(C.PANEL_W)
            -- Widening can push the right edge off screen just as growing
            -- pushes the bottom edge off.
            VitalsReadout_HUD.instance:clampToScreen()
        end
    end)
end

--- Once-per-session apply, called from Main's tick.
function O.applyOnce()
    if _appliedOnce or not _registered then return end
    _appliedOnce = true
    O.applyToConstants()
end

--- A rebindable key's current value, or `default` when there is no page.
function O.getKey(id, default)
    if not _opts then return default end
    local ok, v = pcall(function() return _opts:getOption(id):getValue() end)
    v = ok and tonumber(v) or nil
    return v or default
end

--- Did the settings page actually come into existence?  False means every
--- option is on its compiled-in default and there is no entry in the menus.
function O.isRegistered()
    return _registered
end

-- ── Page construction ───────────────────────────────────────────────────────

local function _buildPage()
    local o = PZAPI.ModOptions:create("VitalsReadout", "Vitals Readout")

    o:addTitle("Display")
    o:addTickBox("showOnStart", "Show HUD when the game starts",
        C.SHOW_ON_START ~= 0)
    for _, d in ipairs(TICKS_DEF) do
        o:addTickBox(d.id, d.name, C[d.key] and true or false)
    end
    for _, d in ipairs(SLIDERS_DEF) do
        local cur = C[d.key] or d.min
        if d.scale then cur = cur / d.scale end
        o:addSlider(d.id, d.name, d.min, d.max, d.step, cur)
    end

    o:addTitle("Sections")
    o:addDescription("Which blocks the panel draws. Turn off what you don't read;"
        .. " the panel shrinks to fit.")
    for _, d in ipairs(_sectionDefs()) do
        local cur = C.GROUP_VISIBLE[d.group]
        if cur == nil then cur = true end
        o:addTickBox(d.id, d.name, cur and true or false)
    end

    o:addTitle("Keys")
    o:addKeyBind("toggleKey", "Show / hide the panel", Keyboard.KEY_F7)

    function o:apply()
        VitalsReadout_Options.applyToConstants()
    end

    _opts = o

    -- Re-read the saved file after registering: when the mod is (re)loaded into
    -- an already-running game the page is rebuilt from defaults, and without
    -- this the player's saved values are silently replaced by them.
    if type(PZAPI.ModOptions.load) == "function" then
        pcall(function() PZAPI.ModOptions:load() end)
    end
end

--- Register the page if PZAPI is up.  Idempotent: safe to call every tick.
---
--- Availability is TYPE-CHECKED rather than probed with pcall, because pcall
--- does not stop PZ logging a Java exception — a "harmless" failed probe still
--- writes a stack trace into console.txt every frame until it succeeds.
local function _register()
    if _registered then return true end
    if not (PZAPI and PZAPI.ModOptions
            and type(PZAPI.ModOptions.create) == "function") then
        return false
    end
    -- A Lua error escaping here would abort this file's load, and PZ loads mod
    -- files alphabetically: everything after VitalsReadout_Options would never
    -- load either. Contained deliberately.
    local ok = pcall(_buildPage)
    if ok and _opts then _registered = true end
    return _registered
end

_register()

if not _registered and Events then
    if Events.OnMainMenuEnter and Events.OnMainMenuEnter.Add then
        Events.OnMainMenuEnter.Add(function() _register() end)
    end
    if Events.OnGameStart and Events.OnGameStart.Add then
        Events.OnGameStart.Add(function() _register() end)
    end
    -- OnTick covers what the two above cannot: a mod loaded into an already
    -- running game, where the main menu is long gone and never fires again.
    if Events.OnTick and Events.OnTick.Add then
        Events.OnTick.Add(function()
            if _registered then return end
            _ticks = _ticks + 1
            if _register() then return end
            if _ticks == RETRY_TICKS then
                -- One line, once, into a file the player can actually find.
                pcall(function()
                    if type(getFileWriter) ~= "function" then return end
                    local w = getFileWriter("vitals_readout.log", true, true)
                    if not w then return end
                    w:write("VitalsReadout: PZAPI.ModOptions never became"
                        .. " available; the settings page did NOT register."
                        .. " All options are on compiled-in defaults.\n")
                    w:close()
                end)
            end
        end)
    end
end
