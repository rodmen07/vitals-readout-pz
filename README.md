# Vitals Readout

A Project Zomboid **Build 42** client-side HUD that shows the exact numbers behind
the moodles.

Moodles tell you that you are "Hungry". They do not tell you that hunger is at
62.4%, climbing 6.2 points per game hour, and will hit maximum in nine hours.
This shows that, for every stat the engine tracks.

Press **F7** to show or hide. Configure it under **Options > Mods > Vitals Readout**.

---

## Install

Grab the repo (clone it, or **Code → Download ZIP** on GitHub and unzip), then
copy these four items into `%USERPROFILE%\Zomboid\mods\vitals_readout` (create
that folder if it does not exist):

- `mod.info`
- `poster.png`
- `42\`
- `common\`

**Updating an existing install?** Delete the old `42\` and `common\` folders
first instead of copying over them. PZ loads every `.lua` it finds in the mod
folder, so a file renamed between versions would otherwise survive as a stale
copy and be loaded alongside its replacement. Replace, never merge.

The rest of the repo — `tests\`, `check.ps1`, `deploy.ps1`, `.luacheckrc`, the
docs — is development tooling the game has no use for; leave it out.

Then enable **Vitals Readout** in-game under **Mods** and press **F7**.

Working from a checkout on Windows? `.\deploy.ps1` from the repo root performs
exactly these steps (including the delete-first) for you.

---

## What it shows

| Section | Contents |
|---|---|
| **Needs** | Hunger, thirst, fatigue, endurance |
| **Nutrition** | Calories, carbs, lipids, proteins, body weight |
| **Condition** | Overall body health, carry weight, pain, sickness, food sickness, poison, zombie infection, zombie fever, the common cold, the hidden catching-a-cold meter, active antibiotics |
| **Mind** | Panic, stress, boredom, unhappiness, anger, morale, sanity, idleness |
| **Environment** | Wetness, temperature, core body temperature, air temperature, wind-chill "feels like", discomfort, intoxication, nicotine withdrawal, fitness |
| **Moodles** | The exact 0–4 level of every active moodle (heavy load, endurance, tired, pain, panic, stress, unhappy, drunk, food eaten, hypothermia, hyperthermia) |
| **Injuries** | Per wounded body part: health, bleed, scratch, cut, deep wound, bite, burn, fracture, stiffness, bandage life, wound infection |

Every row draws a **bar** behind its value. Bar *length* is how much is there;
bar *colour* is whether that is good news. Those are deliberately separate:
endurance at 76% draws a bar three-quarters full **and** green, where colouring
by length alone would call a nearly-full stat nearly-empty.

Rate-tracked stats also get a **rate column** (change per in-game hour), and an
optional **ETA column** (time until the stat reaches its upper or lower limit).
The ETA is **off by default** — it competes with the bar for the same middle
space, and "max in 19.3h" on every row is a column nobody acts on. Turning it on
visibly narrows the bars, which is the honest trade rather than a hidden one.

Columns are measured inward from the right edge and the bar takes the remainder,
so enabling a column shrinks the bar instead of pushing anything off the panel.
On a panel too narrow to hold a meaningful bar, the bars simply stop being drawn.

Sections are individually toggleable; the panel shrinks to whatever is left.
`Mind` and `Environment` are off by default because most players do not want
seventeen extra lines on screen at all times.

Some rows carry **no bar and no colour on purpose** — core temperature, the
catching-a-cold meter, antibiotics. The readable game tree offers no bounds and
no healthy band for those values, so the mod prints the exact number (and its
trend) and declines to dress it in a judgement it would have had to invent.

The mod is **read-only**. It never writes to your character, queues an action,
or sends anything to a server. Nothing it does can alter a save.

## Options

Under `Options > Mods > Vitals Readout`:

- **Show HUD when the game starts**
- **Lock position** — freezes the panel *and* makes mouse clicks pass through it
- **Hide healthy zeros** — omits pain/poison/fever-type rows while they are at 0
- **Show a bar behind each value** / **Show rate of change** / **Show time until
  limit** (the last narrows the bars, and says so on its own label)
- **Background opacity**, **panel width**
- **Sample every N frames** — responsiveness vs. work per frame
- **Rate averaging window** — in quarter game hours
- **Toggle key** — default F7

Saving the options screen retunes the running HUD on the next frame. No reload.

---

## Layout

```
vitals_readout/
├── mod.info                  root manifest (B41-style discovery)
├── poster.png
├── 42/                       the Build 42 payload
│   ├── mod.info
│   ├── poster.png
│   └── media/lua/client/
│       ├── VitalsReadout_Constants.lua   declarative stat table + tunables
│       ├── VitalsReadout_Data.lua        the only file that touches the engine
│       ├── VitalsReadout_Rates.lua       slope fitting, ETA arithmetic (pure)
│       ├── VitalsReadout_Format.lua      snapshot -> rows to draw (pure)
│       ├── VitalsReadout_HUD.lua         ISPanel; draws rows, decides nothing
│       ├── VitalsReadout_Options.lua     PZAPI.ModOptions page
│       └── VitalsReadout_Main.lua        events, sampling loop, keybind
├── common/                   shared assets (empty; B42 layout placeholder)
├── tests/                    lua5.1 unit tests, no game required
├── check.ps1                 luacheck + tests
└── deploy.ps1                copy into ~/Zomboid/mods/
```

### The one architectural rule

Engine access lives in `Data` and `HUD`. Everything else is pure Lua over plain
tables — no game globals at load or at run.

That is why `tests/run.lua` uses **no PZ mock at all**: `Constants`, `Rates` and
`Format` are `dofile`d straight into stock lua5.1 and exercised for real. A
formatting or rate bug found in game is reproducible in a test without launching
the game. If a *unit test* ever needs to stub `getPlayer()`, logic has leaked out
of the pure layer and the fix is to move it back, not to grow a mock.

`tests/loadcheck.lua` is the deliberate exception and a different job. It stubs a
minimal engine, loads **all seven** modules in the alphabetical order PZ uses,
and drives one real snapshot through `Data` into `Format`. It exists for two
failure classes nothing else catches:

- **A load-time error.** A file that throws while loading takes every
  alphabetically-later file with it, silently. luacheck parses but does not
  execute, so `UIFont.Small` at file scope is invisible to it.
- **A misspelled accessor in `Data`.** Those calls are all inside `pcall`, which
  is right for robustness and awful for feedback — a wrong getter name degrades
  to "that row is missing" instead of an error. Asserting the expected ids are
  present makes it loud.

---

## Development

```powershell
.\check.ps1              # luacheck + lua5.1 unit tests + load check
.\deploy.ps1 -Check      # check, then copy into ~/Zomboid/mods/vitals_readout
```

`deploy.ps1` replaces the `42/` and `common/` payloads rather than merging, so a
renamed file cannot leave a stale copy behind for PZ to load alongside the new one.

### What the checks need

- **luacheck** and a **lua** interpreter on `PATH` (`check.ps1` falls back to
  `C:\Program Files (x86)\Lua\5.1\lua.exe`; the mod targets PZ's embedded
  Lua 5.1). Without lua the script **skips** both test suites with a warning
  rather than failing — read its output, not just its exit code.
- **A Project Zomboid install**, for `tests/loadcheck.lua`'s engine
  cross-checks. It reads the game's own Lua from
  `D:/SteamLibrary/steamapps/common/ProjectZomboid/media/lua` by default; set
  `VITALS_PZ_LUA` to your install's `media/lua` if it lives elsewhere. Without
  one, loadcheck **fails hard rather than skipping** — deliberate, because
  "the authority was unreadable so we passed" is the fail-silent shape that
  check exists against. If you cloned this without owning the game, expect
  `check.ps1` to be red: the pure unit tests (`tests/run.lua`) are the part
  that can pass anywhere.

Lint config is `.luacheckrc`. Note that **211 (unused local) is deliberately not
suppressed** — in a PZ mod an unused local is usually a load-time snapshot of a
constant that the options page mutates at runtime, which is a real bug that
suppressing 211 hides.

---

## B42 API notes

Recorded here because B42 changed these out from under B41 mods and the details
were read out of the 42.20.2 install rather than remembered. Paths are relative to
`ProjectZomboid/media/lua/`.

### Stats are one enum-keyed accessor now

The whole `getHunger()` / `getThirst()` / `getFatigue()` family is **gone**.
B42 has a single accessor keyed by a `CharacterStat` enum:

```lua
local v   = player:getStats():get(CharacterStat.HUNGER)
local id  = CharacterStat.HUNGER:getId()
local lo  = CharacterStat.HUNGER:getMinimumValue()
local hi  = CharacterStat.HUNGER:getMaximumValue()
```

The 24 members, from `client/DebugUIs/DebugMenu/General/ISStatsAndBody.lua`
(vanilla's own debug panel, and therefore the authoritative list):

```
HUNGER  THIRST  FATIGUE  ENDURANCE  FITNESS  INTOXICATION  ANGER  PAIN
PANIC   MORALE  STRESS   NICOTINE_WITHDRAWAL  BOREDOM  IDLENESS  UNHAPPINESS
SANITY  DISCOMFORT  WETNESS  TEMPERATURE  SICKNESS  ZOMBIE_INFECTION
ZOMBIE_FEVER  FOOD_SICKNESS  POISON
```

Because each member reports its **own** min and max, ranges never need
hard-coding. Ranges genuinely differ per stat — hunger is `0..1`, panic is
`0..100`, fitness is `-1..1` — so anything that assumes `0..1` across the board
is wrong for most of them. This mod asks the enum and normalises.

### Nutrition and body damage are plain getters

No range accessors on these, so the literals below (taken from the same debug
panel's slider bounds) are the only hard-coded ranges in the mod:

```lua
player:getNutrition():getCalories()        -- -2200 .. 3700
player:getNutrition():getCarbohydrates()   --  -500 .. 1000
player:getNutrition():getLipids()          --  -500 .. 1000
player:getNutrition():getProteins()        --  -500 .. 1000
player:getNutrition():getWeight()          --    30 ..  130
player:getBodyDamage():getOverallBodyHealth()  -- 0 .. 100
```

### `PZAPI.ModOptions`, in full

From `client/PZAPI/ModOptions.lua`. The complete surface:

```lua
o:addTitle(name)
o:addDescription(text)
o:addSeparator()
o:addTickBox(id, name, value, tooltip)          -- value/getValue: BOOLEAN
o:addSlider(id, name, min, max, step, value, tooltip)
o:addComboBox(id, name, tooltip)                -- items are NOT an argument
o:addMultipleTickBox(id, name, tooltip)
o:addTextEntry(id, name, value, tooltip)
o:addColorPicker(id, name, r, g, b, a, tooltip)
o:addKeyBind(id, name, key, tooltip)
o:addButton(id, name, tooltip, fn, target, a1, a2, a3, a4)
o:getOption(id)                                 -- -> option
PZAPI.ModOptions:create(id, name) / :getOptions(id) / :save() / :load()
```

**The combo box is the trap.** The third parameter is a *tooltip*, not an items
array. Items go in afterwards, through a method on the returned option, and
`getValue()` yields the selected **index**:

```lua
local cb = o:addComboBox("prog", "Program", "pick one")
cb:addItem("Alpha", true)   -- second arg selects it
cb:addItem("Beta")
local index = cb:getValue()
```

Passing an items array as the third argument type-checks, throws nothing,
survives a `pcall`, and renders an **empty dropdown**. A blank combo box is
what that mistake looks like.

**Registration is not safe as a bare file-load side effect.** `PZAPI` is vanilla
client Lua but is not reliably loaded before mod files run: registering inline
works on some launches and silently does nothing on others, leaving no page in
the menus and every option on its compiled-in default. `VitalsReadout_Options`
registers idempotently, retries on `OnMainMenuEnter` / `OnGameStart` / `OnTick`,
and exposes `isRegistered()` so the failure is observable.

### ISUI gotchas

Alpha sits at **opposite ends** of the two drawing families
(`client/ISUI/ISUIElement.lua:1293` and `:1191`):

```lua
self:drawText(str, x, y, r, g, b, a, font)   -- alpha LAST
self:drawRect(x, y, w, h, a, r, g, b)        -- alpha FIRST
```

Swapping them renders fine and is silently the wrong colour.

**Click-through**, from `client/ISUI/ISPanel.lua:49-50`:

```lua
function ISPanel:onMouseDown(x, y)
    if not self.moveWithMouse then return self:isWantMouseEvents() end
```

A panel with `moveWithMouse = false` that does not want mouse events returns
false and the click falls through to the world. That is the whole mechanism
behind "Lock position": locked is not merely undraggable, it is transparent to
the mouse.

### Rates must use game time

`getGameTime():getWorldAgeHours()` is the monotonic in-game clock
(`shared/Foraging/forageSystem.lua:875`). Rates measured against real time would
change when the player pressed fast-forward, which would describe the UI rather
than the character.

---

## Compatibility

- **Build 42** (developed against 42.20.2). Not B41-compatible — the stat API
  it is built on does not exist there.
- **Client-side and read-only.** Nothing is sent to a server. It has not been
  tested on a hosted server; it should be inert there, but the `mod.info` does
  not claim multiplayer support until that has actually been checked.
