-- VitalsReadout_Constants.lua
-- Single source of truth for the mod's version, tunables, and — the important
-- part — the DECLARATIVE TABLE of everything the HUD can display.
--
-- Every row the HUD draws comes from a def in GROUPS below.  Nothing else in
-- this mod hard-codes a stat name, a label, or a range: Data reads the defs to
-- decide what to sample, Format reads them to decide how to print, and Options
-- reads them to build one visibility tickbox per group.  Adding a stat is a
-- one-line change here.
--
-- ── Where the API surface came from ────────────────────────────────────────
-- All of it was read out of the 42.20.2 install rather than remembered, because
-- B42 replaced the old per-stat getters (getHunger/getThirst/...) with a single
-- enum-keyed accessor and the old names are gone:
--
--   player:getStats():get(CharacterStat.HUNGER)   -- the ONLY stat read
--   CharacterStat.HUNGER:getId()                  -- engine's own id string
--   CharacterStat.HUNGER:getMinimumValue()        -- engine's own range...
--   CharacterStat.HUNGER:getMaximumValue()        -- ...both used for %
--
-- verified in client/DebugUIs/DebugMenu/General/ISStatsAndBody.lua, which is
-- the vanilla debug panel and therefore the authoritative list of stats the
-- engine exposes.  The 24 CharacterStat members named below are exactly the 24
-- that file touches; none were invented.
--
-- Because the enum reports its OWN min/max, this mod never hard-codes a range
-- for a CharacterStat.  A build that retunes PAIN from 0..100 to 0..1 changes
-- the percentages here with no code change.  Only the nutrition ranges are
-- literals (the Java bean has no range accessors); those came from the same
-- debug panel's slider bounds.

VitalsReadout_Constants = {}
local C = VitalsReadout_Constants

C.VERSION = "0.2.0"

-- ── Sampling and rate estimation ────────────────────────────────────────────
-- Rates are per IN-GAME hour, measured against getGameTime():getWorldAgeHours()
-- (verified: shared/Foraging/forageSystem.lua:875, ISPlowAction.lua:160).  That
-- clock is the right one precisely because it is not real time: at 3x speed the
-- character really does get hungry three times faster per real second, and a
-- "%/h" figure that changed when the player pressed fast-forward would be
-- describing the UI, not the character.

-- OnTick fires per rendered frame, so sampling every tick would be ~60 samples
-- a second to describe a value that moves on the order of once a game minute.
C.SAMPLE_EVERY_TICKS = 30

-- Longest span of game time kept per stat.  The slope is fitted over whatever
-- samples fall inside this window, so it tracks a change in conditions (walking
-- vs resting, rain starting) within about this long rather than averaging the
-- whole session into a flat line.
C.RATE_WINDOW_HOURS = 1.0

-- Hard cap on retained samples per stat, so a long session cannot grow the
-- buffers without bound if SAMPLE_EVERY_TICKS is lowered.
C.RATE_MAX_SAMPLES = 90

-- A slope must be fitted from at least this many samples spanning at least this
-- much game time before it is shown.  Two samples a few seconds apart produce a
-- mathematically valid but meaningless "+4000%/h"; refusing to print it is the
-- whole point.
C.RATE_MIN_SAMPLES = 4
C.RATE_MIN_SPAN_HOURS = 0.02

-- Slopes below this (in display units per game hour) read as "flat" and their
-- rate/ETA columns are left blank rather than showing jitter as a trend.
C.RATE_EPSILON = 0.05

-- ETAs beyond this are not worth printing ("full in 340h" is noise).
C.ETA_MAX_HOURS = 72

-- ── HUD layout ──────────────────────────────────────────────────────────────
-- Columns are laid out from the RIGHT edge inward, and the bar takes whatever
-- is left in the middle.  Fixed left-to-right offsets were the first attempt
-- and they were wrong twice over: they left a wide dead gap between a short
-- label and its value, and they had no idea how wide the panel actually was,
-- so turning a column on pushed the last one off the edge.  Deriving from the
-- right edge means the optional columns simply eat into the bar instead.
C.PAD          = 8
C.ROW_H        = 16
C.HEADER_GAP   = 4
C.PANEL_W      = 360

