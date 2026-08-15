-- VitalsReadout_HUD.lua
-- The on-screen panel.  Deliberately the dumbest file in the mod: it walks the
-- row array VitalsReadout_Format produced and calls drawText once per row.  It
-- decides nothing about content, formats no numbers, and reads no stats.
--
-- ── Draw-call signatures (the classic PZ footgun) ──────────────────────────
-- ISUIElement's two drawing families take their alpha at OPPOSITE ends:
--     drawText(str, x, y, r, g, b, a, font)   -- alpha LAST
--     drawRect(x, y, w, h, a, r, g, b)        -- alpha FIRST
-- Verified at client/ISUI/ISUIElement.lua:1293 and :1191 respectively.  Getting
-- these the wrong way round produces a panel that renders but is silently the
-- wrong colour, which is a genuinely annoying thing to chase.
--
-- ── Why this is a window and no longer click-through ───────────────────────
-- Owner decision 2026-08-15: "make the menu look like the other in-game menus
-- (like autopilot)".  That look IS ISCollapsableWindow -- the vanilla title
-- bar, close button and collapse arrow every PZ window carries, and the same
-- widget AutoPilot_UI is built on.
--
-- The cost was named before the choice and accepted: **click-through is gone.**
-- The old bare ISPanel could return false from onMouseDown and let clicks fall
-- to the world, so "Lock position" meant genuinely transparent to the mouse. A
-- window captures its own rectangle by design -- that is what makes its title
-- bar draggable and its close button clickable -- so Lock now means only
-- "not draggable", and the panel eats clicks over its area like any other
-- in-game window. Do not try to reinstate click-through on top of this widget:
-- the two are the same property with opposite signs.

require "ISUI/ISCollapsableWindow"

VitalsReadout_HUD = ISCollapsableWindow:derive("VitalsReadout_HUD")
VitalsReadout_HUD.instance = nil

local C = VitalsReadout_Constants
local POS_MODDATA_KEY = "VitalsReadout_HUDPos"

local FONT = UIFont.Small

-- ── Geometry ────────────────────────────────────────────────────────────────

--- Panel height for a row count. Pure arithmetic, split out so the height can
--- be asserted without a live panel.
---
--- `titleBarH` replaced the old "+1 row for the drawn title": the version now
--- lives in the WINDOW's title bar, the way every other in-game menu shows it,
--- so the content area no longer spends a row on it. Defaults to 0 so the pure
--- tests can reason about content height alone.
--- @param rowCount number
--- @param rowH number
--- @param titleBarH number|nil
--- @return number
function VitalsReadout_HUD.heightFor(rowCount, rowH, titleBarH)
    rowH = rowH or C.ROW_H
    return (titleBarH or 0) + C.PAD * 2 + rowH * rowCount + C.HEADER_GAP
end

--- How many rows the screen can hold, title included.
---
--- Budgeted against the SCREEN HEIGHT rather than against the panel's current
--- y, deliberately: budgeting from y would be circular (y is set by
--- clampToScreen, which depends on the height, which depends on the row count).
--- Sizing to the screen means the panel is never taller than the screen, so
--- clampToScreen can always fit it wherever the player parked it, and the
--- over-tall branch becomes unreachable in practice while staying as defence.
--- @param rowH number
--- @return number|nil  nil when the screen size cannot be read, meaning no cap
function VitalsReadout_HUD.maxRowsForScreen(rowH, titleBarH)
    local ok, sh = pcall(function() return getCore():getScreenHeight() end)
    if not ok or type(sh) ~= "number" or sh <= 0 then return nil end
    rowH = rowH or C.ROW_H
    -- heightFor's arithmetic, solved for rowCount:
    --   titleBarH + PAD*2 + rowH*rows + HEADER_GAP <= sh
    local n = math.floor(
        (sh - (titleBarH or 0) - C.PAD * 2 - C.HEADER_GAP) / rowH)
    if n < 1 then return 1 end
    return n
end

