# Changelog

All notable changes to Fuse a Beast are documented here. Format loosely follows
[Keep a Changelog](https://keepachangelog.com/); the project uses
[Semantic Versioning](https://semver.org/).

## [0.6.0] — 2026-12-23

### Added
- **Guilds.** A shared bank, a shared level, and +4% sanctuary essence per
  level for everyone in it (a doubling at 25). Deliberately a multiplier on the
  idle economy only — combat power stays unpurchasable and the Beastdex stays
  completable solo, so a guild speeds the grind and gives you people to trade
  with without gating content behind having friends. A **Guild Hall** stands
  behind the Arena, because a social system with no address in the world is one
  players forget exists.
- **Bulk fusion.** One tap runs every pair of a species you own. Each pair still
  rolls and is charged separately on the same code path as a manual fusion;
  only the clicking is saved. The Chamber list now leads with *pairs*, since two
  at a time is what the ladder consumes.
- **Three body plans** — treant (no face at all), jelly (translucent bell with
  rippling tendrils) and beetle (armoured charging wedge). Eleven plans across
  six elements, four options each.
- **A horizon.** Twenty-six deterministic islets ring the island; the sea was an
  empty plane that made the place read as a diorama on a table.

### Changed
- **The interface scales.** Most Roblox play is on phones and this HUD was laid
  out in desktop pixels — a 864px nav tray does not fit a handset. One UIScale
  per interface, driven by the smaller viewport axis, so proportions hold
  instead of every panel needing its own breakpoint.

### Fixed
- `GuildService.snapshotFor` ran a blocking DataStore read inside
  `StateSync.buildFull`, which is on the join path — a slow store would have
  held a player's entire first state push behind a web request. It is cache-only
  now and reports `loading` until the warmer pushes the real thing.
- The Guild Hall's walls needed the same correction as the barn's: `lookAt`
  points a CFrame's −Z at its target, so the hub-facing side is −Z. The
  reasoning is now written beside the code rather than rediscovered a third time.

### Tooling
- Installed a Luau toolchain and a check script. Every source file is now
  syntax-verified on each change — 65 files, 0 errors. This is the first part of
  the project that is machine-checked rather than reasoned about.

## [0.5.0] — 2026-12-23

**The retention layer.** Everything here answers one playtest note: *"finished
the game in about an hour, nothing to come back to."* The fusion curve was
fixed in 0.4.1; this is the half that gives a reason to log in tomorrow.

### Added
- **Weekly world events** (`EventConfig`, `EventService`). Six events on a
  rotation, derived from the week number so every server agrees without
  replication and players can see what is coming. Each one bends the world —
  node speed, summon luck, Chamber odds, essence rate.
  - **This unlocks five beasts that were previously unreachable.** BeastConfig
    has carried `event` tags since the first build and nothing ever switched one
    on, so Sunpetal, Blossom Sprite, Pumpkin King, Fireworks Phoenix and the
    Frostfang Alpha — a Secret — existed only in the data file. They are now
    catchable one week in six.
- **Global leaderboards** (`LeaderboardService`). Three OrderedDataStore boards
  — collection entries, strongest beast, ascensions — chosen to reward three
  different ways of playing rather than three flavours of one grind. Rendered
  both in a Ranks panel and on three pillars beside the hub spawn, because a
  board that only exists in a menu is a board nobody reads. Writes are throttled
  and change-gated to protect the DataStore budget profiles depend on; reads are
  cached server-wide. Falls back to this-server-only in Studio, and says so.
- **Player trading** (`TradeService`, `TradeController`). The remotes have
  existed since the first build with nothing behind them. Full handshake: offer,
  both confirm, atomic swap. Any change to either offer clears BOTH
  confirmations, ownership is re-validated at the moment of the swap rather than
  when the offer was made, and everything is removed before anything is added.
  Trade buttons sit beside Duel in the Arena's player list.

### Changed
- The Sanctuary panel leads with the week's event and a countdown.
- `MonetizationService`, `EssenceService` and `NodeService` multiply the event
  modifier into their own numbers by asking `EventService`, so there is no boot
  ordering problem and no state to keep in sync.

## [0.4.0] — 2026-09-02

### Added
- **The Beast Barn**, a tycoon building at the back of every sanctuary. Pitched
  roof, white trim, open doors, hay bales, paddock fence, warm light inside.
  Every other landmark on a plot was a crystal or a slab, so one building that
  is *not* glowing is what makes the glowing ones read as special. It houses
  five more beasts and adds +25% essence, so it is felt everywhere rather than
  only in the display list. Walking up opens the Pets roster.
- Buy-pad `order` now follows cost, so walking the pad rows left to right walks
  you up the upgrade ladder.

### Changed
- **Beasts are animated.** Pieces carry an animation role, phase and swing
  amplitude; legs stride, wings flap, tails sway, heads nod off-rhythm, serpent
  segments carry one travelling wave and wisp shards orbit. Diagonal quadruped
  legs share a phase so the gait reads as a trot; heavy plans swing less, so a
  golem trudges where a bird strides. Idle motion never fully stops. Cost is
  unchanged — the same single pass that already rebuilt every part's CFrame.
- **Beasts look better.** `Build.part` gained wedge support, so beaks, ears,
  horns, fins, wings and wisp shards taper instead of ending in slabs.
  Quadrupeds and avians gained counter-shaded undersides; quadrupeds gained
  paws and a bright tail tip that makes the sway readable at distance.
- **Buttons read as buttons.** `Theme.panelLight` was doing double duty as a
  panel tint and a neutral button fill, so half the menu was nearly the same
  colour as the surface behind it. It is now a dedicated button fill, and every
  pressable control gained a heavier outline, a gradient, a hard shadow and a
  light rim along its top edge. Nav buttons are larger and sit on a dark tray.

### Removed
- Dead `level` parameter on `BeastModelFactory.create` (a v0.1 merge-level
  leftover), an unread `health` field on `ArenaStage`, and a duplicated
  hide-until-bought loop now shared by the Chamber and the Barn.

## [0.3.6] — 2026-08-30

### Added
- **How to Play card on a player's first ever join.** Five steps covering the
  loop, with a close box top-right and a LET'S GO button — the game runs behind
  it, so it is a card and not a gate. The seen flag lives on the profile, so it
  follows the player across devices and never shows twice; the remote is a
  one-way latch, so a hostile client can at worst skip its own tutorial. A `?`
  beside the resource bar reopens it.

## [0.3.5] — 2026-08-30

### Added
- **Ten Arena bosses**, up from five: Thornmother, Glacier Titan, Emberwing
  Tyrant, Duneshaper and The Unmade. All six elements appear and no two
  consecutive rungs share a body plan. The top rung is pitched just inside what
  a maxed roster can beat — The Unmade takes eight clean hits to drop while
  needing eight to drop you, so it comes down to crits and element advantage.

### Changed
- **Hybrid fusion outcomes are now explicit bands**: 70% hold the better
  parent's rarity, 20% jump one tier, 10% jump two. The band is picked *before*
  the roll so the Chamber asks for an exact rarity — otherwise the weighted
  rarity table drifts the real odds away from the advertised ones. Chamber luck
  shifts weight into the upgrade bands, capped so an upgrade is never the likely
  outcome. The preview shows all three percentages.
- Boss model scale grows more gently so the tenth rung isn't absurd.

## [0.3.4] — 2026-08-30

### Changed
- **The Fusion Chamber can never hand back a downgrade.** Hybrid fusion rolled
  unconstrained, so feeding it two Epics could return a Common — you paid
  essence and two creatures for something worse. Now the roll is floored at the
  better parent's rarity, and the offspring inherits the **higher** parent
  variant rather than the lower. Those two together are a proof, not a check:
  both multipliers are at least each parent's, so power and health are too.
  - Where no beast at that rarity exists for the pair's elements, the variant
    is topped up to cover the gap — capped at one tier, so a near miss is
    compensated but two Secrets can't launder a Common into a Rainbow.
  - If even that can't reach the floor, the fusion is refused and refunded
    instead of returning something weaker.
- The Chamber preview now states the guaranteed floor before you commit, and
  notes that a failed variant roll returns one beast unchanged.

## [0.3.3] — 2026-08-30

### Fixed
- **The Arena was a UI panel, not a fight.** Bosses existed only as numbers —
  never built, never spawned — so your pet stood motionless next to nothing
  while a HUD panel resolved the battle, and the player stayed on their own plot
  where they couldn't even see that.

### Added
- `ArenaStage`: the physical presentation of one battle. Fighters square up,
  the attacker lunges, the defender flinches on contact, impacts burst and
  damage numbers float off — crits and element advantage each read differently.
  Health bars sit over the creatures taking the hits. The loser topples and
  dissolves.
- **Bosses have bodies.** Each of the five is hand-assigned a body plan — slab
  golem, coiling serpent, brawler, raptor, then something barely there — built
  at boss scale in a darkened, ember-lit palette.
- Players are moved ringside for the fight and sent home afterwards.

`BattleService` still decides every outcome; the stage is told what happened and
shows it, so combat stays server-authoritative.

## [0.3.2] — 2026-08-30

**Second playtest pass — scale and light.**

### Changed
- **Plots are 150 studs** (was 108) on a wider ring, with the altar, chamber,
  node positions and pad rows spread to match and habitat radius up to 46.
  Nodes moved out to hug the side walls so the middle of the sanctuary stays
  open.
- **Twilight sky.** A bright midday sky is the worst backdrop for a game built
  out of neon. Now 19:24 violet twilight with stars, lit by ambient rather than
  sun brightness so nothing is harder to see. No skybox textures required.
- **Stopped the blowout.** Bloom threshold 1.1 → 1.9 so only emissive surfaces
  glow instead of the whole frame; exposure pulled back; sun-ray glare off.
  Buy-pads became dark tiles inside a thin neon frame instead of 19×19 neon
  faces. Removed 72 wall-cap PointLights that exceeded what Roblox renders.
- **Label distances.** Every billboard rendered to 220 studs, stacking dozens of
  names into unreadable soup. They now fade at a distance matched to what they
  name.

## [0.3.1] — 2026-08-30

**First playtest pass.** Everything here comes from playing 0.3.0 and writing
down what was confusing, invisible or unrewarding.

### Fixed
- **The Altar upgrade ladder was unreachable.** The nav rebuild in 0.3.0 dropped
  the Altar, Ascend and Collect buttons while the remotes stayed live, so altar
  levels and Ascension could not be bought at all. New **Sanctuary** panel
  restores all three and shows level, rate, upgrade cost, Ascension requirement
  and habitat capacity.
- **The Chamber never showed what a fusion costs** — it just failed quietly when
  you could not afford one. The price now mirrors the server formula, shows
  against your balance, and rides on the FUSE button.

### Changed — Pacing
- The Fusion Chamber is now buy-pad **one at 250 essence** (was pad two at 900).
  Fusing two beasts is the game; it has to be reachable in the first couple of
  minutes.
- Habitat space is pad two, and the base allowance rises 4 → 6 with a wider
  wander radius.
- Buy-pads are 15×15 on raised plinths and wrap into rows of six instead of
  eleven crammed across the plot. They show an abbreviated cost and light up
  gold when affordable.

### Changed — Feel
- **Essence orbs are worth something.** An orb's value was the plot rate split
  evenly across displayed beasts, so every beast you added made every orb
  smaller. An orb is now worth what the *dropping beast* contributes, scaled by
  its rarity and variant — and it looks the part: bigger, variant-tinted,
  sparkling with value.
- Pickups fly to their owner inside 16 studs and pop a floating **+N** where
  they were taken. Touch and magnet share one guarded credit path.
- **Every species has its own silhouette.** All 68 beasts shared one quadruped
  body with jittered dimensions. Each now resolves to a body plan — quadruped,
  serpent, avian, golem, wisp or brute — from its primary element, with a
  per-species hue nudge. Legendary+ always takes the more dramatic plan.
- Lighting gains bloom, a colour grade and sun rays; plots gain scattered trees,
  rock clusters and lit wall capstones; the HUD's bare numbers became framed
  chips; nav buttons became glyph-over-label.

## [0.3.0] — 2026-08-30

**Beasts became the currency of the game.** Fusing raw shards made creatures
disposable; now you catch them and combine *them*, so every beast matters.

### Added — Core loop
- **Fusion Chamber** (`FusionChamberService`): combine two owned beasts. Same
  species + variant rolls a variant upgrade; two different species produce a
  hybrid rolled from their combined elements. A failed variant fusion returns
  one beast, so it costs one rather than two.
- **Variants** (`VariantConfig`): Normal → Shiny → Golden → Rainbow → Void, each
  multiplying combat power and sanctuary essence output, with falling upgrade
  odds. Endless progression that costs no new content.
- The Altar is now a **Summoning Altar**; `FusionService.rollFromElements` is
  shared with the Chamber so drop rates can never drift between them.

### Added — Pets & combat
- `PetService`: your active beast follows you and is your Arena fighter.
- `BattleService`: a five-boss PvE ladder (always available so solo players are
  never blocked) plus consensual duels, with crits, element advantage and
  damage variance so upsets are possible. Losing still pays; beasts are never
  lost.
- `BattleController`: live health bars, rolling hit log, duel prompt.

### Added — Presentation
- `Theme` + `Components`: chunky tactile UI system (thick strokes, hard offset
  shadows, press feedback) replacing the flat dashboard look.
- UIController rebuilt with seven panels; the Chamber previews its outcome
  before you commit, which is how the variant/hybrid distinction is taught.
- `AmbienceService`: altar crystals breathe, motes orbit, node crystals bob,
  arena pillars pulse — all from one shared Heartbeat pass.
- Variants recolour, sparkle and glow in-world.

### Changed
- Profile v2 with a forward-only, idempotent `Migrations` module; v1 saves fold
  old merge levels back into copies rather than losing them.
- Monetisation reworked: time, convenience, luck and looks only, with a cosmetic
  gem sink and an explicit rule that Arena power is never purchasable.
- Removed the uncompletable "visit another sanctuary" daily.

## [0.2.0] — 2026-08-30

**The 3D pivot.** v0.1 was a mobile idle game that happened to run on Roblox —
a category error, since on Roblox the 3D space *is* the game. The fusion engine
and full backend are unchanged; they now sit inside a sanctuary tycoon players
walk around.

### Added — World
- `PlotConfig`: island/plot layout, node positions, tycoon upgrade ladder,
  pickup caps, and the rarity→physical-size/glow mapping.
- `WorldBuilder`: procedurally generates the island, sea, central Hub, Arena ring
  and paths at server start; sets dusk lighting and atmosphere.
- `PlotBuilder`: builds a sanctuary — ground, walls, Fusion Altar with orbiting
  element motes and a ProximityPrompt, element node structures, tycoon buy-pads,
  entrance nameplate.
- `BeastModelFactory`: builds creatures from primitives with deterministic
  per-species variation. **Rarity is physical** — scale and glow radius grow with
  rarity so status is visible across the island.

### Added — Gameplay services
- `PlotService`: island build, per-player plot assignment, progression applied to
  geometry, teleport home, Altar prompt binding, clean release.
- `PickupService`: physical shard/essence collectibles, owner-only collection,
  per-plot cap, one shared animation loop.
- `NodeService`: unlocked nodes eject shard pickups on a tier-scaled, staggered
  interval.
- `BeastService`: displayed beasts spawn as wandering creatures that drop essence
  orbs; new discoveries auto-join the sanctuary when a slot is free; altar
  materialisation burst.
- `TycoonService`: owner-only buy-pads that charge essence and physically unlock
  nodes, node tiers and habitat capacity.

### Changed
- Online shards now come from physically collecting node drops; passive shard
  accrual is reserved for offline catch-up, so both play styles are rewarded.
- The fusion panel opens by walking to your Altar, rather than always being on
  screen.
- Habitat capacity is the single source of truth for display slots (tycoon
  purchases + gamepass bonus).
- Social model chosen: **safe sanctuaries + Arena competition** (no raiding), to
  avoid the griefing that churns players out of steal-'em-up games.

### Added — Design
- UI redesign mockups and design tokens under `design/`.

## [0.1.0] — 2026-07-17

First playable — the polished core loop, built to be launched and then iterated
on weekly (per the "ship a great loop, then add content" strategy).

### Added — Design & research
- Market research + gap analysis across the 2026 Roblox economy; ranked 20+ ideas
  by expected ROI and selected **Fuse a Beast** (`docs/MARKET_RESEARCH.md`).
- Complete Game Design Document, Technical Architecture, Optimization Review, and
  Installation guide (`docs/`).

### Added — Server
- Two-phase service bootstrap with a shared registry (no circular requires).
- `DataService` with pluggable, session-locked persistence
  (`DataStoreBackend` + in-memory `MockBackend`), schema reconciliation, autosave,
  and `BindToClose` flush.
- `EssenceService`: idle essence + shard generation, **offline earnings**, Altar
  upgrades, Ascension (rebirth), Sanctuary display boost, starter kit for new
  players.
- `FusionService`: server-authoritative discovery roll (eligibility × recipe bias
  × luck), first-discovery rewards, loud result replication.
- `CollectionService`: Beastdex, display slots, merge-for-power, dex milestones.
- `CurrencyService`: single choke point for all currency/shard mutations with
  atomic spends, clamping, and batched shard grants.
- `QuestService` (deterministic daily quests + achievements/badges),
  `DailyRewardService` (7-day login streak).
- `MonetizationService`: gamepass ownership, idempotent `ProcessReceipt`, timed
  boosts, derived multipliers, VIP daily gems, Premium perks, live-event gating.
- `AnalyticsService`: safe wrapper over Roblox AnalyticsService with the funnel /
  economy event taxonomy.
- `ServerNet`: hardened remote wrapper (per-player rate limiting + profile guard +
  pcall isolation).

### Added — Client
- Observable `ClientState` store; UI is a pure function of server snapshots.
- Code-built mobile-friendly UI: resource bar, Fusion panel, Beastdex, Quests,
  Shop, bottom nav.
- `EssenceController` (smooth predicted counter), `NotificationController`
  (toasts), `FusionController` (discovery popup).

### Added — Content
- 6 elements, 68 beasts across 7 rarities (Common → Secret, incl. event-gated),
  signature recipes,
  6 gamepasses, 7 developer products, 7 daily quests, 7-day login streak,
  7 achievements.

### Added — Assets pipeline
- Optional `icon`/`model` asset-id hooks on beasts and `icon` on elements; the
  Beastdex auto-renders a portrait when a beast has an `icon`, else falls back to
  the code-built color placeholder. Full manifest in `docs/ASSETS.md`.

### Fixed (pre-release review passes)
- Remote container name collision that made server→client remotes unreachable.
- Offline/tick shard grants no longer fan out into thousands of state pushes
  (batched into a single push).
- New players receive a starter kit so the first fusion happens within seconds.

[0.1.0]: https://github.com/LouiL21/ChatGPTPowerToys/tree/claude/roblox-game-research-dev-eealuv/fuse-a-beast
