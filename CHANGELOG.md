# Changelog

All notable changes to Vitals Readout are documented here.

> **A "release" here is a git tag on the public repo, not a Workshop distribution.** The mod
> lives at https://github.com/rodmen07/vitals-readout-pz (public since 2026-08-16) and is not on
> the Steam Workshop — it is installed locally by `deploy.ps1`, and whether it goes further than
> GitHub remains an open owner question. A tagged version below means "this exact tree was
> verified in game and frozen", nothing more. There is deliberately no `[0.1.0]` heading: that
> number was stamped on the moving dev tree and never frozen at any commit, so the first tag
> starts at 0.2.0 rather than making `0.1.0` mean two different trees.

## [Unreleased]

### Added

- **An install section in the README.** Since 2026-08-16 the README is a public landing page,
  and it told a visitor everything except how to install the mod. Manual steps now lead the
  page: the four payload items (`mod.info`, `poster.png`, `42\`, `common\`) copied into
  `%USERPROFILE%\Zomboid\mods\vitals_readout`, replace-never-merge on update, dev files left
  out — the same tree `deploy.ps1` produces, verified by executing the written steps literally
  into a scratch directory and diffing the result against a real deploy (`diff -r` clean).
  A new unit test (`tests/test_readme_install.lua`) holds the section's destination path and
  payload list equal to what `deploy.ps1` actually copies — both sources read fresh on every
  run, so a payload rename or a moved mods folder fails the gate instead of silently stranding
  the public instructions. The Development section now also names what the checks need:
  luacheck plus a lua interpreter (without lua, `check.ps1` *skips* the suites with a warning),
  and a PZ install for loadcheck's engine cross-checks, which **fail hard rather than skip**
  without one (deliberate, documented in the check itself; `VITALS_PZ_LUA` points them at a
  non-default install path).

- **The full moodle set, with the game's own status names** (owner direction 2026-08-16: "add
  status effects from positive and negative moodles"). The moodle block grows from the 11 members
  the engine's Lua references to all 26 moodles the engine's translation file names
  (`shared/Translate/EN/Moodles.json`): Angry, Bleeding, Bored, Can't sprint, Dead, Has a cold,
  Hungry, Injured, Noxious smell, Sick, Thirst, Uncomfortable, Wet, Windchill and Zombie join the
  list. Each row now shows the game's per-level status name — "Hungry - Peckish",
  "Bleeding - Massive Blood Loss" — fetched exactly the way vanilla's health panel does
  (`getText("Moodles_<Name>_lvl<level>")`, ISHealthPanel.lua:472), falling back to the plain
  label when the translator is unavailable or echoes the key (some moodles genuinely lack levels:
  CantSprint has only lvl1, Dead and Zombie only lvl4). The 15 new member spellings are inferred
  from the translation keys by the rule the verified 11 obey and are resolved through the same
  pcall guard as every stat — a member this build lacks yields no row, never an error. No effect
  numbers are shown anywhere: the file carries none (nothing like "-20% melee damage"; those
  numbers live in Java), so the game's words are the whole deliverable, per the no-invented-claims
  doctrine. `loadcheck` now holds `C.MOODLES` equal to the translation file's set in both
  directions, so a moodle the game adds or renames fails the gate instead of silently drifting.
- **Public GitHub repository** (owner decision 2026-08-16, superseding the 2026-08-15 stay-local
  decision): the mod now lives at https://github.com/rodmen07/vitals-readout-pz under the MIT
  license, matching the sibling project's precedent. Both `mod.info` files gained a `url=`
  line. Distribution beyond GitHub (Workshop, poster art) remains undecided; the repo is the
  backup-and-visibility channel, and `check.ps1` remains the whole gate -- there is no CI yet.
- **Six new rows, every getter verified against the 42.20.2 tree.** Condition gains the common
  cold (`getBodyDamage():getColdStrength()`, 0–100 per vanilla's own debug slider, high-is-bad per
  the engine's own `setHasACold` coupling), the hidden catching-a-cold accumulator
  (`getCatchACold()`), and active antibiotics (`player:getReduceInfectionPower()`, the value
  vanilla's health panel prints as "Antibiotic level", hidden at zero). Environment gains core body
  temperature in Celsius with its measured trend, plus air temperature and the wind-applied
  "feels like" — the gap between those two is wind chill as the engine computes it. All three read
  the thermoregulator (`getBodyDamage():getThermoregulator()`), the chain vanilla's climate debug
  uses.
- **Rangeless rows.** A def may declare `rangeless = true`: the readable tree offers NO bounds for
  the value, and the mod says so instead of inheriting the old silent 0..1 fallback — which would
  have drawn a fake bar in a fake colour. A rangeless row prints the exact number (and its rate),
  draws no bar, claims no colour, and "hide healthy zeros" falls back to whether the printed number
  rounds to zero. Guarded both ways: a non-stat def must carry bounds or the flag, and a fake range
  in the snapshot is asserted absent.

### Fixed

- **The Moodles block had no section toggle — the only rendered block a player could not turn
  off** (QA adversarial pass, 2026-08-17). The options page builds one tickbox per declared group
  plus the generated injuries block, but the generated moodle block — since the 26-moodle
  expansion the largest possible block in the panel — was never added to that list, while the
  page's own description promised "Which blocks the panel draws. Turn off what you don't read."
  The visibility plumbing existed end to end (`GROUP_VISIBLE.moodles`, honoured by the model
  builder); only the tickbox was missing, so the option was unreachable rather than broken.
  Fixed by listing the moodle block on the page (before Injuries, the order the panel draws
  them), and guarded against recurrence: `loadcheck` now registers the page against a stub of
  the documented `PZAPI.ModOptions` surface and holds the section toggles equal to
  `GROUP_VISIBLE` in both directions — a future generated block without a toggle, or a toggle
  with no block behind it, fails the gate — plus a behaviour test proving the moodle toggle
  actually removes and restores the block, not merely that a control exists.
- **Two note strings shipped an em dash the mod's own doctrine calls unproven.** The moodle
  separator is an ASCII hyphen and the temperature suffix is " C" precisely because nothing has
  proven PZ's Small font renders an em dash or a degree sign — yet "Nothing to show — enable a
  section…" and the row-budget note "+N more rows — panel is at the screen edge" both carried
  one, drawn in exactly that font at exactly the moments that matter (empty panel, full panel).
  Both now use the ASCII hyphen, and a unit test pins every mod-authored note string to ASCII
  across all three note-producing paths (engine-provided status names stay exempt: they are the
  game's own text).
- **The row-budget note's singular branch ("+1 more row") was unreachable dead code, and the test
  named for it never tested it.** Truncation keeps `maxRows − 1` content rows, so the smallest
  possible overflow already drops two rows — the one that did not fit plus the one the note
  displaced. The branch is removed rather than kept as decoration, and the replacement test pins
  the real invariant: the tightest overflow reports "+2 more rows".

- **"Food eaten" (Well Fed) coloured progressively BAD as it rose — the one moodle where rising
  is good.** The block coloured every row by level/4 on the stated premise that "a moodle showing
  at all is bad news by definition"; that premise was false the whole time `FOOD_EATEN` was in the
  list, so a well-fed character drew a red-tinted row for the best nutrition state in the game.
  Same defect class as the macro colours (a confident judgement the evidence does not support),
  caught by reading the engine's own level names, not by the tests — which cannot see that
  red-for-good is wrong. A moodle is now classified positive ONLY on the strength of its own
  level names; FoodEaten (Satiated / Well Fed / Stuffed / Full to Bursting — no negative language
  at any level) is today's whole set, it renders GOOD at every level, and a test pins that the
  set stays exactly that size until evidence widens it.

### Confirmed absent (searched for, not found, recorded so nobody searches twice)

- **The moodle list is complete, not partial** *(superseded 2026-08-16 by the expansion above:
  the translation file turned out to name the full 26-moodle set with per-level display names,
  which is exactly the "real reference in the readable tree" the original note said adding more
  would need — so the 15 extra members are now declared as guarded inferences rather than left
  out as guesses)*. The facts stand: an exhaustive sweep found exactly 28 `MoodleType` references
  in the whole tree, the distinct member set is precisely the 11 first shipped, and there is no
  enumeration API — the only non-`getMoodleLevel` method vanilla ever calls on a Moodles object
  is the void `Update()`. What changed is the conclusion drawn from them.
- **No body-temperature threshold exists in the readable tree** — not even a 36.5. Core temp is
  therefore rangeless and neutral; the hypo/hyperthermia moodle levels carry the judgement.
- **No overall body-wetness getter exists on BodyDamage** (only the per-thermal-node ones), and
  infection remains boolean-only on that surface.

## [0.2.0] — 2026-08-16

Everything below shipped together as the first tagged version, all of it verified in game before
the tag was cut.

### Added

- **The mod.** A read-only Build 42 HUD showing exact values behind the moodles: needs, nutrition,
  condition, mind, environment, and a line per wounded body part, each with a measured rate of
  change per in-game hour and an optional time-to-limit. Seven client modules with engine access
  confined to `Data` and `HUD`; `Constants`, `Rates` and `Format` are pure Lua over plain tables and
  run under stock lua5.1 with no game mock.
- **A bar behind every value.** Bar *length* is position-in-range; bar *colour* is how bad that is.
  They are deliberately separate — endurance at 76% draws three-quarters full **and** green, where
  colouring by length alone would call a nearly-full stat nearly-empty.
- **`tests/loadcheck.lua`**, covering the two failure classes the unit tests structurally cannot: a
  load-time error (PZ loads client Lua alphabetically, and a throwing file silently takes every
  later file with it) and a misspelled accessor in `Data` (every engine call is `pcall`-wrapped, so
  a bad getter degrades to a missing row rather than an error).
- **A guard against `%` in any mod-options label.** Vanilla runs option names through
  `Translator.getText` → Java `String.format`, so a label reading `(%)` makes the engine parse `%)`
  as a format conversion and throw `UnknownFormatConversionException` — caught and logged, never
  fatal, so the page still renders and the only symptom is a stack trace per load.
- **Clamp-policy assertions**, including the case neither in-game screenshot could produce: a panel
  taller than the screen pins its top at y=0, keeping the title, rather than scrolling the header
  off to reveal the tail. `heightFor(71, 16)` = 1172px on a 1080px screen, so the case is reachable
  arithmetic rather than a hypothesis.
- **A version-identity guard.** `C.VERSION`, both `mod.info` `modversion` values and both
  `pzversion` values must agree, and the agreed version is asserted to survive into the string
  `formatTitle` produces. The panel title exists to answer "which build is loaded"; a drift makes it
  answer wrongly, which is the one lie this mod can tell that looking at the screen never catches.
- **An engine cross-check for every declared stat.** The 24 `CharacterStat` names are verified
  against vanilla's own `ISStatsAndBody.lua` rather than against this project's test stub — the stub
  *defines* `CharacterStat`, so checking against it would only prove the fixture agrees with itself.

### Changed

- **Column layout is derived from the right edge**, with the bar taking the remainder, so enabling
  an optional column shrinks the bar instead of pushing the last column off the panel. The previous
  fixed left-to-right offsets left a dead gap after short labels and had no idea how wide the panel
  was.
- **The ETA column is off by default.** It competes with the bar for the same space and
  "max in 19.3h" on every row is a column nobody acts on. Its options label says that enabling it
  narrows the bars.
- **Default position is the bottom-right corner**, where a status HUD belongs and where this one got
  dragged anyway.
- **Nutrition macros and body weight carry no colour judgement.** Carbs, lipids, proteins and weight
  render in the plain label colour with their bar lengths intact. No healthy band for any of them
  exists in the readable 42.20.2 tree: vanilla shows players no macro number at all, the weight
  traits' definitions carry only `XPBoosts` and exclusivity with no kg boundary, and a character
  observed at 100% body health carried Carbs −31 and Lipids −3 — so negative macros are normal and
  neither sign nor range-position indicates health. Calories keeps its judgement; it is the store
  starvation keys on.

### Fixed

- **The panel could be dragged off screen.** The clamp fired only on a height change, so growth off
  the bottom was handled but dragging off the bottom was not — and dragging a HUD into a corner is
  the normal thing to do.
- **Depleted macros drew calm green bars.** Briefly fixed by marking them "higher is better", then
  fixed properly by removing the judgement entirely once the evidence showed there is no band to
  judge against.

### Removed

- **The `goodMid` badness mode.** It scored badness as distance from the middle of a def's range,
  which declared 80 kg peak health on the authority of a debug slider's bounds and nothing else. It
  had exactly one user, and a facility whose only user was an invented threshold is an invitation to
  invent another. A test pins that a stray `goodMid` key now falls through to the default reading
  rather than being honoured.

## Known limitation of this file

There is **no automated guard tying a shipped-Lua change to an entry here.** auto_pilot enforces
that in CI by diffing the branch against its base; this repo has no CI, and `loadcheck` reads the
working tree rather than a diff, so it cannot ask "did Lua change without CHANGELOG changing".
What is guarded is only that this file exists and still has an `[Unreleased]` section. The
original deferral said closing the gap was "worth doing if this repo ever gains a remote" — the
remote exists as of 2026-08-16, so the condition is met and whether to add CI to the public repo
is now a recorded open owner decision rather than a hypothetical. Until that decides, the guard
stays existence-only and says so.