--- Column geometry for a given panel width.
---
--- Pure arithmetic, split out of render() for the same reason Format is split
--- out of the HUD: "can the bar overflow the panel" should be answerable by a
--- test, not by squinting at a screenshot. The optional columns are measured
--- inward from the right edge and the bar gets the remainder, so enabling one
--- shrinks the bar instead of pushing the last column off the edge -- which is
--- what the previous fixed-offset layout did.
---
--- barW can come out zero or negative on a very narrow panel; it is clamped to
--- zero and the caller declines to draw below BAR_MIN_W, so a squeezed panel
--- loses its bars rather than drawing a smear over the labels.
--- @param width number|nil
--- @param showRates boolean|nil  defaults to the live constant
--- @param showEta boolean|nil    defaults to the live constant
--- @return table {barX, barW, valueRight, rateRight, etaLeft}
function VitalsReadout_HUD.columns(width, showRates, showEta)
    if showRates == nil then showRates = C.SHOW_RATES end
    if showEta   == nil then showEta   = C.SHOW_ETA end

    local right = (width or C.PANEL_W) - C.PAD
    local etaW  = showEta  and C.ETA_W  or 0
    local rateW = showRates and C.RATE_W or 0

    local rateRight  = right - etaW
    local valueRight = rateRight - rateW
    local barX = C.PAD + C.LABEL_W
    local barW = valueRight - C.VALUE_W - C.BAR_GAP - barX
    if barW < 0 then barW = 0 end

    return {
        barX       = barX,
        barW       = barW,
        valueRight = valueRight,
        rateRight  = rateRight,
        etaLeft    = rateRight + 4,
    }
end

--- The panel's title, carrying the version of the code actually loaded.  The
--- alternative — trusting the mod list — answers "which version is installed",
--- which is a different question from "which version is running" the moment a
--- deploy half-completes.
--- @param version string|nil
--- @return string
function VitalsReadout_HUD.formatTitle(version)
    if type(version) ~= "string" or version == "" then
        return "Vitals Readout"
    end
    return "Vitals Readout  v" .. version
end

-- ── Construction ────────────────────────────────────────────────────────────

function VitalsReadout_HUD:new(x, y)
    local o = ISCollapsableWindow:new(x, y, C.PANEL_W, 200)
    setmetatable(o, self)
    self.__index = self
    o:setResizable(false)
    o.background = true
    o.backgroundColor = { r = 0, g = 0, b = 0, a = C.BG_ALPHA }
    o.borderColor = { r = 0.4, g = 0.4, b = 0.45, a = 0.8 }
    o.moveWithMouse = not C.LOCKED
    o.rowH = C.ROW_H
    -- The version lives in the title bar now, the way every other in-game menu
    -- reports itself, instead of costing a content row.
    o.title = VitalsReadout_HUD.formatTitle(C.VERSION)
    return o
end

function VitalsReadout_HUD:createChildren()
    ISCollapsableWindow.createChildren(self)
    -- Row height follows the player's font, not a hard-coded pixel count: PZ's
    -- UI scaling option changes the Small font's height, and a fixed 16 would
    -- overlap rows at 1.5x and leave gaps at 0.75x.
    local ok, h = pcall(function()
        return getTextManager():getFontHeight(FONT)
    end)
    if ok and type(h) == "number" and h > 0 then
        self.rowH = h + 2
    end
    self:applyLock(C.LOCKED)
end

--- Pull the panel fully back on screen.
---
--- The panel's height is not fixed: it grows as sections are enabled and as
--- body parts get wounded, and it grows DOWNWARD from a position the player
--- chose when it was shorter.  Parked near the bottom of the screen — which is
--- where a HUD naturally ends up — a character picking up two injuries pushes
--- the Injuries block straight off the bottom edge, and the rows the player
--- most wanted to see are the ones that vanish.
---
--- Called after every height change rather than only on open, because the
--- height change IS the event that pushes it off.
function VitalsReadout_HUD:clampToScreen()
    local ok, sw, sh = pcall(function()
        return getCore():getScreenWidth(), getCore():getScreenHeight()
    end)
    if not ok or type(sw) ~= "number" or type(sh) ~= "number" then return end

    local w, h = self:getWidth() or 0, self:getHeight() or 0
    local x, y = self:getX() or 0, self:getY() or 0
    local nx, ny = x, y

    if x + w > sw then nx = sw - w end
    if y + h > sh then ny = sh - h end
    -- Clamp the top-left corner last: on a panel taller than the screen the
    -- two rules above would push it up past y=0, hiding the title and the
    -- first section, which is worse than losing the tail.
    if nx < 0 then nx = 0 end
    if ny < 0 then ny = 0 end

    if nx ~= x then self:setX(nx) end
    if ny ~= y then self:setY(ny) end
end

