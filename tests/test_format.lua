-- tests/test_format.lua
-- Everything the player actually reads: the numbers, the colours, and which
-- rows exist at all.

return function(H)
    local describe, it = H.describe, H.it
    local assertEquals, assertNear = H.assertEquals, H.assertNear
    local assertNil, assertTrue = H.assertNil, H.assertTrue
    local F = VitalsReadout_Format
    local C = VitalsReadout_Constants

    describe("Format.pct", function()
        it("maps a value onto its range", function()
            assertNear(F.pct(0.5, 0, 1), 50)
            assertNear(F.pct(50, 0, 100), 50)
        end)

        it("handles a range that is not zero-based", function()
            -- Fitness runs -1..1, so 0 is the midpoint, not the floor.
            assertNear(F.pct(0, -1, 1), 50)
            assertNear(F.pct(-1, -1, 1), 0)
        end)

        it("clamps values the engine reports outside its own range", function()
            assertNear(F.pct(1.5, 0, 1), 100)
            assertNear(F.pct(-0.5, 0, 1), 0)
        end)

        it("is nil for a degenerate or missing range", function()
            assertNil(F.pct(0.5, 1, 1))
            assertNil(F.pct(0.5, nil, nil))
            assertNil(F.pct(nil, 0, 1))
        end)
    end)

    describe("Format.badness", function()
        it("treats high as bad by default", function()
            assertNear(F.badness({}, 1, 0, 1), 1)
            assertNear(F.badness({}, 0, 0, 1), 0)
        end)

        it("inverts for stats where high is healthy", function()
            local def = { goodHigh = true }
            assertNear(F.badness(def, 1, 0, 1), 0)
            assertNear(F.badness(def, 0, 0, 1), 1)
        end)

        it("returns nil for a neutral def, whatever the value", function()
            -- nil means "no opinion", which F.color renders as the plain label
            -- colour. Distinct from a missing range, which is also nil but for
            -- a different reason -- both correctly produce no colour claim.
            local def = { neutral = true }
            assertNil(F.badness(def, -31, -500, 1000))
            assertNil(F.badness(def, 900, -500, 1000))
            assertNil(F.badness(def, 0, -500, 1000))
        end)

        it("has no goodMid mechanism at all", function()
            -- Removed with its only user. goodMid scored badness as distance
            -- from the midpoint of the range, which declared 80 kg healthy on
            -- the authority of a debug slider's bounds. An unknown key must
            -- fall through to the default reading rather than be honoured.
            assertNear(F.badness({ goodMid = true }, 80, 30, 130), 0.5,
                1e-9, "goodMid is ignored, not interpreted")
        end)
    end)

    describe("Format.fill", function()
        it("is the raw position in range, 0..1", function()
            assertNear(F.fill(0.5, 0, 1), 0.5)
            assertNear(F.fill(25, 0, 100), 0.25)
            assertNear(F.fill(0, -1, 1), 0.5)
        end)

        it("ignores goodHigh -- length is 'how much', colour is 'good or bad'",
            function()
                -- Endurance at 76% must draw a bar three quarters FULL and
                -- green. Deriving fill from badness instead would draw it a
                -- quarter full, reading as nearly empty for a nearly-full stat.
                local def = { goodHigh = true }
                assertNear(F.fill(0.76, 0, 1), 0.76)
                assertNear(F.badness(def, 0.76, 0, 1), 0.24)
            end)

        it("is nil without a usable range, so no bar is drawn", function()
            assertNil(F.fill(0.5, 1, 1))
            assertNil(F.fill(0.5, nil, nil))
        end)
    end)

    describe("Format.color", function()
        it("runs good -> warn -> bad across the badness scale", function()
            local r, g, b = F.color(0)
            assertNear(r, C.COLOR_GOOD.r); assertNear(g, C.COLOR_GOOD.g)
            assertNear(b, C.COLOR_GOOD.b)

            r, g, b = F.color(0.5)
            assertNear(r, C.COLOR_WARN.r); assertNear(g, C.COLOR_WARN.g)
            assertNear(b, C.COLOR_WARN.b)

            r, g, b = F.color(1)
            assertNear(r, C.COLOR_BAD.r); assertNear(g, C.COLOR_BAD.g)
            assertNear(b, C.COLOR_BAD.b)
        end)

        it("falls back to the neutral label colour for a missing badness",
            function()
                local r = F.color(nil)
                assertNear(r, C.COLOR_LABEL.r)
            end)
    end)

    describe("Format.formatValue", function()
        it("prints percentage stats to one decimal", function()
            assertEquals(F.formatValue({ fmt = "pct" }, 0.421, 0, 1), "42.1%")
        end)

        it("prints raw stats with their declared decimals and suffix", function()
            assertEquals(
                F.formatValue({ fmt = "num", dec = 1, suffix = " kg" }, 82.4),
                "82.4 kg")
            assertEquals(F.formatValue({ fmt = "num", dec = 0 }, 1842), "1842")
        end)

        it("says so when there is no value", function()
            assertEquals(F.formatValue({ fmt = "pct" }, nil, 0, 1), "--")
        end)
    end)

    describe("Format.formatRate", function()
        it("reports percentage stats as points of range per game hour",
            function()
                -- 0.062/h on a 0..1 stat is 6.2 points of the bar per hour.
                assertEquals(F.formatRate({ fmt = "pct" }, 0.062, 0, 1),
                    "+6.2%/h")
            end)

        it("reports raw stats in their own units", function()
            assertEquals(F.formatRate({ fmt = "num", dec = 0 }, -74), "-74/h")
        end)

        it("stays silent rather than printing a flat trend", function()
            assertNil(F.formatRate({ fmt = "pct" }, 0.0001, 0, 1))
            -- Would round to "+0/h", which claims a measurement it does not have.
            assertNil(F.formatRate({ fmt = "num", dec = 0 }, 0.2))
            assertNil(F.formatRate({ fmt = "pct" }, nil, 0, 1))
        end)
    end)

    describe("Format.formatEta", function()
        it("names the bound it is heading for", function()
            assertEquals(F.formatEta(9.3, 1, 0), "max in 9.3h")
            assertEquals(F.formatEta(2.0, 0, 0), "min in 2.0h")
        end)

        it("switches to minutes under an hour", function()
            assertEquals(F.formatEta(0.5, 1, 0), "max in 30m")
        end)

        it("is nil without an ETA", function()
            assertNil(F.formatEta(nil, 1, 0))
        end)
    end)

    describe("Format.buildModel", function()
        local function snap(values, ranges, injuries)
            return {
                hours = 0,
                values = values or {},
                ranges = ranges or {},
                injuries = injuries or {},
            }
        end

        local ONLY_NEEDS = {
            needs = true, nutrition = false, condition = false,
            mind = false, environment = false, injuries = false,
        }

        it("emits a header and a row for a visible stat", function()
            local rows = F.buildModel(
                snap({ hunger = 0.5 }, { hunger = { 0, 1 } }),
                { groups = ONLY_NEEDS, rateFn = function() return nil end })
            assertEquals(#rows, 2)
            assertEquals(rows[1].kind, "header")
            assertEquals(rows[1].label, "Needs")
            assertEquals(rows[2].kind, "row")
            assertEquals(rows[2].label, "Hunger")
            assertEquals(rows[2].value, "50.0%")
        end)

        it("omits stats the snapshot has no value for", function()
            -- Only hunger is present; the other three Needs defs must not
            -- produce placeholder rows.
            local rows = F.buildModel(
                snap({ hunger = 0.5 }, { hunger = { 0, 1 } }),
                { groups = ONLY_NEEDS, rateFn = function() return nil end })
            assertEquals(#rows, 2)
        end)

        it("attaches rate and ETA columns for rate-tracked stats", function()
            local rows = F.buildModel(
                snap({ hunger = 0.5 }, { hunger = { 0, 1 } }),
                { groups = ONLY_NEEDS, rateFn = function() return 0.062 end })
            assertEquals(rows[2].rate, "+6.2%/h")
            assertEquals(rows[2].eta, "max in 8.1h")
        end)

        it("drops the rate column when rates are switched off", function()
            local rows = F.buildModel(
                snap({ hunger = 0.5 }, { hunger = { 0, 1 } }),
                { groups = ONLY_NEEDS, showRates = false, showEta = false,
                  rateFn = function() return 0.062 end })
            assertNil(rows[2].rate)
            assertNil(rows[2].eta)
        end)

        it("flags a judgement-free row so the HUD can draw it recessive",
            function()
                -- Observed in game: neutral bars drawn in the label colour were
                -- the BRIGHTEST fills in the panel, louder than the judged rows.
                -- "No opinion" shouting over "this is bad" inverts the whole
                -- colour language, and no headless check can see it.
                local groups = { needs = false, nutrition = true,
                                 condition = false, mind = false,
                                 environment = false, injuries = false }
                local rows = F.buildModel(
                    snap({ carbs = -69, calories = 1958 },
                         { carbs = { -500, 1000 }, calories = { -2200, 3700 } }),
                    { groups = groups, rateFn = function() return nil end })
                local byLabel = {}
                for _, r in ipairs(rows) do
                    if r.kind == "row" then byLabel[r.label] = r end
                end
                assertTrue(byLabel["Carbs"].neutral, "Carbs is judgement-free")
                assertNil(byLabel["Calories"].neutral,
                    "Calories IS judged, so it must not be flagged neutral")
                -- The fill is still present: length is a fact either way.
                assertTrue(byLabel["Carbs"].fill > 0)
            end)

        it("carries a bar fill for every row that has a range", function()
            local rows = F.buildModel(
                snap({ endurance = 0.765 }, { endurance = { 0, 1 } }),
                { groups = ONLY_NEEDS, rateFn = function() return nil end })
            assertNear(rows[2].fill, 0.765)
        end)

        it("gives injury rows a fill from part health", function()
            local rows = F.buildModel(
                snap(nil, nil, { { name = "Neck", health = 40, fields = {
                    { label = "bite", value = 5 } } } }),
                { groups = { needs = false, nutrition = false,
                             condition = false, mind = false,
                             environment = false },
                  rateFn = function() return nil end })
            assertNear(rows[2].fill, 0.40)
        end)

        it("colours a healthy-high stat by how LOW it is", function()
            -- Endurance at 100% is healthy, so it must be green, not red.
            local rows = F.buildModel(
                snap({ endurance = 1.0 }, { endurance = { 0, 1 } }),
                { groups = ONLY_NEEDS, rateFn = function() return nil end })
            assertNear(rows[2].r, C.COLOR_GOOD.r)
            assertNear(rows[2].g, C.COLOR_GOOD.g)
        end)

        it("hides healthy zeros when asked", function()
            local groups = {
                needs = false, nutrition = false, condition = true,
                mind = false, environment = false, injuries = false,
            }
            local s = snap({ pain = 0 }, { pain = { 0, 100 } })
            local shown = F.buildModel(s, { groups = groups, hideZeros = false,
                rateFn = function() return nil end })
            assertEquals(#shown, 2)
            assertEquals(shown[2].label, "Pain")

            local hidden = F.buildModel(s, { groups = groups, hideZeros = true,
                rateFn = function() return nil end })
            -- Every row in the only visible group was hidden, so the group's
            -- header must go too rather than heading an empty block.
            assertEquals(#hidden, 1)
            assertEquals(hidden[1].kind, "note")
        end)

        it("never hides a stat whose zero is worth reading", function()
            -- Hunger 0% is information the player asked for, not clutter, so
            -- it survives hideZeros where pain 0 does not.
            local rows = F.buildModel(
                snap({ hunger = 0 }, { hunger = { 0, 1 } }),
                { groups = ONLY_NEEDS, hideZeros = true,
                  rateFn = function() return nil end })
            assertEquals(#rows, 2)
            assertEquals(rows[2].value, "0.0%")
        end)

        it("renders a wounded body part with its detail line", function()
            local rows = F.buildModel(
                snap(nil, nil, { {
                    name = "Right Forearm", health = 78,
                    fields = { { label = "bleed", value = 42 },
                               { label = "bandage", value = 71 } },
                } }),
                { groups = { needs = false, nutrition = false,
                             condition = false, mind = false,
                             environment = false },
                  rateFn = function() return nil end })
            assertEquals(#rows, 3)
            assertEquals(rows[1].label, C.INJURY_GROUP_TITLE)
            assertEquals(rows[2].label, "Right Forearm")
            assertEquals(rows[2].value, "78 hp")
            assertEquals(rows[3].kind, "sub")
            assertEquals(rows[3].label, "bleed 42  bandage 71")
        end)

        it("budgets rows to maxRows and SAYS how many did not fit", function()
            -- A fully populated panel is 1172px on a 1080px screen, so without
            -- a budget the tail is silently lost. Silent loss reads as
            -- completeness, which is the failure this mod exists against.
            local s = snap({ hunger = 0.5, thirst = 0.5, fatigue = 0.5,
                             endurance = 0.5 },
                           { hunger = { 0, 1 }, thirst = { 0, 1 },
                             fatigue = { 0, 1 }, endurance = { 0, 1 } })
            local full = F.buildModel(s, { groups = ONLY_NEEDS,
                rateFn = function() return nil end })
            assertEquals(#full, 5, "header + four rows without a budget")

            local capped = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = 3,
                rateFn = function() return nil end })
            assertEquals(#capped, 3, "never exceeds the budget")
            assertEquals(capped[3].kind, "note")
            assertTrue(capped[3].label:find("+3 more rows"),
                "names the count that did not fit, got: " .. capped[3].label)
        end)

        it("spends one budget slot on the note, so the note is never cut",
            function()
                -- The note occupies a row. Truncating to exactly maxRows and
                -- THEN appending would overflow by one, which on a screen-sized
                -- budget means the warning itself falls off.
                local s = snap({ hunger = 0.5, thirst = 0.5 },
                               { hunger = { 0, 1 }, thirst = { 0, 1 } })
                local capped = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = 2,
                    rateFn = function() return nil end })
                assertEquals(#capped, 2)
                assertEquals(capped[#capped].kind, "note")
            end)

        it("reports at least two dropped rows -- the overflow plus the slot "
            .. "the note itself displaced", function()
            -- The singular "+1 more row" is UNREACHABLE by construction:
            -- truncation keeps maxRows-1 content rows, so the smallest
            -- possible overflow (#rows = maxRows + 1) already drops two --
            -- the row that did not fit and the row the note displaced.
            -- Format therefore carries no singular branch (a branch for a
            -- string that cannot print is a small standing lie), and this
            -- test pins the minimum at the tightest overflow there is.
            -- (Its predecessor was named "singularises a single dropped row"
            -- and, unavoidably, never exercised that.)
            local s = snap({ hunger = 0.5, thirst = 0.5, fatigue = 0.5 },
                           { hunger = { 0, 1 }, thirst = { 0, 1 },
                             fatigue = { 0, 1 } })
            local full = F.buildModel(s, { groups = ONLY_NEEDS,
                rateFn = function() return nil end })
            assertEquals(#full, 4, "header + three rows unbudgeted")
            local capped = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = 3,
                rateFn = function() return nil end })
            assertEquals(#capped, 3, "never exceeds the budget")
            assertTrue(capped[3].label:find("+2 more rows", 1, true),
                "the smallest overflow already drops TWO rows, got: "
                .. capped[3].label)
        end)

        it("keeps the mod's own note strings ASCII-only", function()
            -- The unproven-glyph doctrine: the moodle separator is an ASCII
            -- hyphen and the temperature suffix is " C" because nothing has
            -- proven PZ's Small font renders an em dash or a degree sign.
            -- Notes draw in that same font, so the doctrine binds them too --
            -- and both shipped notes carried an em dash until 2026-08-17.
            -- Engine-provided text (moodle status names) is exempt: it is the
            -- game's own, rendered by the game elsewhere by definition.
            local function assertAscii(label)
                assertNil(label:find("[\128-\255]"),
                    "non-ASCII byte in a mod-authored note: " .. label)
            end
            -- Every note-producing path buildModel has:
            assertAscii(F.buildModel(nil, {})[1].label)
            local empty = F.buildModel(snap(), { groups = ONLY_NEEDS,
                rateFn = function() return nil end })
            assertAscii(empty[1].label)
            local s = snap({ hunger = 0.5, thirst = 0.5 },
                           { hunger = { 0, 1 }, thirst = { 0, 1 } })
            local capped = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = 2,
                rateFn = function() return nil end })
            assertAscii(capped[#capped].label)
        end)

        it("leaves the model alone when everything fits", function()
            local s = snap({ hunger = 0.5 }, { hunger = { 0, 1 } })
            local rows = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = 50,
                rateFn = function() return nil end })
            assertEquals(#rows, 2)
            assertEquals(rows[2].kind, "row")
        end)

        it("ignores a missing or nonsense budget", function()
            local s = snap({ hunger = 0.5 }, { hunger = { 0, 1 } })
            for _, bad in ipairs({ 0, -1 }) do
                local rows = F.buildModel(s, { groups = ONLY_NEEDS, maxRows = bad,
                    rateFn = function() return nil end })
                assertEquals(#rows, 2, "budget " .. bad .. " must not truncate")
            end
        end)

        it("renders active moodles with their exact level", function()
            local s = snap()
            s.moodles = { { label = "Heavy load", level = 3 },
                          { label = "Panic", level = 1 } }
            local rows = F.buildModel(s, {
                groups = { needs = false, nutrition = false, condition = false,
                           mind = false, environment = false, injuries = false },
                rateFn = function() return nil end })
            assertEquals(#rows, 3)
            assertEquals(rows[1].label, C.MOODLE_GROUP_TITLE)
            assertEquals(rows[2].label, "Heavy load")
            assertEquals(rows[2].value, "3 / 4")
            assertNear(rows[2].fill, 0.75)
            assertEquals(rows[3].value, "1 / 4")
        end)

        it("omits the moodle block entirely when none are active", function()
            -- Data returns only level 1+, so an empty list means a clean
            -- character. A header over nothing is worse than silence.
            local s = snap()
            s.moodles = {}
            local rows = F.buildModel(s, {
                groups = { needs = false, nutrition = false, condition = false,
                           mind = false, environment = false, injuries = false },
                rateFn = function() return nil end })
            assertEquals(rows[1].kind, "note", "nothing to show")
        end)

        local MOODLES_ONLY = { needs = false, nutrition = false,
                               condition = false, mind = false,
                               environment = false, injuries = false }

        it("shows the game's own status name beside the moodle label", function()
            -- "Hungry - Peckish" is the game speaking; a bare "Hungry 1 / 4"
            -- is the mod summarising. The name comes from Data (getText over
            -- the engine's Moodles.json keys); Format only renders it.
            local s = snap()
            s.moodles = { { label = "Hungry", level = 1, name = "Peckish" } }
            local rows = F.buildModel(s, { groups = MOODLES_ONLY,
                rateFn = function() return nil end })
            assertEquals(rows[2].label, "Hungry - Peckish")
            assertEquals(rows[2].value, "1 / 4")
        end)

        it("falls back to the plain label when no status name arrived", function()
            -- getText unavailable, or the key echoed back (CantSprint has only
            -- a lvl1 name; Dead and Zombie only lvl4): Data sends no name and
            -- the row must not degrade -- and must never print a raw
            -- "Moodles_..." key at the player, which is Data's guard, pinned
            -- here as the absence of any separator.
            local s = snap()
            s.moodles = { { label = "Can't sprint", level = 1 } }
            local rows = F.buildModel(s, { groups = MOODLES_ONLY,
                rateFn = function() return nil end })
            assertEquals(rows[2].label, "Can't sprint")
        end)

        it("collapses a status name that merely repeats the label", function()
            -- Moodles_Pain_lvl2 is "Pain": "Pain - Pain" says less than
            -- "Pain", so the echo is dropped rather than rendered.
            local s = snap()
            s.moodles = { { label = "Pain", level = 2, name = "Pain" } }
            local rows = F.buildModel(s, { groups = MOODLES_ONLY,
                rateFn = function() return nil end })
            assertEquals(rows[2].label, "Pain")
        end)

        it("renders a good moodle GOOD at every level", function()
            -- THE FOOD-EATEN BUG (filed 2026-08-16): the block coloured every
            -- moodle by level/4 on the premise that "a moodle showing at all
            -- is bad news by definition". FOOD_EATEN (Well Fed) falsified
            -- that premise the whole time: its level names carry no negative
            -- language at any level (Satiated / Well Fed / Stuffed / Full to
            -- Bursting), yet a well-fed character drew a red-tinted row for
            -- the best nutrition state in the game. This fails without the
            -- `good` handling: level 4 would render COLOR_BAD.
            for _, level in ipairs({ 1, 4 }) do
                local s = snap()
                s.moodles = { { label = "Food eaten", level = level,
                                name = "Well Fed", good = true } }
                local rows = F.buildModel(s, { groups = MOODLES_ONLY,
                    rateFn = function() return nil end })
                assertNear(rows[2].r, C.COLOR_GOOD.r,
                    1e-9, "good moodle red channel at level " .. level)
                assertNear(rows[2].g, C.COLOR_GOOD.g,
                    1e-9, "good moodle green channel at level " .. level)
                -- The FILL still reports level/4: how much of the moodle
                -- there is stays a fact; only the judgement changed.
                assertNear(rows[2].fill, level / 4)
            end
        end)

        it("still colours an ordinary moodle worse as it rises", function()
            -- The default reading survives the good flag: a moodle without
            -- evidence of being positive keeps bad-as-it-rises.
            local s = snap()
            s.moodles = { { label = "Hungry", level = 4,
                            name = "Starving to Death" } }
            local rows = F.buildModel(s, { groups = MOODLES_ONLY,
                rateFn = function() return nil end })
            assertNear(rows[2].r, C.COLOR_BAD.r)
            assertNear(rows[2].g, C.COLOR_BAD.g)
        end)

        it("prints a rangeless row with no bar and no judgement", function()
            -- coldcatch: the tree offers NO scale for it, so the row is the
            -- exact number and its trend. fill nil means no bar to draw;
            -- neutral means no colour claim. Both follow from the snapshot
            -- simply carrying no range for the id.
            local groups = { needs = false, nutrition = false, condition = true,
                             mind = false, environment = false, injuries = false }
            local rows = F.buildModel(
                snap({ coldcatch = 0.42 }, {}),
                { groups = groups, hideZeros = false,
                  rateFn = function() return nil end })
            local row
            for _, r in ipairs(rows) do
                if r.kind == "row" and r.label == "Catching cold" then row = r end
            end
            assertTrue(row, "Catching cold row exists")
            assertEquals(row.value, "0.42")
            assertNil(row.fill, "no range, no bar")
            assertTrue(row.neutral, "no range, no colour claim")
        end)

        it("hides a rangeless zeroOK row when it would print as zero", function()
            -- No percentage exists to test against, so hideZeros falls back to
            -- the printed number: hidden while it rounds to zero at the def's
            -- decimals, shown the moment it does not. 0.004 prints as "0.00"
            -- at dec=2 and is hidden; 0.42 is information and survives.
            local groups = { needs = false, nutrition = false, condition = true,
                             mind = false, environment = false, injuries = false }
            local hidden = F.buildModel(snap({ coldcatch = 0.004 }, {}),
                { groups = groups, hideZeros = true,
                  rateFn = function() return nil end })
            assertEquals(hidden[1].kind, "note",
                "the only row rounded to zero, so nothing is shown")

            local shown = F.buildModel(snap({ coldcatch = 0.42 }, {}),
                { groups = groups, hideZeros = true,
                  rateFn = function() return nil end })
            assertEquals(#shown, 2)
            assertEquals(shown[2].label, "Catching cold")
        end)

        it("formats a ratio as value / capacity", function()
            -- Carry weight: the load alone is meaningless without the
            -- capacity, and the capacity moves with the character.
            assertEquals(
                F.formatValue({ fmt = "ratio", dec = 1 }, 8.6, 0, 15), "8.6 / 15.0")
            -- No capacity known: print what is known rather than a fake one.
            assertEquals(
                F.formatValue({ fmt = "ratio", dec = 1 }, 8.6, 0, nil), "8.6")
        end)

        it("says so when there is no snapshot at all", function()
            local rows = F.buildModel(nil, {})
            assertEquals(#rows, 1)
            assertEquals(rows[1].kind, "note")
            assertTrue(rows[1].label:find("No character data"))
        end)
    end)

    describe("Constants", function()
        it("keeps GROUP_ORDER in step with GROUPS", function()
            assertEquals(#C.GROUP_ORDER, #C.GROUPS)
            for i, g in ipairs(C.GROUPS) do
                assertEquals(C.GROUP_ORDER[i], g.id)
            end
        end)

        it("gives every stat def a unique id", function()
            local seen = {}
            for _, g in ipairs(C.GROUPS) do
                for _, def in ipairs(g.stats) do
                    assertTrue(def.id, "def missing id in group " .. g.id)
                    assertNil(seen[def.id], "duplicate def id " .. tostring(def.id))
                    seen[def.id] = true
                end
            end
        end)

        it("gives every stat def exactly one source", function()
            -- Every dispatch branch Data.readValue implements must be counted
            -- here. A source added to Data but not to this list would let a def
            -- claim two sources, or none, without the guard noticing.
            for _, g in ipairs(C.GROUPS) do
                for _, def in ipairs(g.stats) do
                    local n = 0
                    if def.stat then n = n + 1 end
                    if def.get then n = n + 1 end
                    if def.body then n = n + 1 end
                    if def.inv then n = n + 1 end
                    if def.thermo then n = n + 1 end
                    if def.pget then n = n + 1 end
                    assertEquals(n, 1, "def " .. def.id .. " needs one source")
                end
            end
        end)

        it("gives every non-CharacterStat def a range or an explicit rangeless",
            function()
                -- CharacterStat defs get their range from the engine at
                -- runtime; every other source has no range accessor to ask, so
                -- each def either declares literal bounds (`maxFrom` counts:
                -- Data resolves it off the player per snapshot) or says
                -- `rangeless = true` out loud. Absence of both is a FORGOTTEN
                -- bound, which before `rangeless` existed silently fell back
                -- to 0..1 and would have printed every calorie count as 100%.
                for _, g in ipairs(C.GROUPS) do
                    for _, def in ipairs(g.stats) do
                        if def.stat then
                            assertTrue(not def.rangeless,
                                def.id .. ": a CharacterStat has an engine "
                                .. "range, rangeless is a contradiction")
                        elseif def.rangeless then
                            assertNil(def.min, def.id
                                .. " is rangeless, a min contradicts that")
                            assertNil(def.max, def.id
                                .. " is rangeless, a max contradicts that")
                            assertEquals(def.fmt, "num", def.id
                                .. ": pct and ratio need bounds, so rangeless "
                                .. "implies fmt=num")
                        else
                            assertTrue(type(def.min) == "number",
                                "def " .. def.id .. " needs a min or rangeless")
                            assertTrue(type(def.max) == "number"
                                or type(def.maxFrom) == "string",
                                "def " .. def.id
                                .. " needs max, maxFrom, or rangeless")
                        end
                    end
                end
            end)

        it("passes no colour judgement on the three macros", function()
            -- Deliberate, and a conclusion rather than an oversight: vanilla
            -- shows no macro number to players, nothing in the 42.20.2 Lua tree
            -- defines a healthy band, and a healthy character was observed with
            -- Carbs -31 / Lipids -3, so neither sign nor range position means
            -- anything. Colouring them would be an invented threshold.
            local macros = { carbs = true, lipids = true, proteins = true }
            local seen = {}
            for _, g in ipairs(C.GROUPS) do
                for _, def in ipairs(g.stats) do
                    if macros[def.id] then
                        assertTrue(def.neutral, def.id .. " must be neutral")
                        assertTrue(not def.goodHigh and not def.goodMid,
                            def.id .. " must carry no direction")
                        seen[def.id] = true
                    end
                end
            end
            for id in pairs(macros) do
                assertTrue(seen[id], "never found a def for " .. id)
            end
        end)

        it("still judges calories, which is the store starvation keys on",
            function()
                local found = false
                for _, g in ipairs(C.GROUPS) do
                    for _, def in ipairs(g.stats) do
                        if def.id == "calories" then
                            assertTrue(def.goodHigh, "calories stays goodHigh")
                            assertTrue(not def.neutral)
                            found = true
                        end
                    end
                end
                assertTrue(found, "never found the calories def")
            end)

        it("never marks a def both neutral and directional", function()
            -- neutral means "no basis for a judgement"; goodHigh means "high is
            -- healthy". A def claiming both is claiming and disclaiming an
            -- opinion at once, and F.badness would silently honour neutral.
            for _, g in ipairs(C.GROUPS) do
                for _, def in ipairs(g.stats) do
                    assertTrue(not (def.goodHigh and def.neutral),
                        def.id .. " cannot be both neutral and goodHigh")
                end
            end
        end)

        it("passes no colour judgement on weight", function()
            -- No kg band for the weight traits exists in the readable tree:
            -- character_traits.txt carries XPBoosts and exclusivity only.
            local found = false
            for _, g in ipairs(C.GROUPS) do
                for _, def in ipairs(g.stats) do
                    if def.id == "weight" then
                        assertTrue(def.neutral, "weight must be neutral")
                        assertTrue(def.rate,
                            "weight keeps its measured rate, which is the honest trend")
                        found = true
                    end
                end
            end
            assertTrue(found, "never found the weight def")
        end)

        it("has a visibility default for every group", function()
            for _, id in ipairs(C.GROUP_ORDER) do
                assertTrue(C.GROUP_VISIBLE[id] ~= nil,
                    "no GROUP_VISIBLE entry for " .. id)
            end
            assertTrue(C.GROUP_VISIBLE[C.INJURY_GROUP_ID] ~= nil)
        end)

        it("gives every moodle a type, a key and a label, each unique",
            function()
                local types, keys, labels = {}, {}, {}
                for _, m in ipairs(C.MOODLES) do
                    assertTrue(type(m.type) == "string" and m.type ~= "",
                        "moodle missing type")
                    assertTrue(type(m.key) == "string" and m.key ~= "",
                        m.type .. " missing its translation-key stem")
                    assertTrue(type(m.label) == "string" and m.label ~= "",
                        m.type .. " missing its fallback label")
                    assertNil(types[m.type], "duplicate type " .. m.type)
                    assertNil(keys[m.key], "duplicate key " .. m.key)
                    assertNil(labels[m.label], "duplicate label " .. m.label)
                    types[m.type], keys[m.key], labels[m.label] =
                        true, true, true
                end
            end)

        it("derives every moodle type from its key by the one rule the "
            .. "verified members obey", function()
            -- The 11 members found in the engine's own Lua all relate to
            -- their translation key by the same mechanical CamelCase ->
            -- SCREAMING_SNAKE conversion (HeavyLoad -> HEAVY_LOAD, FoodEaten
            -- -> FOOD_EATEN, HasACold -> HAS_A_COLD). The 15 inferred members
            -- exist ONLY through that rule, so a transcription slip in either
            -- column is a moodle that silently never renders -- this is the
            -- check that keeps the inference honest. The conversion here is
            -- written independently of Constants (which stores both columns
            -- as literals), so it cross-examines the table rather than
            -- restating it.
            local function snake(key)
                local s = key:gsub("(%l)(%u)", "%1_%2")
                s = s:gsub("(%u)(%u%l)", "%1_%2")
                return s:upper()
            end
            for _, m in ipairs(C.MOODLES) do
                assertEquals(m.type, snake(m.key),
                    m.key .. " should derive " .. snake(m.key)
                    .. ", but the table says " .. m.type)
            end
        end)

        it("marks good ONLY the moodle whose level names earn it", function()
            -- Positive classification needs evidence, not vibes (the
            -- macro/weight precedent). Today the evidence-backed set is
            -- exactly {FOOD_EATEN}: the one moodle whose level names carry no
            -- negative language at any level (Satiated / Well Fed / Stuffed /
            -- Full to Bursting). Widening this set requires quoting the
            -- level-name evidence for the newcomer in C.MOODLES -- and then
            -- updating this pin.
            local good = {}
            for _, m in ipairs(C.MOODLES) do
                if m.good then good[#good + 1] = m.type end
            end
            assertEquals(#good, 1, "exactly one evidence-backed good moodle")
            assertEquals(good[1], "FOOD_EATEN")
        end)
    end)
end