-- Widest label the panel has to fit is "Zombie infection"; the bar starts
-- after this so a long label never runs under it.
C.LABEL_W      = 92
C.VALUE_W      = 56    -- right-aligned, e.g. "94.8 kg"
C.RATE_W       = 68    -- right-aligned, e.g. "+18.3%/h"
C.ETA_W        = 58    -- left-aligned,  e.g. "19.3h"
C.BAR_GAP      = 6     -- breathing room between bar and value column
C.BAR_INSET    = 3     -- vertical inset, so the bar is thinner than the row
C.BAR_MIN_W    = 24    -- below this the bar is meaningless; draw none
-- Fill alpha for a row carrying NO judgement.  Well under the 0.85 a judged
-- row uses, because a neutral row must read as quieter than a judged one --
-- observed in game drawing louder, which inverted the whole colour language.
C.BAR_NEUTRAL_ALPHA = 0.38

-- ── Option defaults ─────────────────────────────────────────────────────────
-- Every one of these is overwritten at runtime by VitalsReadout_Options from
-- the in-game settings page; they are the values a player sees before touching
-- anything, and the values the mod uses if the options page fails to register.
C.SHOW_ON_START   = 1      -- HUD visible when the game starts
C.LOCKED          = false  -- locked = not draggable AND clicks pass through
C.HIDE_ZEROS      = true   -- omit healthy-at-zero rows (pain, poison, fever...)
C.SHOW_RATES      = true
C.SHOW_BARS       = true
-- OFF by default, unlike rates.  The bar and the ETA compete for the same
-- middle space, and an ETA is mostly noise: "max in 19.3h" on every row is a
-- column of numbers nobody acts on.  It stays one tickbox away for the cases
-- where it matters, and turning it on visibly narrows the bars -- which is the
-- honest trade rather than a hidden one.
C.SHOW_ETA        = false
C.BG_ALPHA        = 0.55
C.KEY_TOGGLE      = 0      -- resolved to Keyboard.KEY_F7 by Options at register

-- Per-group visibility.  Keyed by group id; Options generates one tickbox each.
C.GROUP_VISIBLE = {
    needs       = true,
    nutrition   = true,
    condition   = true,
    mind        = false,
    environment = false,
    injuries    = true,
    moodles     = true,
}

-- ── Stat definitions ────────────────────────────────────────────────────────
-- def fields:
--   id       unique key; also the rate-buffer key
--   stat     CharacterStat member name (resolved lazily — see Data.resolve)
--   label    what the HUD prints
--   fmt      "pct" = percentage of the enum's own min..max range
--            "num" = raw value, `dec` decimal places
--   dec      decimals for fmt="num"
--   goodHigh true when a HIGH value is the healthy one (endurance, morale...)
--   rate     sample this stat and show its slope
--   zeroOK   value 0 is the healthy/normal state, so the row may be hidden by
--            the "hide healthy zeros" option
--   get/body/inv/thermo/pget
--            non-CharacterStat sources, dispatched in Data.readValue: a getter
--            on getNutrition() / getBodyDamage() / getInventory() / the
--            thermoregulator chain / the player object itself
--   rangeless
--            the readable tree gives this value NO bounds, and the def says so
--            out loud instead of inheriting a fake 0..1: the exact number (and
--            its measured rate) is printed, no bar is drawn, no colour is
--            claimed, and "hide healthy zeros" falls back to whether the
--            printed number rounds to zero
--
-- fmt is "pct" for almost everything on purpose: the engine's ranges differ per
-- stat (0..1 for hunger, 0..100 for panic, -1..1 for fitness) and a player does
-- not want to memorise which is which.  Percent-of-range is one scale for all
-- of them.  TEMPERATURE and FITNESS stay raw because their zero point carries
-- the meaning (fitness -1..1 is centred on 0) and a percentage would bury it.