-- Dragging has to clamp too, not just growing.
--
-- The first version of clampToScreen was only called after a height change,
-- which covered the panel growing off the bottom but not the player dragging it
-- there -- and dragging it to a corner is the normal thing to do with a HUD.
-- ISPanel does the move in onMouseMove/onMouseMoveOutside by writing x/y
-- directly, so the clamp goes immediately after the super call: the panel
-- follows the mouse right up to the edge and then stops, instead of being
-- draggable into a position no code will ever recover it from.

function VitalsReadout_HUD:onMouseMove(dx, dy)
    ISCollapsableWindow.onMouseMove(self, dx, dy)
    if self.moving then self:clampToScreen() end
end

function VitalsReadout_HUD:onMouseMoveOutside(dx, dy)
    ISCollapsableWindow.onMouseMoveOutside(self, dx, dy)
    if self.moving then self:clampToScreen() end
end

--- Apply the lock state.
---
--- Lock now means ONLY "not draggable". It used to also mean click-through --
--- a bare ISPanel can decline mouse events and let clicks reach the world --
--- but a window captures its own rectangle by design, which is precisely what
--- makes its title bar draggable and its close button clickable. That trade
--- was named and accepted when the window look was chosen; see the header.
function VitalsReadout_HUD:applyLock(locked)
    self.moveWithMouse = not locked
end

-- ── Rendering ───────────────────────────────────────────────────────────────

function VitalsReadout_HUD:render()
    ISCollapsableWindow.render(self)

    self.backgroundColor.a = C.BG_ALPHA

    local rowH = self.rowH or C.ROW_H
    local titleBarH = self:titleBarHeight()
    local x = C.PAD
    -- Content starts below the window's own title bar. The version is drawn
    -- there by the widget, so no content row is spent on it any more.
    local y = titleBarH + C.PAD

    -- The snapshot is taken by Main on its sampling interval, not here: render
    -- runs per frame and re-reading two dozen Java accessors 60 times a second
    -- to redraw numbers that move once a game minute would be pure waste.
    local snapshot = VitalsReadout_Main and VitalsReadout_Main.getSnapshot()
    local rows = VitalsReadout_Format.buildModel(snapshot, {
        groups    = C.GROUP_VISIBLE,
        hideZeros = C.HIDE_ZEROS,
        showRates = C.SHOW_RATES,
        showEta   = C.SHOW_ETA,
        maxRows   = VitalsReadout_HUD.maxRowsForScreen(rowH, titleBarH),
    })

    local wantH = VitalsReadout_HUD.heightFor(#rows, rowH, titleBarH)
    if math.abs((self:getHeight() or 0) - wantH) > 1 then
        self:setHeight(wantH)
        self:clampToScreen()
    end

    -- Columns, measured inward from the right edge.  Whatever is left between
    -- the label and the value column is the bar; turning the ETA on narrows
    -- the bar rather than pushing anything off the panel.
    local cols = VitalsReadout_HUD.columns(self:getWidth() or C.PANEL_W)

    for _, row in ipairs(rows) do
        if row.kind == "header" then
            self:drawText(row.label, x, y,
                C.COLOR_HEADER.r, C.COLOR_HEADER.g, C.COLOR_HEADER.b, 1, FONT)
        elseif row.kind == "sub" then
            self:drawText("   " .. row.label, x, y,
                C.COLOR_DIM.r, C.COLOR_DIM.g, C.COLOR_DIM.b, 1, FONT)
        elseif row.kind == "note" then
            self:drawText(row.label, x, y,
                C.COLOR_DIM.r, C.COLOR_DIM.g, C.COLOR_DIM.b, 1, FONT)
        else
            -- Bar first, so the value text can never end up underneath it.
            -- NOTE the argument order: drawRect takes alpha FIRST, drawText
            -- takes it LAST.  See the header comment.
            if C.SHOW_BARS and row.fill and cols.barW >= C.BAR_MIN_W then
                local bh = rowH - C.BAR_INSET * 2
                self:drawRect(cols.barX, y + C.BAR_INSET, cols.barW, bh,
                    0.30, 0.16, 0.18, 0.22)
                local fw = math.floor(cols.barW * row.fill)
                if fw > 0 then
                    -- A row with no judgement is drawn RECESSIVE: dimmer
                    -- colour, lower alpha.  Found by looking at the running
                    -- game -- the neutral rows were using the label colour,
                    -- which is chosen for text on a dark background and is
                    -- therefore the brightest fill in the panel.  "We have no
                    -- opinion" was shouting louder than "this is bad", and no
                    -- test can see that.
                    local a, br, bg, bb = 0.85, row.r or 1, row.g or 1, row.b or 1
                    if row.neutral then
                        a, br, bg, bb = C.BAR_NEUTRAL_ALPHA,
                            C.COLOR_DIM.r, C.COLOR_DIM.g, C.COLOR_DIM.b
                    end
                    self:drawRect(cols.barX, y + C.BAR_INSET, fw, bh, a, br, bg, bb)
                end
            end

            self:drawText(row.label, x, y,
                C.COLOR_LABEL.r, C.COLOR_LABEL.g, C.COLOR_LABEL.b, 1, FONT)
            self:drawTextRight(row.value, cols.valueRight, y,
                row.r or 1, row.g or 1, row.b or 1, 1, FONT)
            if row.rate then
                self:drawTextRight(row.rate, cols.rateRight, y,
                    C.COLOR_DIM.r, C.COLOR_DIM.g, C.COLOR_DIM.b, 1, FONT)
            end
            if row.eta then
                self:drawText(row.eta, cols.etaLeft, y,
                    C.COLOR_DIM.r, C.COLOR_DIM.g, C.COLOR_DIM.b, 1, FONT)
            end
        end
        y = y + rowH
    end
end

-- ── Position persistence ────────────────────────────────────────────────────
-- Stored per character in ModData rather than in the options file, because a
-- position that is right on one screen is wrong on another and the options file
-- is shared across characters.

local function _savePosition(panel)
    pcall(function()
        local player = VitalsReadout_Data.player()
        if not player then return end
        player:getModData()[POS_MODDATA_KEY] = {
            x = panel:getX(), y = panel:getY(),
        }
    end)
end

local function _loadPosition(panel)
    pcall(function()
        local player = VitalsReadout_Data.player()
        if not player then return end
        local pos = player:getModData()[POS_MODDATA_KEY]
        if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
            panel:setX(pos.x)
            panel:setY(pos.y)
        end
    end)
end

-- ── Lifecycle ───────────────────────────────────────────────────────────────

--- Also the target of the window's own close (X) button: ISCollapsableWindow
--- wires it to `self:close()` (ISCollapsableWindow.lua:55), so the button gets
--- position-saving for free rather than needing its own handler.
function VitalsReadout_HUD:close()
    _savePosition(self)
    self:setVisible(false)
    self:removeFromUIManager()
    VitalsReadout_HUD.instance = nil
end

--- Show the panel if hidden, hide it if shown.
function VitalsReadout_HUD.toggle()
    if VitalsReadout_HUD.instance then
        VitalsReadout_HUD.instance:close()
        return false
    end
    VitalsReadout_HUD.open()
    return true
end

--- Where a panel with no saved position starts: the bottom-right corner.
---
--- Not the top-left it used to use.  Bottom-right is where a status HUD belongs
--- and where this one gets dragged anyway; the exact y is a rough guess at the
--- panel's eventual height, and the first height change clamps it flush.
--- @return number x, number y
function VitalsReadout_HUD.defaultPosition()
    local ok, sw, sh = pcall(function()
        return getCore():getScreenWidth(), getCore():getScreenHeight()
    end)
    if not ok or type(sw) ~= "number" or type(sh) ~= "number" then
        return 60, 120
    end
    return math.max(0, sw - C.PANEL_W - 16), math.max(0, sh - 320)
end

function VitalsReadout_HUD.open()
    if VitalsReadout_HUD.instance then return VitalsReadout_HUD.instance end
    local panel = VitalsReadout_HUD:new(VitalsReadout_HUD.defaultPosition())
    panel:initialise()
    panel:addToUIManager()
    _loadPosition(panel)
    -- A position saved on a bigger monitor, or before the player enabled three
    -- more sections, can be entirely off this screen.
    panel:clampToScreen()
    panel:applyLock(C.LOCKED)
    VitalsReadout_HUD.instance = panel
    return panel
end

function VitalsReadout_HUD.isOpen()
    return VitalsReadout_HUD.instance ~= nil
end

--- Push a changed lock setting into a live panel.  Called by Options on save.
function VitalsReadout_HUD.refreshLock()
    if VitalsReadout_HUD.instance then
        VitalsReadout_HUD.instance:applyLock(C.LOCKED)
    end
end