C.GROUPS = {
    {
        id = "needs", title = "Needs",
        stats = {
            { id = "hunger",    stat = "HUNGER",    label = "Hunger",
              fmt = "pct", rate = true },
            { id = "thirst",    stat = "THIRST",    label = "Thirst",
              fmt = "pct", rate = true },
            { id = "fatigue",   stat = "FATIGUE",   label = "Fatigue",
              fmt = "pct", rate = true },
            { id = "endurance", stat = "ENDURANCE", label = "Endurance",
              fmt = "pct", rate = true, goodHigh = true },
        },
    },
    {
        id = "nutrition", title = "Nutrition",
        -- Not CharacterStat: these live on player:getNutrition() as plain
        -- getters, so each def carries the method name and a literal range.
        -- Ranges are the vanilla debug panel's slider bounds
        -- (ISStatsAndBody.lua:93-102).
        nutrition = true,
        stats = {
            { id = "calories", get = "getCalories", label = "Calories",
              fmt = "num", dec = 0, min = -2200, max = 3700,
              rate = true, goodHigh = true },
            -- The three macros carry NO colour judgement, and that is a
            -- conclusion rather than an omission.
            --
            -- They were briefly goodHigh, on the reasoning that a store you
            -- deplete is bad when it runs negative. Two pieces of evidence
            -- falsified that:
            --   * Vanilla never shows these numbers to a player at all.
            --     ISCharacterScreen.lua displays Weight and nothing else from
            --     getNutrition(); no vanilla UI judges a macro level, and
            --     nothing in the whole 42.20.2 Lua tree defines a healthy band
            --     for one. Every Carbohydrates/Lipids/Proteins hit in that tree
            --     is ITEM content (how much a food carries), not a character
            --     threshold.
            --   * Observed live on a healthy character: 100% body health, 8.5%
            --     hunger, and Carbs -31 with Lipids -3. Negative macros are the
            --     NORMAL state, so neither the sign nor position-in-range says
            --     anything about health.
            --
            -- With no band to key on, any colour here is an invented threshold
            -- dressed as a measurement -- exactly the guessing this mod exists
            -- to replace. So the number and the bar LENGTH are shown (both are
            -- facts) and the colour stays neutral. If a real band is ever found
            -- in the engine, key on that and delete this note.
            { id = "carbs",    get = "getCarbohydrates", label = "Carbs",
              fmt = "num", dec = 0, min = -500, max = 1000, neutral = true },
            { id = "lipids",   get = "getLipids",   label = "Lipids",
              fmt = "num", dec = 0, min = -500, max = 1000, neutral = true },
            { id = "proteins", get = "getProteins", label = "Proteins",
              fmt = "num", dec = 0, min = -500, max = 1000, neutral = true },
            -- Weight carries no colour either, for the same reason and after
            -- the same search.
            --
            -- It was briefly `goodMid`, scoring badness as distance from the
            -- MIDDLE of 30..130 -- which quietly declared 80 kg to be peak
            -- health on no authority but the midpoint of a debug slider. That
            -- is the identical invented-threshold defect the macros above were
            -- just cleared of; it survived one round longer only because it
            -- reads plausibly.
            --
            -- The search for a real band came back empty. PZ does have weight
            -- TRAITS -- `UI_trait_underweight` "Low Weight",
            -- `UI_trait_veryunderweight`, `UI_trait_overweight`,
            -- `UI_trait_obese` "Very High Weight" -- but their definitions in
            -- `media/scripts/generated/characters/character_traits.txt` carry
            -- only `XPBoosts` and `MutuallyExclusiveTraits`. No kg boundary
            -- appears anywhere in the readable tree; the numbers that assign
            -- those traits live in Java.
            --
            -- Direction is not lost by going neutral: `rate = true` already
            -- prints measured kg/h from this mod's own sampling, which is a
            -- fact about this character rather than a guess about a band.
            { id = "weight",   get = "getWeight",   label = "Weight",
              fmt = "num", dec = 1, min = 30, max = 130,
              rate = true, neutral = true, suffix = " kg" },
        },
    },
    {
        id = "condition", title = "Condition",
        stats = {
            -- Not a CharacterStat: BodyDamage:getOverallBodyHealth(), 0..100
            -- (ISStatsAndBody.lua:81).
            { id = "health", body = "getOverallBodyHealth", label = "Body health",
              fmt = "num", dec = 1, min = 0, max = 100,
              rate = true, goodHigh = true },
            -- Carry weight. Two sources and a DYNAMIC range: the load is
            -- player:getInventory():getCapacityWeight() (ISHotbar.lua:572) and
            -- the capacity is player:getMaxWeight() (ISInventoryPage.lua:637),
            -- which varies with traits and Strength, so it cannot be a literal
            -- like the nutrition bounds. `maxFrom` names the player method that
            -- supplies `hi`; Data resolves it per snapshot.
            { id = "carry", inv = "getCapacityWeight", label = "Carry weight",
              fmt = "ratio", dec = 1, min = 0, maxFrom = "getMaxWeight" },
            { id = "pain",      stat = "PAIN",             label = "Pain",
              fmt = "pct", zeroOK = true },
            { id = "sickness",  stat = "SICKNESS",         label = "Sickness",
              fmt = "pct", zeroOK = true },
            { id = "foodsick",  stat = "FOOD_SICKNESS",    label = "Food sickness",
              fmt = "pct", zeroOK = true },
            { id = "poison",    stat = "POISON",           label = "Poison",
              fmt = "pct", zeroOK = true },
            { id = "infection", stat = "ZOMBIE_INFECTION", label = "Zombie infection",
              fmt = "pct", zeroOK = true, rate = true },
            { id = "fever",     stat = "ZOMBIE_FEVER",     label = "Zombie fever",
              fmt = "pct", zeroOK = true },
            -- The common cold. Not a CharacterStat: it lives on BodyDamage.
            -- Getter verified at DebugMenu/Climate/PlayerClimateDebug.lua:133,
            -- registered on `local body = self.player:getBodyDamage()` (:85)
            -- and invoked as a real method at :246; the 0..100 range is
            -- vanilla's own debug slider (ISStatsAndBody.lua:83). High-is-bad
            -- is also the engine's own reading: the slider path calls
            -- setHasACold(true) the moment the value is dragged above zero
            -- (ISStatsAndBody.lua:249-252), and the CDDA challenge inflicts a
            -- cold as setColdStrength(50) (LastStand/AReallyCDDAy.lua:80).
            { id = "cold",      body = "getColdStrength", label = "Cold",
              fmt = "pct", min = 0, max = 100, zeroOK = true, rate = true },
            -- Progress toward CATCHING that cold -- the accumulator the engine
            -- grows while the character is wet and freezing, read at
            -- PlayerClimateDebug.lua:134 (same body object and dynamic invoke
            -- as above), moved by defines.lua:39-40 CatchAColdIncreaseRate /
            -- CatchAColdDecreaseRate. `rangeless` because no slider,
            -- comparison or clamp for it exists anywhere in the readable tree:
            -- the exact number and its measured trend are facts, a scale would
            -- be an invention.
            { id = "coldcatch", body = "getCatchACold", label = "Catching cold",
              fmt = "num", dec = 2, rangeless = true, zeroOK = true,
              rate = true },
            -- Active antibiotics. A getter on the PLAYER itself (pget), not on
            -- BodyDamage: vanilla's own health panel prints it as "Antibiotic
            -- level" and gates on > 0 (ISHealthPanel.lua:479-480, where
            -- self.character is the player, :969). Zero is the normal state,
            -- so zeroOK keeps the row out of the panel for every character not
            -- currently medicated; no upper bound exists in the tree.
            { id = "antibiotic", pget = "getReduceInfectionPower",
              label = "Antibiotics", fmt = "num", dec = 1,
              rangeless = true, zeroOK = true },
        },
    },
    {
        id = "mind", title = "Mind",
        stats = {
            { id = "panic",     stat = "PANIC",       label = "Panic",
              fmt = "pct", zeroOK = true, rate = true },
            { id = "stress",    stat = "STRESS",      label = "Stress",
              fmt = "pct", zeroOK = true },
            { id = "boredom",   stat = "BOREDOM",     label = "Boredom",
              fmt = "pct", zeroOK = true },
            { id = "unhappy",   stat = "UNHAPPINESS", label = "Unhappiness",
              fmt = "pct", zeroOK = true },
            { id = "anger",     stat = "ANGER",       label = "Anger",
              fmt = "pct", zeroOK = true },
            { id = "morale",    stat = "MORALE",      label = "Morale",
              fmt = "pct", goodHigh = true },
            { id = "sanity",    stat = "SANITY",      label = "Sanity",
              fmt = "pct", goodHigh = true },
            { id = "idleness",  stat = "IDLENESS",    label = "Idleness",
              fmt = "pct", zeroOK = true },
        },
    },
    {
        id = "environment", title = "Environment",
        stats = {
            { id = "wetness",   stat = "WETNESS",     label = "Wetness",
              fmt = "pct", zeroOK = true, rate = true },
            { id = "temp",      stat = "TEMPERATURE", label = "Temperature",
              fmt = "num", dec = 2, rate = true },
            -- The three rows below read the THERMOREGULATOR, one hop past
            -- BodyDamage: player:getBodyDamage():getThermoregulator() is the
            -- chain vanilla's climate debug builds (PlayerClimateDebug.lua:84)
            -- and invokes getters on (:246). All three are `rangeless` on the
            -- evidence: no body-temperature threshold -- not even a 36.5 or a
            -- 37 -- exists anywhere in the readable 42.20.2 Lua tree, so no
            -- bar and no colour; the judgement a player needs is already
            -- carried by the HYPOTHERMIA/HYPERTHERMIA moodle levels. The
            -- suffix is " C" and not a degree sign because nothing has proven
            -- PZ's Small font renders one.
            --
            -- Core body temperature in Celsius (PlayerClimateDebug.lua:100,
            -- IGUI_PlayerClimate_CoreC). The rate column is the point: "36.4
            -- falling 0.3/h" is a decision, "36.4" alone is trivia.
            { id = "coretemp",  thermo = "getCoreCelcius", label = "Core temp",
              fmt = "num", dec = 1, suffix = " C", rangeless = true,
              rate = true },
            -- Air temperature as the body feels it (PlayerClimateDebug.lua:116)
            -- and the same with wind applied (:117). The gap between the two
            -- IS wind chill, shown as the engine computes it rather than
            -- re-derived.
            { id = "airtemp",   thermo = "getTemperatureAir", label = "Air temp",
              fmt = "num", dec = 1, suffix = " C", rangeless = true },
            { id = "feelslike", thermo = "getTemperatureAirAndWind",
              label = "Feels like", fmt = "num", dec = 1, suffix = " C",
              rangeless = true },
            { id = "discomfort", stat = "DISCOMFORT", label = "Discomfort",
              fmt = "pct", zeroOK = true },
            { id = "drunk",     stat = "INTOXICATION", label = "Intoxication",
              fmt = "pct", zeroOK = true, rate = true },
            { id = "nicotine",  stat = "NICOTINE_WITHDRAWAL", label = "Nicotine wd.",
              fmt = "pct", zeroOK = true },
            { id = "fitness",   stat = "FITNESS",     label = "Fitness",
              fmt = "num", dec = 2, goodHigh = true },
        },
    },
}

-- Group ids in declaration order — Options and Format both need this and must
-- not disagree about it.
C.GROUP_ORDER = {}
for i, g in ipairs(C.GROUPS) do C.GROUP_ORDER[i] = g.id end

-- The injuries block is generated per wounded body part rather than declared,
-- so it gets an id here to slot into the visibility map and the options page
-- alongside the declared groups.
C.INJURY_GROUP_ID = "injuries"
C.INJURY_GROUP_TITLE = "Injuries"

-- ── Moodles ─────────────────────────────────────────────────────────────────
-- Generated like the injury block rather than declared as stat defs, because
-- only ACTIVE moodles are shown and the count therefore varies.
--
-- Read with getMoodles():getMoodleLevel(MoodleType.X), which returns 0-4 --
-- verified at client/DebugUIs/DebugMenu/Climate/PlayerClimateDebug.lua:314 and
-- client/ISUI/ISFitnessUI.lua:215,219. The icons show a moodle is present; the
-- LEVEL is the number they only imply, which is the whole reason to draw this.
--
-- THE LIST IS THE 26 MOODLES THE ENGINE'S OWN TRANSLATION FILE NAMES
-- (shared/Translate/EN/Moodles.json, the file vanilla's health panel reads
-- through getText("Moodles_Pain_lvl"..level) at ISHealthPanel.lua:472), and
-- tests/loadcheck.lua holds the two sets equal in BOTH directions, so a
-- moodle added or renamed by a future build fails the gate instead of
-- silently drifting.
--
-- Two tiers of confidence, deliberately mixed and each guarded:
--   * 11 member spellings are VERIFIED: an exhaustive sweep of the 42.20.2
--     Lua tree found exactly these MoodleType.<MEMBER> references and no
--     others.
--   * the other 15 are INFERRED from the translation key by the CamelCase ->
--     SCREAMING_SNAKE rule the verified overlap obeys (HeavyLoad <->
--     HEAVY_LOAD, FoodEaten <-> FOOD_EATEN); nothing in the readable tree can
--     confirm them, because nothing in Lua enumerates MoodleType and there is
--     no getNumMoodles()/getMoodleType(i) to iterate with. Each is resolved
--     through the same pcall guard as every CharacterStat: a member this
--     build lacks yields NO ROW, silently and safely, rather than an error.
--     (tests/test_format.lua pins that every `type` below IS the mechanical
--     conversion of its `key`, so a transcription slip cannot hide among the
--     inferences.)
--
-- Fields per entry:
--   type   MoodleType member name (verified or inferred as above)
--   key    the translation-key stem, exactly as Moodles.json spells it;
--          Data builds "Moodles_<key>_lvl<level>" from it to fetch the
--          game's own per-level status name ("Peckish", "Well Fed"...)
--   label  fallback text when the translation is unreachable, and the stable
--          row identity the tests key on
--   good   ONLY on the strength of the moodle's own level names. FoodEaten is
--          the single moodle whose level names carry no negative language at
--          any level (Satiated / Well Fed / Stuffed / Full to Bursting), and
--          vanilla's health panel treats it as the fed state. Everything else
--          names harm, limitation or discomfort at some level and stays on
--          the default bad-as-it-rises reading. When the evidence is absent
--          the flag is absent -- the macro/weight precedent decides this.
--
-- The first 11 keep their shipped order (verified in game); the 15 inferred
-- ones follow alphabetically.
C.MOODLE_GROUP_ID = "moodles"
C.MOODLE_GROUP_TITLE = "Moodles"
C.MOODLES = {
    { type = "HEAVY_LOAD",   key = "HeavyLoad",    label = "Heavy load" },
    { type = "ENDURANCE",    key = "Endurance",    label = "Endurance" },
    { type = "TIRED",        key = "Tired",        label = "Tired" },
    { type = "PAIN",         key = "Pain",         label = "Pain" },
    { type = "PANIC",        key = "Panic",        label = "Panic" },
    { type = "STRESS",       key = "Stress",       label = "Stress" },
    { type = "UNHAPPY",      key = "Unhappy",      label = "Unhappy" },
    { type = "DRUNK",        key = "Drunk",        label = "Drunk" },
    { type = "FOOD_EATEN",   key = "FoodEaten",    label = "Food eaten",
      good = true },
    { type = "HYPOTHERMIA",  key = "Hypothermia",  label = "Hypothermia" },
    { type = "HYPERTHERMIA", key = "Hyperthermia", label = "Hyperthermia" },
    -- Inferred member spellings begin here (see the note above).
    { type = "ANGRY",         key = "Angry",         label = "Angry" },
    { type = "BLEEDING",      key = "Bleeding",      label = "Bleeding" },
    { type = "BORED",         key = "Bored",         label = "Bored" },
    { type = "CANT_SPRINT",   key = "CantSprint",    label = "Can't sprint" },
    { type = "DEAD",          key = "Dead",          label = "Dead" },
    { type = "HAS_A_COLD",    key = "HasACold",      label = "Has a cold" },
    { type = "HUNGRY",        key = "Hungry",        label = "Hungry" },
    { type = "INJURED",       key = "Injured",       label = "Injured" },
    { type = "NOXIOUS_SMELL", key = "NoxiousSmell",  label = "Noxious smell" },
    { type = "SICK",          key = "Sick",          label = "Sick" },
    { type = "THIRST",        key = "Thirst",        label = "Thirst" },
    { type = "UNCOMFORTABLE", key = "Uncomfortable", label = "Uncomfortable" },
    { type = "WET",           key = "Wet",           label = "Wet" },
    { type = "WINDCHILL",     key = "Windchill",     label = "Windchill" },
    { type = "ZOMBIE",        key = "Zombie",        label = "Zombie" },
}
-- Moodle levels run 0-4; 0 means the moodle is not showing at all.
C.MOODLE_MAX_LEVEL = 4

-- Per-body-part fields, in print order.  Every getter below was verified
-- against client/XpSystem/ISUI/ISHealthPanel.lua, which is vanilla's own wound
-- UI and calls each of them on a BodyPart:
--   getHealth (:590), getBleedingTime (:198), getScratchTime (:304),
--   getCutTime (:652), getDeepWoundTime (:235), getBiteTime (:687),
--   getBurnTime (:246), getFractureTime (:267), getStiffness (:276),
--   getBandageLife (:773), getWoundInfectionLevel (:803).
-- A part is printed only when at least one non-health field is non-zero, so a
-- healthy character shows an empty Injuries block rather than 17 zero rows.
C.INJURY_FIELDS = {
    { get = "getBleedingTime",       label = "bleed" },
    { get = "getScratchTime",        label = "scratch" },
    { get = "getCutTime",            label = "cut" },
    { get = "getDeepWoundTime",      label = "deep" },
    { get = "getBiteTime",           label = "bite" },
    { get = "getBurnTime",           label = "burn" },
    { get = "getFractureTime",       label = "fracture" },
    { get = "getStiffness",          label = "stiff" },
    { get = "getBandageLife",        label = "bandage" },
    { get = "getWoundInfectionLevel", label = "infection" },
}

-- ── Colours ─────────────────────────────────────────────────────────────────
-- A row's colour is a gradient over its BADNESS (0 = healthy, 1 = worst), which
-- Format computes from the value, the range, and goodHigh.  One rule for every
-- row means the player learns the colour language once.
C.COLOR_GOOD    = { r = 0.55, g = 0.90, b = 0.55 }
C.COLOR_WARN    = { r = 0.95, g = 0.85, b = 0.40 }
C.COLOR_BAD     = { r = 0.95, g = 0.45, b = 0.40 }
C.COLOR_HEADER  = { r = 0.60, g = 0.80, b = 1.00 }
C.COLOR_DIM     = { r = 0.70, g = 0.70, b = 0.75 }
C.COLOR_LABEL   = { r = 0.88, g = 0.88, b = 0.90 }
