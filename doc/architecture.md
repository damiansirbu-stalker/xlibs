# xlibs Architecture

Shared utility library for STALKER Anomaly Lua modding. It is Lua over the game's globals, with LuaJIT ffi only in xfs and xnet for the Windows file and HTTP calls.

---

## Invariants

- **Primitives only.** xlibs is a library of primitives. Code that two mods happen to share does not belong here for that reason alone.
  A primitive is one engine or Anomaly mechanism, one data structure or one algorithm behind one call. It adds a guard, a meaning or a build probe to what it wraps (`doc/standards/stalker-code-standard.md`, Engine use).
  Its constants are engine-level facts that cut across mods, such as `xcombat.WEAPON_RANGES` and `xlevel.DANGER_TIER` (`doc/standards/stalker-code-standard.md`, Structure).
  It holds no mod's policy, vocabulary, trace text, floor or toggle. Those stay in the mod, also when a second mod wants the same.
- **No steady-state per-frame work.** Ongoing work runs on a throttled interval or on a discrete engine event (hit, shot, spawn, option change), and per-frame work stays out.
  A per-frame engine callback (`npc_on_update`) is only a carrier that throttles before doing anything.
  A decision never runs on a path xray runs every frame, and a per-NPC effect decidable only there needs an engine change.
  A hook xray polls on such a path, such as a planner evaluator or a combat-action callback, reads only the entity id and a flag or record a throttled decision wrote, and builds nothing.
  Test: the hook body is an id read, a table read and its answer.
  The frame serves only to spread a fixed batch of n items with xslice: each item leaves on its first visit, and the batch ends within ceil(n/step) frames.
  Full rule and rationale: `doc/standards/stalker-code-standard.md`, Performance.
- **Steady-state silence.** xlibs modules never log. Instrumentation runs only through a consumer-created xlog logger in the consumer's own code.
  xchange rejects a bad or duplicate changeset registration silently. The registering mod checks the ids it passes.
- Passive library: xlibs code runs only when a mod calls it.
  Forbidden: xlibs code that registers a callback, starts a timer or hooks a game function when the script loads, in an xlibs `on_game_start`, or as a side effect of a getter or query.
  Allowed: a function a mod calls on purpose to start work, such as `xlog.start_flush_hook`, even when that work keeps running. The mod made the call and owns the work.
  Test: remove every mod's call into xlibs. If anything in xlibs still runs, the rule is broken.
- No hidden cache: an xlibs function answers from the game state as it is at the call.
  Forbidden: a function that returns a stored answer about state that can change, kept behind the caller's back (a memo keyed on time, frame or call count).
  Allowed: a memo of data fixed for the session (config, baked level data), stated in its LuaDoc, a snapshot the caller builds and passes in as a parameter,
  and a stored answer the caller asks for with a cache_duration argument in seconds.
  The caller owns that snapshot and drops it.
  Test: change the state, then call again without passing a snapshot. If the old answer comes back, the rule is broken.
  Patterns: Memoization, sound only for a pure function (Michie, 1968). Flyweight, shared immutable intrinsic state (Gamma, Helm, Johnson, Vlissides, Design Patterns, 1994).
- **Performance first.** Performance is the top priority and outranks features.
  A wrapper adds no overhead beyond the bridge call it wraps. One that cannot stay within budget moves its cost into the engine where the engine can carry it, otherwise we rework it.
  See `doc/standards/stalker-code-standard.md`, Performance.
- **Use the engine, don't work around it.** xlibs is the release-safe wrapper over the engine's and Anomaly layer's native mechanisms. It never reimplements what they already do.
  Callers escalate through the wrapper: use it, then nudge or correct it. We fix a defect in the engine or a performance cost in the engine, seam first. A full-file override is the last resort.
  See `doc/standards/stalker-code-standard.md`, Engine use.

---

## Module Overview

```
xlibs
|
+- A-Life           xsquad  xsmart  xstash  xlevel  xdata
+- Combat           xcombat  xmonster  xgraft
+- Entity & Items   xcreature  xobject  xactor  xinventory  xanimation
+- Util             xtable  xttltable  xmath  xslice  xstring  xtime  xconst  xfs
+- Diagnostics      xlog  xprofiler  xtrace  xinspect
+- Effects          xpp  xsound
+- Framework        xbus  xevent  xpda  xmcm  xchange  xcui  xnet
+- Package          xlibs  xlibs_mcm  xcompat
```

---

## Modules

### Note: Derived Events via xevent Hooks

The derived event pattern uses `xevent.register_hook` to intercept game functions and emit synthetic callbacks.
Any game function that lacks a callback can be hooked, the wrapper emitting via `SendScriptCallback`.
xlibs ships the `xevent` primitive only. Consumers declare (`AddScriptCallback`) and fire their own events with it.

### xlog.script - Logging

Buffered file logging with session management.

```lua
local log = xlog.get_logger("MY.MODULE", { outfile = "mymod.log" })
log.info("Message: %s", value)
log.error("Error")  -- includes stack trace
```

- `get_logger(name, cfg)` - Create logger (levels: FATAL, ERROR, WARN, INFO, DEBUG, TRACE). A logger with no `cfg.outfile` writes to `script.log` in the logs folder
- Repeated identical lines fold into one `ROW(n times)` line, added to the buffer at the next distinct line and written at the next flush of the file (a flush-level line, a full buffer, the 60 s timer, save, actor destroy, level change); the first line of a run as severe as the flush level or more, ERROR by default, flushes at once, and its repeats write their running count at the 1st, 2nd, 4th and every power-of-two repeat, so a crash mid-run leaves at least half the count on disk.
- `flush_all()` - Force write all buffers
- `get_session_id()` - Current session identifier
- `get_levels()` - Available log level names
- `init(bindings)` - Initialize logging subsystem
- `start_flush_hook()` - Start the 60 s periodic flush and the flushes on save, level change and actor destroy. The shared `_init` gate calls it at `on_game_start`, and a second call returns at once
- Logger facade: `fatal`, `error`, `warn`, `info`, `debug`, `trace` (each `(fmt, ...)`), `flush()`, `set_level(lvl)`, `set_flush_level(lvl)`, `apply_options(getter, level_key, flush_key)`, `get_level()`, `get_level_name()`
- Facade option setters: `set_flush_level(lvl)` sets the level at or under which every line flushes at once.
  `apply_options(getter, level_key, flush_key)` takes the level and the flush switch from a mod's options through the getter the mod passes, so xlog never reads MCM, and returns the level in force.
  A mod calls it from the option callbacks it registers itself.

### xbus.script - Event Bus

```lua
xbus.subscribe("event:name", function(data) ... end, "my_handler")
xbus.publish("event:name", { key = value })
```

- `subscribe(event, callback, name)` - Register handler. Rejects duplicates by name
- `publish(event, data)` - Dispatch to all handlers, direct calls (no pcall: subscribers are internal modules, errors must be visible)

### xcreature.script - Creature/Entity Identification

```lua
local is_mutant = xcreature.is_mutant(entity_id)
local community = xcreature.get_community(entity_id)
local name = xcreature.get_name(entity_id)
```

- `is_stalker(input)`, `is_mutant(input)`, `is_npc(input)` - Entity type checks
- `is_trader(input)` - True if entity is Script_Trader CSE (clsid 37 / 36). Catches Sidorovich-class
- `create_trader(npc, cfg_path, stock_now)` - Make an online NPC a functional shopkeeper from a vanilla trade config (trade_manager.trade_init + optional immediate stock).
  Never touches character_community, so faction-scoped trade systems keep seeing it
- `get_community(input)` - Get faction community
- `get_name(input)` - Translated name. Translate-first for mutants (inv_name, then section key, then the English hash), memoized per section.
  Returns nil for nil entities and nameless stalkers - callers pick the fallback
- `get_money(obj)`, `give_money(obj, amount)`, `transfer_money(from, amount, to)` - Ruble reads and moves, u32-underflow guarded
- `iterate_online()` - Iterator over online objects with a script binder (`db.storage`), yielding (id, obj) pairs. Every stalker and monster binder registers there, so it covers all online creatures at about a third of the size of `gameobjects_registry`, which also holds every inventory item
- `iterate_online_monsters()` - The same walk filtered to mutants, uncapped
- `iterate_online_stalkers()` - Iterator over `db.OnlineStalkers`, kept to the `script_stalker` class vanilla fills it with (`db.script:73`).
  The modded exes from 2026-12-03 fill the list from a spawn callback that also admits the actor, and vanilla's `del_stalker` can leave a stale id; neither is yielded.
- `iterate_online_traders()` - Iterator over the online trader-class NPCs, Sidorovich and the Forester, which `db.OnlineStalkers` never lists (`db.script:73`).
- `start_trader_hook()` - Wraps `db.add_obj` and `db.del_obj` to keep that set current. A consumer calls it at `on_game_start`, before any object spawns.
- `get_mutant_species(input)` - Base species string from any entity ("bloodsucker", "dog"). Handles modded exe clsid reuse via section prefix, with a player_id fast reject for stalkers.
  A squad reads its current commander's species: 40 of 240 vanilla mutant squads mix species, so the answer changes when the commander dies. An NPC's own species is kept, since its clsid never changes.
- `get_mutant_variant(input)` - Full NPC variant section ("bloodsucker_red_strong", "dog_weak_brown")
- `is_companion(input)` - The player's companion now: vanilla's `npcx_is_companion` flag read through `alife():has_info`, so it holds online and offline (`xr_motivator.script:152-156` rebuilds it on every spawn). The squad form is `xsquad.is_companion`.
- `is_wounded(npc, id)` - Down in vanilla's wounded state, `IsWounded`'s answer with the deciding `pstor.wounded_state` read first.
  A standing stalker costs two table reads and no engine call, so a per-pass loop can ask every record. Only a set state pays `IsWounded`.
- `is_unscriptable(obj)` - Companion, story id, named NPC (xdata.unscriptable_npcs), or story squad. Companion status is read live; only the fixed identity is cached per object, since recruit and dismiss change companionship mid-session.
- `is_unscriptable_se(se_obj)` - The fixed identity alone, online or offline, without companions
- `is_task_giver(obj)` - Check NPC/squad ID against active tasks
- `iterate_task_givers()` - Iterator over the giver ids of the live tasks, failed and completed ones skipped, the one task walk `is_task_giver` and xsquad's protection share

### xsquad.script - Squad Queries & Operations

```lua
local squads = xsquad.find_squads(pos, { factions = outlaws, max_distance = 500, level_id = lvl })
xsquad.set_target_smart(squad, smart, true)
xsquad.release_squad(squad)
```

- `find_squad(pos, opts)`, `find_squads(pos, opts)` - Find matching squads; find_squads and has_squad take `opts.match`, a per-squad test run after the distance gate and, in find_squads, before it draws up to max_count of the matches at random
- `set_target_smart(squad, smart, rush)` - Take scripted control, direct to smart terrain
- `set_target_actor(squad, rush)` - Script squad to chase actor (engine-native pursuit)
- `release_squad(squad)` - Release from scripted control, return to simulation
- `release_squads(opts)` - Bulk release with filter
- `create_squad(smart, section)` - Spawn a squad at a smart through the vanilla board path (roster + squad_on_npc_creation native)
- `get_squad_smart(squad)`
- `is_stationed(squad, smart_id)` - True when engine considers squad stationed (current_action=1). With smart_id, also requires current_target_id match.
  Sticky until idle_time expires or new target assigned
- `get_member_squad(npc_id)` - Get squad containing NPC
- `get_community(squad)` - Raw community id (faction key), untranslated. Use for keying/comparison. The translated `get_community_name` is display-only
- `get_community_name(squad)` - Translated community name (safe, never nil)
- `is_permanent_squad(squad)` - Permanent identity check (story, trader, named_npc, empty). The story id is kept per squad, fixed from register to unregister; the trader and named_npc identity follows the commander, the lowest member id, and is read live, since he changes when he dies
- `has_active_role(squad)` - Dynamic role check (task_giver, companion)
- `is_task_target(squad)` - Task target check (task_squads hash + current_target objective id + bounty/hostage member fallback)
- `get_task_targets()` - Set {[id]=true} of active tasks' current_target objective ids, built from the tasks at the call, for entity-level protection lookups (e.g. an online guard's orphan path)
- `is_scripted(squad)` - Check engine/vanilla scripting fields (scripted_target, condlist, random_targets)
- `is_squad(obj)` - clsid guard: true only for sim_squad_scripted instances (id-recycling defense)
- `has_squad(pos, opts)` - Short-circuiting boolean: any squad within max_distance matches?
- `collect_squad_ids(out)` - Fill a set with all SIMBOARD squad ids
- `get_commander_rank(squad)`, `get_commander_name(squad)` - Commander metadata reads
- `is_protected(squad, opts)` - Unified protection check. Runs guards in order: exclude_filter, is_scripted, is_permanent, has_active_role, is_task_target.
  Shares commander resolution across checks. Each guard toggled via opts flags.
- `set_target(squad, target)` - Restore scripted_target if cleared by another mod between scans
- `iterate_squads()` - Iterator over all SIMBOARD squads
- `iterate_member_ids(squad)` - Iterator yielding member entity IDs
- `format_squad_record(squad)` - One-line per-squad diagnostic record (community, pid, level, npc count, current smart, target, commander role and name).
- `format_squads()` - Diagnostic string of all SIMBOARD squads (one `format_squad_record()` per squad)

### xcombat.script - Combat AI Primitives

```lua
xcombat.set_combat(npc, { fire = xcombat.FIRE, posture = xcombat.CROUCH, movement = xcombat.STILL, facing = xcombat.FACE_ENEMY, enemy = enemy })
xcombat.set_destination(npc, xcombat.find_good_cover(npc, enemy_pos))
if xcombat.fire_make_sense(npc, enemy) then ... end
```

Combat-AI primitives for script-driven NPC combat, plus wrappers over the per-NPC combat-AI engine binds. The GOAP takeover machinery lives in xgraft below.
Registers no callbacks and holds no game state. Caches are session-stable exe probes or memos of static config (the movement speeds, the strap bone per section).

- `get_move_speed(npc, key)` - His speed in m/s for one of X-Ray's movement table keys, from his own `movement_speeds` after every DLTX patch, memoized per section and key since the table is fixed at load.
- `get_weapon_kind(npc)`, `get_weapon_range(kind)` - Active weapon kind, read live, and its `min`, `optimal` and `effective` distances from `WEAPON_RANGES`
- `get_range_band(dist, kind)`, `compute_range_state(my_kind, his_kind, dist)` - A distance against one weapon ("too_close", "in", "out"), and against both, first test wins:
  `too_close` inside my min, `outranged` inside his effective while his effective x 1.2 stays short of my optimal, `outranging` past that reach and inside my effective
- `get_health_frac(npc)` - NPC health as a 0..1 fraction, the maneuver need's hurt input read through xcombat. The "how low is hurt" threshold stays with the caller
- `get_ammo_in_magazine(obj)`, `get_ammo_mag_size(obj)`, `is_magazine_empty(obj)` - The weapon in his hands: rounds in its magazine, its section's `ammo_mag_size` memoized per section, and the empty test; nil with no weapon in hands.
- `start_reload(npc)`, `get_reload_threshold()` - The reload order through X-Ray's force-full aim goal (`set_item(14, wpn)`), refused with no weapon in hands, while reloading and on a full magazine; spare ammo is the caller's check.
  X-Ray's reload line, the `ai_reload_threshold` cvar probed once, else its default 0.5.
- `is_unlimited_ammo()`, `has_spare_ammo(npc)` - The `g_ai_unlimited_ammo` cvar, probed once, true on an exe without it; and rounds to refill the magazine in his hands, that cvar on or rounds of the loaded type carried.
  X-Ray's own ammo test counts the magazine too, so a partial magazine with nothing carried passes it and fails this one.
- `can_see(npc, obj)`, `can_see_within(npc, obj, radius)`, `get_unseen_ms(npc, enemy, tg)`, `get_track_pos(npc, enemy, sees)` - Enemy-memory reads.
  Visible right now (the engine's accumulated visible_now).
  Visible now AND within radius metres (distance tested first, for close-range checks where full combat-sight range is wrong).
  Any-sense recency, and live-or-last-known position.
- `show_enemy(npc, enemy, opts)` - Inject a known enemy into NPC memory and register in combat, relation-clean
- `register_in_combat(npc)`, `unregister_in_combat(npc)` - Squad memory-sharing bookkeeping the blocked combat planner no longer performs
- `get_operator(npc)`, `get_combat_action(npc)`, `get_facing(npc)`, `get_facing_offset(npc, pos)` - Current brain operator by name (engine entries, generic schemes, the takeover), the combat sub-planner's current action one level below "combat" (kill_enemy/take_cover/...), facing (the camera for the player, the head for a stalker, the body for a monster), facing offset on the ground plane (degrees)
- `get_cover_state(npc)` - The combat planner's stored cover bookkeeping as one guarded read: (in_cover, looked_out, position_held).
  These are engine beliefs (cover state the planner tracked), nil when there is no planner to ask.
- `stop_sudden_attack(npc)` - Write the combat planner's `UseSuddenness` false, so the planner leaves `sudden_attack` on its next update. It writes through the current combat action's `storage`, since the planner's own `storage` field hands Lua a copy; false when there is none.
- `set_combat(npc, opts)` - One command for weapon mode + posture + movement, resolved through the combat-state matrix so state and explicit posture/movement never contradict.
  The caller says where he looks, `opts.facing`, `FACE_ENEMY` (the sight on `opts.enemy`) or `FACE_PATH` (the sight on his path); the primitive only applies it.
  Facing an enemy he does not see but remembers, he faces the remembered spot: an object sight aims at the enemy's true position through a wall (`sight_action.cpp`), and a locked state manager never turns him toward a `look_position`,
  so `set_combat` passes `look_position` and sets the direction sight itself, as `state_mgr_direction.turn` does, and the direction check then passes the fire order. An enemy he never perceived keeps the object sight.
  A missing facing, and a FIRE or SNIPE intent facing the path, are unsupported combos that return false, since a fire state facing the path fires along the run line.
  A listed takeover locks the state manager, so it also applies the state's weapon and mental lines itself: the strap of a weapon with a strap bone, in danger, then the state's mental state.
  A weapon-up state brings a weapon on his back to his hands with `set_item(object.idle)` until the unstrap starts, after a `switch_state(eIdle)` on a weapon in his hands that reads idle. The switch clears the pending flag X-Ray's strap operators can leave set, under which the weapon refuses fire and reload.
  A weapon with no strap bone stays in his hands, since X-Ray's hide of it can hang in the hiding state for ten seconds or more with fire refused.
- `is_facing(obj, pos, cone)`, `is_in_sight(viewer, target, cone)`, `is_enemy_watching(enemy, target, cone)` - the facing cone, then the eye-to-center line with both bodies skipped and the cone widened by the body's size, then a weapon in hand
- `has_obstacle_between(a, b)`, `has_shot_obstacle(a, b)`, `has_friendly_lane(npc, a, b, thresh)` - Chest-height object-aware rays.
  Movement lane, shot line capped short of the target body, and the squad firing-lane check.
- `get_crouch_openness(lvid, dir)`, `get_stand_openness(lvid, dir)` - Baked cover-graph openness toward a direction at crouch and standing height (0 walled, 1 open), the cheap posture reads.
  Static geometry only, blind to bodies (contrast the object-aware rays). See `doc/library/modding/cover-and-los-queries.md`
- `is_concealed(lvid, dir, floor)`, `COVER_FLOOR` (`STRICT` 0.3, `LENIENT` 0.5) - True when the baked cover at the vertex hides toward `dir`: `min(stand,crouch)` openness under the floor.
  The same test the directional cover finders score a node by. A caller standing on a node they returned reads it concealed at the same floor.
- `find_good_cover(npc, threat_pos, opts)`, `find_any_cover(npc, threat_pos, opts)`, `get_safe_cover(npc, opts)`, `find_free_lane(npc, dir, m, arc, spread)`, `find_back_lane(npc, threat_pos, opts)` - cover and lane finders.
  find_good_cover is a node that hides him well (STRICT floor, escalating near->far, give-ground) for a committed hold; find_any_cover the best node there is if it hides him at least partly (LENIENT floor, small radius, give-ground) for a brief duck; get_safe_cover an omnidirectional hide (safe_cover + an all-round floor sampled over SAFE_DIRS).
  Hidden means the better of standing and crouched toward the position passed. Which stance he needs is the caller's, and a pick promises nothing about another enemy.
  A pick lies within the radius of the search position: X-Ray's evaluator scores its last pick again within 3 x radius of a moved search (`cover_manager_inline.h`, `CCoverManager::best_cover`), so each search empties the evaluator before and after with two calls under half a metre, the second larger so it cannot be answered from the 1 s inertia, and a pick outside the radius is refused.
  All are claim-aware and search from the NPC's position; the directional two floor on `min(stand,crouch)` toward the threat, `opts.radius` required. find_free_lane is clear-lane fans that take any ground away, shorter lanes included.
  find_back_lane backs him away from a point: each heading is asked the length that ends `opts.goal_m` from it, the end is measured, and only one at least `opts.min_m` out and within `opts.max_walk_m` is returned. See `doc/library/modding/cover-and-los-queries.md`.
- `set_destination(npc, vid)`, `is_arrived(npc)` - Engine-routed movement (nearest-accessible fallback) and arrival truth
- `is_indoor(pos)` - Indoor-level table plus a roof-and-wall raycast
- `register_cover(lvid, owner_id)`, `release_cover(lvid, owner_id)` - Ownership-checked reservation over the VANILLA `db.used_level_vertex_ids` ledger, so a claim coordinates with vanilla cover schemes (axr_fight_from_cover and kin) and other AT NPCs; the cover finders consult it to skip a held node.
- `get_squad_ordinal(squad_id, npc_id)` - Stable per-member spread bucket

Engine fire-gate wrappers (themrdemonized/xray-monolith PRs #594 aim+vision, #595 switch veto, #596 fire gates).
Each probes its bind once on first call (`type(npc.<bind>) == "function"`, cached module-local) and carries a defined floor fallback.
Consumers call unconditionally, and the engine geometry switches on by itself when the exe has the merged PRs:

- `set_aim_params(npc, max_angle, min_angle, min_speed, predict_time)` - Per-NPC sight swing/lead. Negative component reverts to the global ai_aim_* cvar. Floor: no-op, vanilla aim is the fallback
- `set_vision_speed(npc, factor)` - Per-NPC vision acquisition factor composing with g_ai_vision_speed_boost.
  Floor: no-op by design. The only script substitute is a per-frame functor wrap, banned by `stalker-code-standard.md`, Performance
- `set_fire_queue_scale(npc, size_k, interval_k)` - Per-NPC combat-planner burst-size and inter-burst-interval scale (PR #603), applied in select_queue_params.
  Vanilla-planner fire only (state_mgr fire states bypass it). Floor: no-op, vanilla queues are the fallback
- `set_view_distance_factor(npc, factor)` - Per-NPC view-DISTANCE multiplier (PR #627) on object_visible_distance's return, the RANGE twin of set_vision_speed.
  Composes with the per-state max_view_distance LTX multiplier. Floor: no-op, vanilla range is the fallback
- `set_health_restore_boost(npc, boost)` - Per-NPC additive passive health-restore velocity (PR #628), mirroring the actor's BoostHpRestore (0 = vanilla).
  Floor: no-op, vanilla restore is the fallback
- `set_hit_redirect(npc, max, falloff)` - Per-NPC selection lever toward the last attacker (PR #636).
  Within falloff metres up to max is subtracted from the attacker's selection cost, decaying to 0 at falloff.
  A hit victim flips selection on the real hit signal - no forged sighting, and fire still needs real line of sight.
  Floor: no-op, the vanilla -5/-100 hit step is the fallback
- `set_visible_enemy_bias(npc, actor_bias, npc_bias)` - Per-NPC override of the baked "prefers whoever sees me" selection pull (PR #637): vanilla subtracts 900 for the actor vs 300 for an NPC.
  A negative argument keeps that side vanilla, 0 removes the pull. Floor: no-op, the vanilla bias is the fallback
- `can_kill_enemy(npc, enemy)` - Engine shot clearance (5-ray safety fan, frame-cached). Floor: one capped rqtBoth ray from the weapon-hand bone, stopped short of the enemy body
- `can_kill_member(npc, enemy_pos)` - Non-enemy in the fire lane, a repositioning hint, never a hold-fire gate (the engine's CObjectActionFire hold survives a combat-planner block).
  Floor: living squadmates only via has_friendly_lane
- `is_under_fire(npc, enemy, tg, window_ms)` - Danger-memory read: has the enemy hit or shot at the NPC within the window
- `is_automatic(npc, wpn)` - Whether the weapon, his best when none is given, fires automatic, the weapon test of blind fire.
- `get_fire_unseen_ms()` - X-Ray's blind-fire window, `ai_fire_make_sense_interval` where the exe has it.
- `fire_make_sense(npc, enemy)` - The engine fire-discipline gate.
  Floor: the engine gate order from floor primitives (height gap, capped clearance ray, see-now, 10s unseen window with an automatic weapon).
  Constants track the ai_fire_* cvars when the exe has them.
- `on_action_switch(fn)` - Register fn on the npc_on_combat_action_switch veto. Registers only when the seam exists and returns whether it did. Enhancement-only, no floor imitation possible
- `on_combat_body_state(fn)` - Register fn on the npc_on_combat_set_body_state ask, behind the same functor probe. Returns whether it registered
- `on_take_cover_destination(fn)` - Register fn on the npc_on_take_cover_destination event, fired once per new cover point of X-Ray's take_cover action, behind the same functor probe.
  Returns whether it registered

### xmonster.script - Monster Combat Surface

```lua
xmonster.try_monster_jump(mob, pos, factor, { skip_prepare = true })
xmonster.set_monster_rush_params(mob, { min_dist = 4, max_dist = 20 })
xmonster.on_monster_combat_action(fn)
```

The CBaseMonster combat surface over the modded-exes monster seam set (releases >= 2026.10.11): FSM and memory readers, engine-validated maneuver invokes, per-object combat-param setters, the in-place animation override, and the combat-decision registrar. Every wrapper probes its bind once per session and no-ops below it, so a consumer self-gates with one INACTIVE line. Param-family setters take key-named opts tables; a nil component maps to the engine's keep-current sentinel. Registers no callbacks of its own and holds no game state. The stalker combat surface stays in xcombat; the shared any-entity levers (vision speed, view distance, health-restore boost) stay there too.

- `get_monster_state(mob)`, `is_monster_jumping(mob)`, `get_monster_morale(mob)` - FSM state id (deepest substate), jump-in-flight, morale
- `get_monster_hit_info(mob)`, `get_monster_sound_info(mob)`, `get_monster_enemy_info(mob)`, `get_monster_home_info(mob)` - the monster FSM's own memory records
- `get_enemy_unseen_ms(mob, tg)` - ms since the monster last sensed its enemy by sight, hit, sound or near feel; the monster twin of `xcombat.get_unseen_ms`
- `try_monster_jump(mob, pos, factor, opts)`, `try_monster_rotation_jump(mob)`, `try_monster_run_attack(mob)`, `try_monster_threaten(mob)` - engine-validated one-shot invokes; every refusal returns false
- `set_monster_melee_strike(mob, anim_left, anim_right, rear_arc_deg)` - arm the dormant rear spin-strike with the model's own motions
- `set_monster_attack_dist/jump_params/jump_flags/circle_params/rush_params/turn_factor/aura_params(mob, ...)` - the per-object combat-param families, nil = keep
- `set_chimera_attack_params(mob, opts)`, `set_bloodsucker_invisibility_delay(mob, ms)`, `set_burer_gravi_force/gravi_params/telekinesis_params(mob, ...)`, `set_controller_tube_params/stamina_hit(mob, ...)`, `set_poltergeist_height_params(mob, opts)` - the species families
- `play_monster_animation(mob, motion_name)`, `stop_monster_animation(mob)` - the in-place motion override; the caller owns stopping it
- `on_monster_combat_action(fn)` - register fn on the monster combat-decision relay; flags.substate proposes a monster_state.* id, -1 = vanilla

### xgraft.script - The GOAP Graft

```lua
xgraft.register_takeover(npc, { gate = my_gate, on_begin = my_begin, on_release = my_release })
xgraft.apply_takeover_block(npc)
if xgraft.is_takeover_current(npc) then ... end
```

The GOAP takeover machinery: a gate evaluator plus one action grafted onto a stalker's motivation manager, precondition-blocking the vanilla combat chain while the consumer's gate is raised.
Dormant at load; a consumer activates it per NPC and owns all policy through the spec.

- `register_takeover(npc, spec)`, `release_takeover(npc)`, `release_takeover_id(id)` - Graft the gate evaluator + action per stalker. The consumer owns policy via spec { gate, on_begin, on_release }.
  Single-consumer: a second differing spec asserts. release_takeover_id is the id-keyed release for server-side unregister.
  The graft stays dormant until the gate is raised.
  Its evaluator and action share RESERVED GOAP id `188347` (moved off 188200, which collided with an external companion surge-shelter scheme on the shared action manager).
  No other GOAP scheme on the stalker manager may reuse 188347. Exported as `xgraft.TAKEOVER_ID`.
- `apply_takeover_block(npc)` - Top up the gate precondition on every blocked-list action the NPC's manager has gained since the graft; idempotent, re-run per seize.
- `get_blocked_planners()` - The enumerated GOAP action ids the takeover precondition-blocks (engine planners, the combat sub-schemes, the combat-moment schemes), built once.
- `is_takeover_current(npc)` - True while the grafted action is the manager's current top-level action.

### xobject.script - Generic Object Lookup

```lua
local se = xobject.get_se(any_input)  -- ID, game object, or server object
local npc = xobject.get_go(npc_id)  -- online game object or nil
```

- `get_se(input)` - Get server object from any input type
- `get_go(id)` - Get online game object by ID (nil if offline)
- `is_story(se_obj)` - True when the entity carries a story id (pure Lua STORY_PAIRS lookup, 0 luabind)
- `get_id_tier()` - The tier of the alife object count and the count, read fresh: `ID_TIER.NORMAL` below 50000, `PRESSURE` from 50000, `CRITICAL` from 58000.
  The count is `alife():object_count()`, the registry size in O(1) (`alife_simulator_script.cpp`, bound on both engine lines). nil on an exe without the bind, so a consumer goes inert there.
  50000 is the pressure floor the consumers share, and 58000 leaves 6000 below the modded exes' 64000 `alife_on_limit` warning and the 65535 id cap.
  Consumers: AlifeGuard (Inventory Guard, Offline cleaner), AlifeBalance (squad refill stops from the pressure tier).

Inventory-domain methods (item categorization, slot accessors, item lifecycle, ammo config) live in `xinventory.script` per the boundary.
xobject covers generic game_object lookup. xinventory covers item-as-inventory-thing semantics.

### xinventory.script - Item Categorization, Slot Semantics, Item Lifecycle, Policy Primitives

```lua
local opts = xinventory.get_category_opts(npc)  -- canonical opts for get_category
local category = xinventory.get_category(item, opts)  -- "medkit" | "ammo_slot_3_t1" | ...
if xinventory.is_in_category(sec, "medkit") then ... end
local sections = xinventory.get_category_sections("medkit")  -- inverse: category -> list
xinventory.transfer_item(seller, item, buyer)
xinventory.release_item(item)

-- Policy primitives: load LTX policy, count NPC inventory, surface surplus
local policy = xinventory.load_policy("alifeplus\\ap_trade_policy.ltx",
    { "ap_trade_policy_rookie", "ap_trade_policy_veteran" }, { profit_max = true })
local counts = xinventory.collect_policy_counts(npc, opts)  -- { [category] = count } (ammo in rounds)
xinventory.iterate_surplus(npc, opts, {
    rules = policy.ap_trade_policy_rookie.rules,
    counts = counts,
    on_surplus = function(item, cat, sec, unit) xinventory.release_item(item) end,
})
local surplus = xinventory.build_surplus_map(counts, rules)  -- pure { [cat] = surplus }
local by_sec, order, total = xinventory.collect_section_counts(npc)  -- per-section counts for a mod's own dump line
```

It centralizes every engine inventory helper.
Type and field reads: `IsItem`, `IsWeapon`, `IsOutfit`, `IsHeadgear`, `IsArtefact`, `item:section/condition/ammo_get_count`, `npc:item_in_slot`, slot walks.
Lifecycle: `parse_list ammo_class`, `alife_create_item`, `alife_release_id`, `transfer_item`. Mods never call those directly. Every call goes through xinventory.

**Category model** (symmetric forward + reverse maps):
- `get_section_category(sec)` - sec -> category name. Untouchables (quest / anim / blacklisted) gate first.
  Medical 5 (medkit / bandage / antirad / stim / pill) and hand grenades via hand-maintained sets.
  Vanilla bundles medicals under `kind=i_medical` with no subdividing field, and ships no `_ITM["grenade"]` bucket.
  Other categories via Parse_ITM `_ITM[bucket]` lookups (outfit / helmet / artefact / device / money / grenade_ammo / ammo).
  Weapons by class prefix `WP_` (per-item fallback, vanilla `IsWeapon` is clsid-only).
- `get_category(item, opts)` - item -> category name, adds per-NPC overrides on top of `get_section_category`.
  Three runtime per-item untouchable checks:
    - story_id via `get_object_story_id(item:id())`
    - companion-gifted via `axr_companions.is_assigned_item(opts.npc_id, item:id())`
    - player-strapped via `se_load_var(item:id(), "", "strapped_item")`
  Equipped check via `opts.equipped_ids`. Ammo tier resolution to `ammo_slot_2_tN` / `ammo_slot_3_tN` per equipped pistol / rifle tier_map.
- `resolve_ammo_category(sec, opts)` - section-string variant of the ammo tier branch (no game_object required). Used by stash loot to match each stash ammo section against per-member opts.
- `is_in_category(sec, category)` - section-based predicate (wraps `get_section_category`).
  Per-NPC categories (`equipped`, `ammo_slot_*`) always return false on this path. Use `get_category` for those.
- `get_rank_chance(section, actor, ruleset)` - rank-gate kernel: a 0..1 appearance chance for a section under a ruleset.
  `ruleset = { floor = {[section|category]=tier}, bands = {[tier]={{cost,chance}, ... asc}, default} }`.
  Resolves the section category (`get_section_category`) + cost (`get_cost`) and the actor's rank tier (`ranks.get_obj_rank_name` / `character_rank`).
  A floor tier returns 0 below its rank, otherwise the first cost band whose `cost >= ` the section cost wins.
  Unconfigured opens (chance 1). Caller rolls and fail-closes.
- `get_category_sections(category)` - reverse: category -> list of sections.
  Builders dispatch to hand-maintained sets (medical 5 + grenade), `_ITM[bucket]` reads, an `_ITM["eatable"]` kind filter (food / drink), or `_ITM` unions (crafting = tool + part + upgrade, attachment = sil + scope + gl).
  No `ini_sys:section_for_each` walks. Per-NPC categories (equipped, ammo_slot_*) and `weapon` return empty (weapon is per-item only).
  Lazy per-category build, session cache keyed by category, addon-aware for Parse_ITM bucket sources. grenade addons need an entry in `_grenade_set`.

**Item accessors** (`game_object` item in):
- `get_section(item)`, `get_condition(item)`, `get_cost(sec)` (vanilla `cost` field, nil if missing)

**NPC slot accessors**:
- `get_equipped_knife(npc)`, `get_equipped_pistol(npc)`, `get_equipped_rifle(npc)`, `get_equipped_grenade(npc)`, `get_equipped_outfit(npc)`, `get_equipped_helmet(npc)`
- `get_equipped_ids(npc)` - set of item ids across slots 1..LAST_MAIN_SLOT, plus an NPC stalker's `active_item()` and `best_weapon()`. The actor is skipped, since `best_weapon()` logs an error on him (`script_game_object2.cpp:95-103`).
  The chosen gun can sit in the bag, and an exe without commit 25c89953c (the releases from 2026.12.19 on and 2026.11.09-pre-mt have it) keeps `m_best_item_to_kill` after that gun is released (`ai_stalker_fire.cpp:470-476`), so his next `best_weapon()` can read a freed object and crash.
- `get_category_opts(npc)` - canonical opts builder: `{ equipped_ids, equipped_pistol, equipped_rifle, equipped_pistol_sec, equipped_rifle_sec, npc_id }` for `get_category`.
  The two gun objects feed the attachment fit check. Opts is a snapshot: build it, use it in the same Lua call, drop it.

**Weapon config**:
- `get_ammo_sections(weapon_sec)` - ordered array of ammo sections accepted (cached)
- `get_ammo_tiers(weapon_sec, n_tiers)` - map `{[ammo_sec]=tier_idx}`. Sorts ammo_class by k_ap asc (cost tiebreaker, cost-only fallback if all k_ap=0), splits into N tiers via median.
  It caches per `(weapon_sec, n_tiers)`, and defaults to `n_tiers=2`.
- `get_box_size(sec)` - rounds per ammo stack (cached)

**Category set returned by `get_category`** (27 values):
- Sentinels: `untouchable` (quest / anim / blacklisted, always filtered), `equipped` (per-NPC via `opts.equipped_ids`), `other` (fallthrough)
- Consumables: `medkit`, `bandage`, `antirad`, `stim`, `pill`, `food`, `drink`
- Throwables: `grenade`, `grenade_ammo`
- Ammo: `ammo_slot_2_t1` / `ammo_slot_2_t2` (pistol tiers), `ammo_slot_3_t1` / `ammo_slot_3_t2` (rifle tiers), `ammo_not_equipped` (ammo not in any equipped weapon's ammo_class)
- Gear: `weapon`, `outfit`, `helmet`, `artefact`, `device`, `money`, `crafting`, `attachment` (vanilla silencer / scope / launcher lists; checked before the `WP_` weapon class, which those items also carry)
- Attachments per gun: `attachment_slot_2` / `attachment_slot_3` (a loose attachment that fits the equipped pistol / rifle now, by `resolve_attachment_category`, pistol first like ammo), `attachment` otherwise
- Consumer dispatch should short-circuit on `untouchable` and `equipped` before any policy lookup.

**Item lifecycle**:
- `iterate_inventory(npc_id, callback, max_items)` - online-only inventory walk (engine has no offline iteration API).
  Optional `max_items` stops the walk after that many items and returns `true` as a second value on truncation (nil = unbounded). It replaces `xobject.iterate_online_inventory`.
- `create_item(section, npc_id, t)` - spawn item on any NPC (online / offline / cross-map via smart-terrain fallback).
  A requested `cond` is applied even on non-degradable sections (weapons, outfits) that itms_manager skips, and only when the item spawns online.
  itms_manager queues it for the item's game object, and an item spawned offline drops from the queue (`itms_manager.script:1189-1190,1420-1430`). It replaces `xobject.create_item`.
- `transfer_item(from_npc, item, to_npc)` - move item between owners.
- `release_item(item)` - alife_release_id wrapper (needs a live game_object).
- `release_item_id(id)` - id-based release sibling. Works offline (no game_object required).
- `can_add_attachment(weapon, sec)` - true if the attachment section fits the gun now. Silencers and launchers need an attachable free slot whose name matches, as the engine's `CanAttach` checks.
  A scope fits an attachable-scope gun through the engine scope set, or a base gun through its Anomaly scoped variant `<parent_section>_<scope>`.
  Names, scope sets and variants are cached per gun section. The slot status is read live (`weapon_*_status`), because an upgrade rewrites it on the gun (`WeaponUpgrade.cpp:302-315`).
- `get_fitting_attachments(weapon)` - the attachment sections that fit the gun now, only those the vanilla item lists know, so any can be spawned.
- `try_add_attachment(weapon, item)` - mounts the item and returns the id of the gun that carries it, or nil when nothing was mounted.
  Engine addons keep the gun (`weapon_addon_attach`); the id comes back only when the gun's addon flag reads set afterwards, since the bind returns nothing.
  An Anomaly scope swaps the gun through `alife_clone_weapon`, which gives it a new id, and releases the scope item.
  The clone runs only when the variant exists and shares the base class (`spawn_item` asserts on an unknown section and leaks an ID on a class mismatch, `alife_simulator_base.cpp:101-107`, `alife_simulator_script.cpp:466-474`),
  the owner's server object exists, and the gun is not untouchable (a companion assignment is keyed by the old id).
  Never call it from an item-take callback: the engine attach does not check the item, and the item's destroy lands next frame, so one item can mount on two guns (`WeaponMagazined.cpp:1285-1321`, `GameObject.cpp:1088-1099`).
  A caller that holds the gun (a cached id, a queued action) re-targets on the returned id.

**Policy primitives** (uniform shape across consumers):
- `load_policy(path, sections, specials_set)` - generic LTX loader. Each named section yields `{ entries, rules, specials }`.
  `entries` is in key order, the order the engine stores a section's lines in (sorted by key at load, `Xr_ini.cpp:414-424`), never the file's line order; a consumer that walks it (BUY / LOOT priority) gets alphabetical priority. `rules` is the hash for O(1) per-category lookup.
  `specials` carries numeric keys named in `specials_set` (`profit_max`, `extras_max`, `fill_max`).
- `collect_policy_counts(npc, opts, rules, max_items)` - per-category count walker for an online NPC. Single iterate, ammo categories in rounds, others in items.
  Skips untouchable + equipped via `get_category`. Optional `max_items` caps the walk and is returned as a second value on truncation.
- `iterate_surplus(npc, opts, ctx)` - surfaces items while `count > max`. `ctx = { rules, counts, on_surplus, max_items }`.
  Optional `ctx.max_items` caps the walk (pass the value `collect_policy_counts` used so both walks cover the same first-N items).
  Mutates `ctx.counts` in place. `ctx.on_surplus(item, cat, sec, unit)` owns the action (transfer, release, queue). Returning `true` from `on_surplus` stops iteration.
  Lands at exactly `max` for `unit = 1` categories. For ammo (`unit > 1`) the final count can fall short of `max` by up to `unit - 1` rounds when the boundary stack overshoots.
- `build_surplus_map(counts, rules)` - pure. Derives `{ [category] = surplus_count }` from counts vs rules.

LTX policy file shape (consumer mods own the values):

```ini
[<section>]
<category_1> = <min>, <max>   ; two-value row: { min = M, max = N }
<category_2> = <max>          ; single-value row: { min = 0, max = N }  (cull-only consumers)
...
<special_key> = <number>      ; pulled out per specials_set
```

Consumer policy shapes:
- per-rank, two-value rows, `profit_max`
- uniform, two-value rows, `extras_max` + `fill_max`
- uniform, single-value rows, no specials

**Slot constants** (from `xrServerEntities/inventory_space.h`):
- `SLOT_KNIFE=1`, `SLOT_PISTOL=2`, `SLOT_RIFLE=3`, `SLOT_GRENADE=4`, `SLOT_OUTFIT=7`, `SLOT_HELMET=12`, `BACKPACK_SLOT=13`, `LAST_MAIN_SLOT=14`.
  `m_slots` is sized from the `system.ltx [inventory] slot_persistent_<N>` count at `Inventory.cpp:72-86` (the `MORE_INVENTORY_SLOTS` enum does not size it).
  Standard installs ship 14 slots. Raising `LAST_MAIN_SLOT` without a matching system.ltx is OOB UB on `ItemFromSlot` (`Inventory.cpp:658`, unbounded).

**Boundary rule**: xobject is generic game_object lookup, xinventory is anything that takes an item or talks about an NPC's items.

**Policy values live in consumer mods**.
xinventory owns the shape (`load_policy`), the predicates (`get_category` family), and the walker primitives (`collect_policy_counts`, `iterate_surplus`, `build_surplus_map`).
Each consumer ships its own LTX file with its own numbers. The mechanics are shared.

### xlevel.script - Level/Map

```lua
local level_id = xlevel.get_level_id(se_obj)
local valid = xlevel.is_valid_lvid(se_obj)
```

- `get_level_id(se_obj)` - Level ID from server entity (nil-guarded, memoized per game vertex)
- `get_actor_level()` - Actor's current level ID
- `get_level_name(level_id)`, `resolve_level_id(name)` - Level id <-> name resolution (session-cached)
- `get_smart_name(smart)` - Translated smart terrain name
- `get_neighbor_levels(source_id, hops)` - Level-id set within N graph hops. Returns the cached set BY REFERENCE: read-only, never mutate or hold across sessions.
  The links come from the game graph (`game_graph():level_neighbours`, probed once) on exes from 2026.10.11, so Meadow and added maps join, and from vanilla `level_targets.level_links` before.
  Each level's set is read once per session, at 5 to 28 us, and nothing is cached before the graph loads
- `is_valid_lvid(se_obj)` - Check level vertex validity (0xFFFFFFFF = invalid)
- `is_surge()` - True while a surge or psi-storm is underway (pure Lua module reads via xr_conditions.surge_started)
- `find_ray_hit(pos, dir, range, flags)` - One ray against the level's collision set through one shared `ray_pick`: distance, normal and object of the first hit, or nil. A hit at or under 1 mm counts as none.
  `xprops` and xcombat's enclosure reads cast through it. xcombat's line, shot and sight rays keep their own `ray_pick`: they read the distance alone, and `is_in_sight` skips both bodies. The normal is a zero vector for an object hit and nil on exes before 2026.4.13, where `get_normal` is probed once per Lua state.

### xsmart.script - Smart Terrain Queries

```lua
local smart = xsmart.find_smart(pos, { factions = faction, level_id = level_id, filter = xsmart.is_base })
local arrived = xsmart.is_arrived(squad, smart)
local safe = xsmart.has_creatures(smart.id, "stalker", { enemy = false, mutants = false })
```

Smart property predicates (read from smart.props / engine fields):
- `is_lair(smart)`, `is_resource(smart)`, `is_territory(smart)` - Anomaly's routing tags, read as they are
- `has_surge_shelter(smart)` - Smart has surge shelter (emission-safe indoor)
- `is_hub(smart)` - A hub: a smart where a trader, medic or mechanic works, by the game data. Static `xdata.hub_smarts` set, keyed by smart name.
- `is_outpost(smart)` - An outpost: not a hub, and Anomaly's base tag or a surge shelter that is not a lair. Where people live outside hubs; a lair is a mutant den.
- `is_base(smart)` - A base: a hub or an outpost. Anomaly's raw base tag is only an input of `is_outpost`.
- `has_campfire(smart)` - Has a map-placed campfire (any distance) or a live online one. Static `xdata.campfire_smarts` set, online table as fallback
- `has_hazard_anomaly(smart)` / `is_hazard_anomaly_near(pos, radius)` - Within 50m / radius of any online hazard anomaly field (bind_anomaly_field.fields_by_names, the zones that hurt)
- `has_artefact_anomaly(smart)` / `is_artefact_anomaly_near(pos, radius)` - Within 50m / radius of any online artefact anomalous zone (db.anomaly_by_name, section anomal_zone, where artefacts spawn)
- `has_animated_jobs(smart)` - Has any non-stub stalker job (excludes generic_point / campfire_point stubs)
- `can_accept_faction(smart, faction)` - Engine target_precondition Tier 1: props.all OR props.all_stalker/all_monster OR props[faction]
- `is_near_campfire(smart, position, radius)` - Position within radius of one of the smart's campfires

Smart finders:
- `get_actor_smart()` - Nearest smart to actor (engine-maintained, O(1)), at any distance
- `find_current_smart(id)` - The smart a squad, member or the actor stands in now: a squad's assigned smart once arrived, the actor's nearest online smart within its arrive_dist, else nil
- `find_smart(pos, opts)` - Generic nearest smart search (level_id, factions, min/max distance, exclude_id, filter, source). `factions` takes string or set
- `find_first_smart(opts)` - Distance-free variant. First matching smart in pool iteration order
- `find_smarts_spawning(level_id, faction)` - Array of smarts on level whose recipes produce given faction
- `get_named_smarts()` - Name-keyed smart lookup table (SIMBOARD.smarts_by_names read)
- `iterate_smarts()` - Stateful iterator over all SIMBOARD smart terrains

SIMBOARD roster (sim-intent membership, NOT physical occupancy):
- `get_smart_squads(smart_id)` - Raw SIMBOARD.smarts[id].squads hash
- `assign_squad_to_smart(squad, smart_id)` - Wrap SIMBOARD:assign_squad_to_smart. nil to detach
- `update_squad_roster(squad, from_smart_id)` - Sync SIMBOARD.smarts rosters after a squad changed smart via the roster-blind vanilla `sim_squad_scripted:assign_smart`.
  (assign_smart is called from specific_update / generic_update, which never update the squads table or population.)
  It drops the stale `from` entry and adds the current `smart_id` entry.
  It recomputes both populations via `smart_terrain_squad_count`.
  It fires leave/enter callbacks.
  Idempotent (table-state gated), so it is a no-op on a base that already syncs.
- `iterate_stationed_squads(smart_id, exclude_id, cap)` - Closure iterator yielding se for stationed squads (current_action=1, current_target_id=smart_id). Skips in-transit.
  It walks the whole roster; an optional cap counts stationed squads yielded.
- `has_faction_squad(smart_id, faction, exclude_id)` - True if any stationed squad of given faction
- `has_creatures(smart_id, community, opts)` - True when the stationed squads match each kind in opts { allied, enemy, mutants }: true = present, false = absent, nil = either.
  Allied and enemy stalkers are read against community (own faction counts as allied); a mutant group is a mutant whoever asks. Callers pass a module constant opts.
- `get_faction_count(factions, level_id, cache_duration)` - Count of smarts on the level with a stationed squad of the community (string) or of any community in the set (table).
  It snapshots stationed communities per level, reused only inside the caller's cache_duration seconds and built fresh without one.
- `is_smart_empty(smart_id)` - No squads assigned (raw roster check, includes in-transit)

Service NPC resolution (online + actor-level via npc_info walk):
- `get_npc_roles(npc, cache_duration)` - SET of roles `{trader=true, medic=true, mechanic=true}` (any subset, empty for non-service NPCs).
  Multi-role NPCs (Yar = mechanic+trader, mechanics with dm_init_trader = mechanic+trader) populate multiple keys.
  With cache_duration it reuses a stored answer younger than that many real seconds, with a section verify on hit (id-recycling defense); every detection refreshes the store.
  It reads four signals: community="trader", clsid=script_trader/trader, section substring patterns, and the trade= field in the active logic block.
  The trade= classifier is Demonized-style, per Trader Destockifier `trader_autoinject.script:85`. level_spot is NOT used (false-positives on quest NPCs).
- `is_trader_npc(npc, cache_duration)`, `is_medic_npc(npc, cache_duration)`, `is_mechanic_npc(npc, cache_duration)` - Boolean wrappers checking `get_npc_roles(npc, cache_duration)[role]`
- `is_service_npc(obj, cache_duration)` - A live stalker or trader-class NPC holding the trader, medic or mechanic role. Barmen count as traders.
- `find_base_owner(pos, radius, cache_duration)` - The nearest live service NPC within radius: its community, its distance and the NPC itself.
  It walks `db.OnlineStalkers` plus `xcreature.iterate_online_traders()`, 23.6 us a call with 33 stalkers online, where the full online walk took 254 us. It reads the community from the NPC, and Sidorovich reads "trader".
- `get_smart_trader(smart, cache_duration)`, `get_smart_medic(smart, cache_duration)`, `get_smart_mechanic(smart, cache_duration)` - First online live NPC at smart with role in their set, or nil
- `has_smart_trader(smart)`, `has_smart_medic(smart)`, `has_smart_mechanic(smart)` - Boolean variants

Squad-smart interaction:
- `is_arrived(squad, smart)` - Delegates to engine's am_i_reached
- `get_proximity(squad, smart)` - Distance and arrival metadata (gvid match, same-level, threshold)

Jobs (smart.stalker_jobs):
- `has_stalker_jobs(smart, type_id)` - Has any (type_id nil) or specific job_type_id (e.g. JOB_TYPE_TRADER = 15)
- `get_npc_job(smart, npc_id)` - Job descriptor the NPC currently holds at the smart (npc_info read)

Section metadata (LTX squad_descr):
- `get_section_faction(section)` - Faction (player_id) a squad section produces (cached per section)
- `get_section_range(section)` - A squad section's random member count, low and high (cached): npc_in_squad, or vanilla's 1 to 2 when only npc_random is set

Diagnostic:
- `format_smarts(level_id)` - Per-smart faction + service role inventory (filtered by level when given)

Live smarts: a real smart terrain a mod places at a point of `xdata.points` (a level, a position and a radius), only as a place to send squads and for the jobs it gives them.
It is created from vanilla's `[smart_terrain]` section with no cfg file. Four vanilla methods then need a decorator, which the calling mod installs (Invariants, passive library):
- `se_smart_terrain.on_register` calls `init_live_smart(smart)`, then the original. A fresh create runs no `read_params` (only `se_smart_terrain:STATE_Read` calls it).
  The settings come from the values create_live_smart left pending, and the id is recorded.
- `se_smart_terrain.read_params` calls `try_apply_live_params(smart)` and skips the original on true.
  It serves a load and the copy the client reads each time the smart comes online (`Level_network_spawn.cpp`, `CLevel::cl_Process_Spawn`).
- `gulag_general.load_job` calls `add_live_job(smart, original)`, then the original. The point job stands a man on the point, facing the look point.
  It is a beh section in gulag_general's in-memory `beh_ini`, and it is written again before every job build.
- `se_smart_terrain.update` calls `update_live_smart(smart, original)`. It restores `smart_terrain.nearest_to_actor_smart` after a live smart took it.
  Vanilla reads that value for the player's cover from simulation targeting (`se_actor:sim_available`), the guides' travel dialogs and Warfare.
The calling mod also registers `save_live_smarts` and `load_live_smarts`, which keep the ids only, and `unregister_live_smart`.
`load_state` runs before any object's `STATE_Read` (`alife_storage_manager.cpp`, `CALifeStorageManager::load`).
- `create_live_smart(point_name, opts)` - Create one through `alife():create_on_level`, which takes both vertices from the current level's AI map.
  It stays inert on exes before 2026.10.11, which lack it, and its opts are `host_smart`, `look` and `max_population` (default 1).
- `release_live_smart(smart_id)` - Take its squads off it (target and roster), then release it
- `is_live_smart(smart)`, `get_live_smarts()` - The live smart ids of this session and of the loaded save
The finders skip live smarts. `find_current_smart` answers a squad at a live smart with its host smart, and every place guard reads the hub or outpost behind it.

Spawn helpers extracted to `xsmart_spawn.script`:
- set / clear shared / exclusive spawn
- set_shared_section for injecting an explicit squad_descr section, bypassing the identity->pool lookup
- set_exclusive_section for a faction-tagged explicit section that passes the exclusive gate under an owner
- get_tiered_squads / set_exclusive_tiered for a faction pool cut by the caller's section count per danger tier, the full pool without one
- reset_spawns, reset_population

### xstash.script - Stash Operations

- `find_stashes(pos, opts)` - Find revealed stashes near position (opts: max_distance, min_distance, level_id, max_count, exact-count take)
- `is_stash_looted(id)` - caches[id] == true read: the player opened the box or collect_stash_items took the contents; vanilla's false (never filled, or emptied by the player) reads not looted
- `get_stash_items(stash_id)` - Read-only stash contents as parsed item list
- `collect_stash_items(stash_id)` - Loot stash contents (marks looted, returns item list)
- `add_stash_items(stash_id, items, add_marker)` - Fill stash with items

### xsound.script - Sound Playback & Engine Sound Seams

```lua
xsound.play(path, { volume = 0.8, position = vec })
local handle = xsound.create_sound(xsound.SND.MONOLITH_HUM, { smoothing = 0.5 })
xsound.register_ambient_listener(xsound.SEAM.BED, function(section, file, pos) return { volume_mult = 0 } end)
```

Sound wrap:
- fire-and-forget one-shots (`play`, engine-owned emitter, GC-safe)
- stoppable retained one-shots (`play_at`, `stop_shot`, `stop_shots`)
- looping handles with volume lerp on a shared 100ms interval (`create_sound`, `set_volume`, `release`, `is_active`, `get_snapshot`)
- duration without playing (`length`)
- the verified-safe path table `SND`
- a per-sound metadata registry plus a delivered-loudness model (`load_meta`, `get_meta`, `compute_delivered_loudness`)
- the measured loudness of the final mix (`get_output_loudness`)
- the trace tail of one play (`compute_verdict`, `format_play_detail`)
- vanilla's Lua channel play and channel config (`compute_sound_dist`, `compute_sound_pos`, `compute_channel_volume`, `get_channel_index`, `get_curr_ambient`, `read_active_channels`)
- the ogg comment of an ogg read from its bytes (`parse_ogg_comment`), and the canonical path key (`format_key`)

`play_at` opts: `position`, `volume`, `s2d`, `delay` in seconds, `type` (an `snd_type` value, the typed constructor; untyped plays as `no_sound`, which walls occlude), and `min_distance` with `max_distance` to override the file's falloff.
`unfiltered` hides the play from every seam listener: the flag is set around `play_at_pos`, whose seam fires inside the call (`script_sound.cpp:28-33`), so a tool hears the exact file another mod's listener would swap or veto.
The override is written only once the play has a voice, since `set_range` does nothing without one and builds before release 2026.11.21 crash on the distance setters then.

Vanilla's Lua channel loop (`sound_ambient.script:119-165`) keeps its math inside `update_ambient` with no callable form, so xsound holds the one cited copy that DiegeticDread, DiegeticAmbience and TestZone call.
`compute_sound_dist(min_dist, max_dist, opts)` rolls `math.random(low_end, max_dist) / 2`, low_end the band's middle above ground and its min underground, clamped to the max.
`compute_sound_pos(dist, height)` places it on a random whole-degree bearing from the actor, and `compute_channel_volume(channel, ambient_volume, opts)` is the indoor table times the slider the caller passes.
Both read the current level's underground flag unless the caller passes `opts.is_underground` for the level that plays the channel, as a tool does for a channel of another level.
`get_channel_index()` walks `environment\sound_channels.ltx` once per Lua state, the root the engine opens, so the includes merge and a DLTX overlay applies (`dltx.md`, the root-file rule).
It holds `channels[name]` (`sounds` as listed, `ambient\no_sound` kept as vanilla picks it, `min_dist`, `max_dist`, height, indoor, periods, with defaults for a missing key) and `owners[key]`, the channels that list each file.
`read_active_channels(level_name, ambient)` is the channel list vanilla's loop rotates, repeats and undefined names dropped. A per-hour cache stays with the caller.
`format_play_detail(path, dist, volume, floor)` is the shared trace tail, distance, delivered dB, verdict and profile, and the floor is the caller's.
`parse_ogg_comment(bytes)` reads the comment header's first comment, versions 0x0001 to 0x0003, from `xfs.read_bytes`. A sound's falloff is never read from a `sound_object`.

Sound metadata is a write-once registry feeding a pure loudness model.
A mod's build emits a table of per-sound measured facts, and the mod loads it once with `load_meta(rows)` (path -> `{ lufs, crest, peak, base_volume, min_distance, max_distance }`, keys lowercase with backslashes, no .ogg).
Any consumer reads a profile with `get_meta(path)`, a plain table lookup that makes no bridge call.
A mod that plays its own sounds registers a producer with `register_producer(name, find)`, and a tool asks `find_producer(path)` for the mod's label, settings and play, with the registered name as a second value, so it replays a file the way that mod plays it without calling the mod.
`compute_delivered_loudness(profile, dist, volume)` returns the delivered dB of one play at a 3D distance (nil = at-ear) and a script volume (nil = 1.0).
The model is the xray gain chain at effects slider 1.0, read from `SoundRender_Emitter_FSM.cpp` and `SoundRender_TargetA.cpp`.
It multiplies base_volume by the band fade capped at the script volume and clamps the product at 1.0.
A play under the 0.01 cull reads -120, and OpenAL's inverse rolloff from the min applies on top of the clamped gain.
The function is the runtime twin of the build-time audit, and the review players of the audio mods render their est. dB readout from it.
`get_output_loudness()` returns what that model predicts against: `ok, momentary, short_term, peak`, the EBU R128 loudness of the final mix, from xray's meter (themrdemonized/xray-monolith PR #874).
The first call starts the meter, and `ok` is false for 3 s after each start. On an exe without the reader `ok` is nil and every value -70, which tells a consumer the meter is absent.

Engine ambient sound seams (themrdemonized/xray-monolith PR #644 and #661, pending merge): the engine calls a named `_G` global at each ambient play site when the global is set.
xlibs owns those globals, so a consumer never touches `_G.*`.
It fans each call to a listener LIST via `register_ambient_listener(seam, fn)`, multiplying every listener's `{ volume_mult }` return (0 vetoes/silences, below 1 attenuates, nil = vanilla).
Any listener returning 0 vetoes, and more than one mod can trace or veto the same seam at once.
Policy-free: what to trace and when to veto lives in the listener. Inert on exes without the hooks and while no listener is registered.
Listeners are NOT cleared in on_game_start: axr_main calls module on_game_start() in filesystem order, so clearing would silently wipe a consumer that registered in its own on_game_start.

The seams (`xsound.SEAM.*`), each `fn(...) -> nil | { volume_mult }`:

- `BED` - System A per-weather background bed (CGamePersistent::WeathersUpdate). fn(section, file, pos), 0 vetoes the play, the channel still reschedules on its own period
- `MUSIC` - level music track (SMusicTrack::Play). fn(file), volume-only (0 silences the track)
- `SCRIPT_SOUND` - every sound_object play (CScriptSound). fn(file, pos, obj), pos/obj nil where the call site lacks them
- `EFFECT` - the weather-effect recording (WeathersUpdate effect block). fn(file, pos), the particle burst and wind blast play regardless
- `THUNDER` - the lightning-strike clap (CEffect_Thunderbolt). fn(file, distance)
- `RAIN` - the looped rain ambient (CEffect_Rain). fn(file), sampled at rain onset, so a veto reaches the next rain, never the rain already falling
- `HUD` - every weapon's layered sound, the player's and every NPC's (HUD_SOUND_COLLECTION_LAYERED::PlaySound, xray HudSound.cpp:317). fn(alias, parent), 0 skips the play (:398)

Every seam is asked as a play starts. A sound already playing, a bed mid-file, the rain loop or a looped wind, plays on until it ends.

### xtable.script - Table Utilities

- `clone(tbl)` - Shallow copy of a table
- `get_count(t, fn)` - Count every entry of a table (optional predicate)
- `shuffle(t)`, `sort(t, comparator)`
- `merge(...)` - Set union of hash tables. Variadic, nil-safe, returns new table.
- `subtract(base, ...)` - Set difference. Returns base keys minus all keys in remaining args.

### xttltable.script - TTL Data Structures

All three time-based structures support clock injection via `opts.clock`. Default is `os.clock` (0 luabind, wall time).
Pass `xtime.get_game_sec` for game-time expiry (2 luabind per clock call).
Use wall time for internal rate limiting and dedup guards.
Use game time for gameplay-facing timers (decay windows, cooldowns) so they respect time acceleration, sleep, and realism mods.

- `create_ttl_table(opts)` - TTL table with auto-expiry
  - `default_ttl` -> expiry seconds, `clock` -> clock function (default os.clock)
  - `:set(key, value, ttl, now)`, `:get(key, now)`, `:has(key, now)`, `:remove(key)` - false round-trips through :get (negative-cache convention, same as fifo_cache)
  - `:get` and `:has` answer missing for a row past its expiry, before the sweep removes it. They read the clock only on a hit on an expiring row and leave the removal to the sweep.
    On a game-clock table a read passes `now`, or never runs in load_state or on_game_start, where the game clock is not ready.
  - `:get_remaining_ttl(key, now)` - calls clock function for accurate expiry
  - `:set_ttl(key, ttl, now)` - moves a live row's expiry in place and builds nothing; false for a missing or lapsed row
  - The optional `now` is the caller's reading of the table's own clock, so a hot caller crosses no bridge. One table never mixes clocks: the sweep compares `now` with its last run.
  - `:get_size()`, `:get_all(now)`, `:clear()` - get_all leaves out expired rows; get_size counts rows the sweep has not removed yet
  - `:get_snapshot()` / `:load(data, expiry_of)` for save/load. `expiry_of(value)` returns a row's absolute expiry.
    A reload keeps each row's real lifetime and drops a row already past it. Without `expiry_of` the row gets `default_ttl` from load time.
- `create_ttl_counter(opts)` - Sliding window counter
  - `clock` -> clock function (default os.clock)
  - `:add(key)`, `:get_count(key)`, `:reset(key)`, `:clear()`, `:get_all()`, `:get_snapshot()` / `:load(data)` for save/load
  - `:get_count` prunes expired entries in place and allocates nothing. A per-row gate can read it on every check
- `create_token_bucket(opts)` - Per-key O(1) rate limiter with fractional accumulation
  - `capacity` -> max tokens, `rate` -> tokens per second, `clock` -> clock function (default os.clock)
  - `:get_token(key)` - Consume a token, returns true if available
  - `:check(key)` - Check availability without consuming
  - `:reset(key)`, `:clear()`, `:set_rate(rate)`
- `create_fifo_cache(opts)` - Bounded FIFO cache with ring buffer eviction
  - `capacity` -> max entries (default 128)
  - `:get(key)`, `:set(key, value)`, `:has(key)` - O(1) hash lookup
  - `:clear()`, `:get_size()`
  - Oldest entry evicted when capacity reached. Use false for negative cache entries.

### xslice.script - Time-Sliced Iteration

xslice spreads an array across frames, `step` items per frame, and visits each item once.
The queue ends after its last item, when func returns false, or on stop_queue, and on_done fires unless the stop is silent.

Pattern: time slicing, amortize O(n) work across n/step frames.
One shared `AddUniqueCall` drives all active queues.

```lua
xslice.start("campfire_scan", ids, {
    step = 100,
    func = function(id)
        if done_enough then return false end  -- early stop
        scan_entity(id)
    end,
    on_done = function() end,
})
```

- `start(name, items, opts)` - Start queue. opts: `func(item, index)`, `on_done()`, `step`
  - func returns: `false` = early stop, any other value moves on to the next item
  - Returns false if name already active or invalid args
  - Items array referenced, not copied. Do not modify while active.
- `stop_queue(name, silent)` - Stop the queue. Fires `on_done` unless `silent` = true
- `is_active(name)` - Check if queue is running

It runs O(step) per frame and ends within ceil(n/step) frames.

### xmath.script - RNG

- `select(tbl)` - Random element
- `shuffle_partial(tbl, count)` - Shuffle the first N elements; slice them for a random exact-count take
- `shuffle_back(tbl, count)` - The same shuffle drawn backward

### xmcm.script - MCM Config

- `create_config(mod_id, defaults, path_builder)` - Pre-seeded cfg table + per-key getter + load() refresher + reset(gui, msg) (every mod's mcm file uses this).
  The reset writes every default, saves, reloads, fires `mcm_option_restore_default` so the mod's own listeners follow, closes the page and shows the message as a tip.
- `register_refresh(load)` - registers a mod's loader on `on_option_change` and `mcm_option_restore_default` in the exe's PRE callback tier where it exists (`RegisterScriptCallbackPre`), else as a normal callback.
  A mod calls it once from its own on_game_start, so its other handlers read the changed values. Without it they run first on the tiered exes and read the old copy.

### xprofiler.script - Code Profiling

Source: xray-monolith/src/xrServerEntities/script_engine_script.cpp:127-196

- `new()`, `new_if(condition)` -> `:start()`, `:stop()`, `:get_us()`, `:get_ms()`, `:reset()`
- `new_if(false)` returns NOOP singleton (no overhead)
- Uses `profile_timer`, the processor timestamp counter (`CPU::GetCLK` = `rdtsc`). It counts elapsed time at microsecond resolution, not process CPU time

### xtrace.script - Tracing

- `new()`, `new_if(condition)` -> `.id` (a monotonic correlation id, no path / span hierarchy)
- `new_if(false)` returns the null singleton `{ id = 0 }` (no allocation)

### xinspect.script - Debug

- `format_table(t, max_depth)` - Table to string (cycle detection, depth cap)
- `format_userdata(obj)` - Userdata field enumeration of a live object; a released object is unsafe, since pcall cannot catch the C++ read

### xevent.script - Synthetic Callbacks

Runtime function hooking. Intercept any Lua function, emit callbacks from systems that don't have them.

```lua
-- consumer declares its event once (AddScriptCallback), then hooks a game function to fire it
AddScriptCallback("my_synthetic_event")
xevent.register_hook("xr_eat_medkit", "consume_medkit", function(orig, npc, medkit, kind)
    SendScriptCallback("my_synthetic_event", npc, medkit, kind)
    return orig(npc, medkit, kind)
end)
```

- `register_hook(module, func, wrapper)` - Wrap function, returns success; false when the key is already hooked, and the second wrapper never runs
- `is_hooked(module, func)` - Check if hooked

**Naming convention:** prefix synthetic event names by the owner's namespace to avoid collision with engine callbacks (for example `<prefix>_npc_medkit_use`).

**How it works:** Lua functions are table entries. We save the original, replace with wrapper that calls original + emits callback. No engine modification.

### xpda.script - PDA/Map

- `show_tip(msg, ms)` - A plain HUD tip through `news_manager.send_tip`, false without an actor
- `publish_news(caption, msg, icon)` - PDA message
- `show_npc_tip(npc, msg, opts)` - NPC-attributed tip
- `add_squad_marker(squad_id, opts)`, `remove_squad_marker(squad_id)`, `clear_squad_markers()`
- `add_entity_marker(id, opts)`, `remove_entity_marker(id, marker_type)`
- `start_news_hook()` - idempotent; wraps the vanilla `send_tip` sinks so every drawn PDA line stamps a shared last-news clock. Dormant until a consumer calls it; the wrap installs once no matter how many mods start it (`xevent.register_hook` refuses a second wrap).
- `get_last_news()` - real-sec `os.clock` of the last PDA line from any source, 0 until the hook runs. A consumer gates its own flavour output on `os.clock() - get_last_news() < window`.

### xstring.script - Interpolation

- `format_template(str, vars)` - `"Hello {name}!"` -> `"Hello World!"`

### xtime.script - Game Time

- `get_game_sec()` - Game-seconds since epoch (cached start_time, invalidated on on_game_start)
- `get_game_time()` - Engine CTime for the current in-game moment (nil when no level)
- `get_time_hm()` - Current in-game hour and minute via CTime:get() (nil, nil when no level)

### xfs.script - Filesystem

The single sanctioned filesystem home. Consumers call xfs for file io, so the fs surface lives in one place.

- `read_folders(mount, dir)` / `read_files(mount, dir, ext)` - Clean name lists over the engine VFS, root-only
- `read_files_deep(mount, dir, ext)` - The recursive file list, subpath-qualified names
- `read_file(path)` - Whole file as a string, nil when unreadable (libc io on a real path)
- `read_bytes(path, count)` - The first bytes of a file in binary mode, or the whole file with no count. `read_file` is text mode, and a Windows text read stops at a 0x1A byte
- `write_file(path, text, append)` - Write or append, false on an open failure or a failed write
- `remove_file(path)` - Delete through the engine FS, or through kernel32 when the index does not know the file (os.remove is absent in the game's Lua sandbox), true when the file is gone
- `resolve_path(mount, rel)` - Mount-relative path to the full VFS path (wraps getFS():update_path)
- `has_file(mount, rel)` / `update_index(mount)` - Whether the engine's file index knows a file, and a rescan of a mount's loose files so it sees new ones
- `register_mount(mount, parent, rel)` - A folder under a mount gets its own mount, so `update_index` rescans that folder alone, false on an exe without `FS_Path` (PR #880)
- `read_disk_entries(path)` / `read_drives()` / `is_file(path)` / `is_folder(path)` / `create_folder(path)` / `clone_file(src, dest)` - Real folders and files on disk through kernel32 over LuaJIT ffi.
- `format_dir(path)` / `get_parent_dir(dir)` - A folder path with backslashes and one trailing backslash, and its parent, `""` above a drive root.
  The declarations carry `xfs_*` names through `__asm__`, and no other mod's ffi.cdef can clash with them. The declare and load run in one pcall, as xnet binds, so a failed bind leaves xfs without kernel32.
  lfs.dir is never used, because it keeps the Win64 find handle in a 32-bit long, and on an exe without the fix the first call stops the calling script.

### xnet.script - HTTP

xnet sends HTTP(S) requests from Lua through the OS `winhttp.dll` over LuaJIT ffi, inside the game process, and xlibs ships no binary for it.
The earlier xnet shipped `xnet.exe`, which antivirus flagged, and `7598686` removed it.
Lua over the OS `winhttp.dll` is allowed, and a shipped exe or dll and an HTTP client in the engine are not.
Windows and Wine/Proton both carry `winhttp.dll`. xnet loads it from the system folder Windows reports and never by bare name, because a bare name searches the game's bin folder first.
A request blocks the game thread until the reply. `timeout_ms`, 10 s by default, caps each step: resolve, connect, send, receive, the response headers and every read.
WinHTTP waits 90 s for the response headers unless told otherwise, and xnet sets that wait to the step cap as well.
`budget_ms` limits the whole request, and xnet cuts each step's cap to the time left, and a request ends about one step past the budget at worst. Without a budget the total has no bound.
WinHTTP follows at most 3 redirects and never leaves HTTPS for HTTP. xnet refuses a header name or value that holds a line break.
On Windows 8.1 and later the session reads the system and browser proxy, and it falls back to the WinHTTP registry proxy where Windows refuses that mode.
Wine accepts the mode and connects without a proxy. Its declarations carry `xnet_*` names through `__asm__`, as xfs does.

- `is_ready()` - Whether ffi and `winhttp.dll` are available
- `run_request(opts)` - One request the caller composes: url, method, headers, body, timeout_ms, budget_ms. Returns ok on a 2xx, the HTTP status, the reply body, or a reason
- `push_github(opts)` - Commit one file to a GitHub repo through the Contents API: repo, path, content, token, branch, message, budget_ms
  The current sha comes from the folder listing, which works for files of any size, and a failed listing stops before the write. xnet keeps the token in memory only.

### xcui.script - Game UI

Primitives for X-Ray's game UI, the CUI window family, and ImGui stays out. They build any window from its layout and know nothing of the window they build.
X-Ray lays every window out on a 1024x768 grid and stretches it to the screen, so a box looks a third wider on 16:9 (xray/xrGame/ui_base.cpp:114).

- `build(xml, wnd, spec)` - Every control a layout lists, built in spec order, which is the draw order, and returned by layout name.
  The kinds are static, text, frame, frame line, button, edit box and list box, and the window registers the last three for callbacks.
- `get_names(prefix, count)` / `get_controls(controls, names)` - Numbered layout names such as rows, and the controls behind a list of names
- `get_color(r, g, b, a)` - A color built once per value, safe in code that runs in game
- `get_clipped(text, width)` - Text cut to a fixed width with a trailing ~
- `push_line(lines, text, count, width)` / `set_lines(controls, lines)` - A bounded list of clipped lines, newest first, and its display on a set of text controls
- `get_list_place(list)` / `set_list_place(list, place)` - A list's selected row and scroll position, read on close and put back once the rows are in
- `is_close_key(is_taken, dik, action)` - An Esc press nothing in the window took

A box gets its true shape on a wide screen from the layout's `_16` and `_21` copies, which X-Ray itself loads by screen shape (xray/xrGame/ui_base.cpp:298-330).
A list box is never resized after it is built, because its scrollbar is placed once, at the width it had then (xray/xrGame/ui/UIScrollView.cpp:84-90).

Any mod's window can draw the icons xlibs carries. `textures/ui/xlibs_icons.dds` holds Tabler Icons (MIT), each 30 px, white on clear.
`configs/ui/textures_descr/xlibs_icons.xml` names each one `xlibs_icon_` and the Tabler name with `_` for `-`.
X-Ray reads every file of that folder at start (xray/xrGame/MainMenu.cpp, `CMainMenu::ReadTextureInfo`).
A layout draws an icon by its id in a 16-unit static and tints it with the texture color. The words that name it stay in the string table of the mod that draws it.
stalker-dev `tools/tz-icons.py` writes both files from its table of the icons the mods use.

### xconst.script - Engine Sentinel Constants

X-Ray engine sentinel values extracted from C++ source headers.

- `INVALID_ENTITY_ID` - u16 MAX (65535), from alife_space.h:39
- `INVALID_LEVEL_VERTEX_ID` - u32 MAX (4294967295)
- `INVALID_GAME_VERTEX_ID` - u16 MAX (65535), GameGraph::_GRAPH_ID(-1) at xrServer_Objects_ALife.cpp:369
- `INVALID_BONE_ID` - u16 MAX (65535). `game_object:get_bone_id` returns it for a bone name the skeleton does not have
- `ACTOR_ENTITY_ID` - 0 (engine convention: actor allocated as the first server slot, `db.actor:id() == 0`)

### xdata.script - Static Data

Static tables keyed by section or smart name, read at call time.

- `npc_roles` - NPC section to its roles (trader, medic, mechanic, guide, guard, bodyguard, leader, quest) and faction. The role buckets (`traders`, `medics` and the rest) derive from it at load.
- `unscriptable_npcs` - The union of the `npc_roles` sections, NPCs mods never move or despawn. Read by `xcreature.is_unscriptable` and `xsquad.is_permanent_squad`
- `campfire_smarts` - Smarts owning a map-placed campfire. Read by `xsmart.has_campfire`
- `hub_smarts` - Hubs: smarts where a trader, medic or mechanic works, each by its service NPC's registration, its config job or its profile name. Read by `xsmart.is_hub`
- `points` - Named places in the world, each `{ level, pos = { x, y, z }, radius }`, measured by probe. Read by `xsmart.create_live_smart`

### xactor.script - Actor Helpers

- `add_info_portion(info_id)` - Give info portion to actor (nil-guarded)
- `get_talking_npc()` - The NPC the actor is talking to, or nil

### xanimation.script - NPC Animation Entries

- `add_prop(anim_name, prop)` - Adds a prop to a state manager animation entry: attached after the first put-on motion, released after the first put-away motion, each step once.
  Additive, so another mod's edit of the same entry stays. A mod calls it from `actor_on_first_update`, after every `on_game_start` has set the entries, and again on each map, since the Lua state reloads.

### xlibs.script - Package Metadata

- `get_version()` - Version string (e.g. "1.2.3")
- `is_compatible(required)` - Semver check: same major, actual >= required
- `run_update_check(manifest, opts)` - Whether a newer release of one mod exists: one GitHub request (`damiansirbu-stalker/<name>`), stored, and `opts.skip_launch_marks` asks past this launch's checked and offline marks, within its own 5 s budget. Returns the message for the player
- `show_update_check(manifest, gui)` - The Check for update button: runs the check with `opts.skip_launch_marks`, closes MCM, and shows the answer on the menu's message line and as a tip in game
- `get_manifest()` - The xlibs manifest, which lets xlibs check itself like a mod
- `show_update_news()` - The day's PDA message listing every mod with a newer release, posted once a day
- `get_update_status(manifest)` - The text and state (newer, current, offline, unchecked) of a mod's stored check, for the update line in its MCM. It never makes a request
- `run_update_check`, `show_update_check` and `show_update_news` return what they did after their message: the outcome, the HTTP code and the failure, or the count and whether it posted. xlibs logs nothing, so the caller traces them

Each published mod checks itself. The shared `_init` gate calls `run_update_check(manifest)` in `on_game_start`, during the loading screen, and writes the answer to the mod's log.
The player can turn it off with Check for updates at launch. The gate reads that option from `axr_options.ltx` at the MCM path the manifest's `mcm` names, and a mod without `mcm` never checks.
The gate's `show_update_check` forwards the Check for update button in the mod's Development tab.
MCM hides the main menu that owns the message line while it is open. The button closes MCM first, as the xmcm reset does.
A request blocks the game thread. The automatic checks of one load share a 5 s budget and run once per launch per mod, and a click gets a separate 5 s budget.
Every load and level change builds a fresh Lua VM. The launch is therefore the process start stamp `os.time() - os.clock()`, and the load's budget starts unset on every load.
Each mod keeps its state in a separate file on the appdata root, `<name>_update.txt` (`alifeplus_update.txt`), with its release `tag` and the launch it was `checked`.
`xlibs_update.txt` holds the tag and check of xlibs, plus two marks xlibs keeps for every mod.
`offline` is the launch that found no network, and `notified` is the day of the last PDA message.
A reply with no status code marks the launch offline and skips the rest of its automatic checks. A check that skips the launch marks and succeeds clears the mark.
403 or 429 reads as GitHub's limit, 404 or a tag that is not x.y.z as no release, and any other failure as GitHub unavailable.
The update line under the compatibility line at the foot of the mod's MCM page shows the stored check.
The gates no longer post the PDA message. `show_update_news` and its `notified` mark stay, marked above the function, while the released AlifePlus 1.8.10, AlifeBalance 1.1.5 and AlifeGuard 1.4.0 call it at load, and go once those three are released again.
The gate writes its lines through the mod's own logger, named like the mod, one tick after the first frame, once the mod has applied its MCM log level. The checks' traces are DEBUG lines.
Each gate whose check is on also runs the check for xlibs, whose launch mark lets only the first gate ask.
xlibs itself registers no callback, as the xlibs Rules require, and its day mark keeps the PDA message to one.
The list comes from manifests already loaded, read with `rawget(_G, name)`. The check never loads another author's script.
Every player text lives in `ui_st_mcm_xlibs.xml` under `st_xlibs_update_*`, in English and Russian.

### xlibs_mcm.script - MCM Info Page

MCM registration for xlibs. Banner slide, description, and dynamic version text via `ui_hook_functor`, with the update notice for xlibs.

### xcompat.script - Compatibility Aliases

The one home for compatibility aliases. `on_game_start` installs each alias into its module, and this section names each one's consumer and when it goes.

- `xcombat.find_flee_lane`, `xcombat.find_cover`, `xcombat.COVER` - for Nemesis Spawn System (`nemesis_core.script`, `nemesis_chase.script`). `find_flee_lane` aliases `find_free_lane`, and `find_cover` routes NEAREST to `find_any_cover` and BEST to `find_good_cover`, owned by the NPC. Drop once Nemesis moves.
---

## Patterns

- **NOOP singleton**: `new_if(condition)` returns real or NOOP object. No overhead when disabled.
- **Lazy init**: first access creates resource, subsequent access returns cached.
- **TTL cleanup**: expired entries pruned on access or periodic sweep.
- **Local caching**: `local time_global = time_global` for hot paths.
- **Guard clauses**: early return on nil/invalid, max 2 nesting levels.
- **Time slicing**: spread O(n) iteration across frames via `AddUniqueCall` + step index, each item visited once.
- **Dormant start function**: when an xlibs feature needs a hook on a vanilla function or a callback, xlibs ships a `start_*` function and never installs the hook itself.
  The function installs the hook through `xevent.register_hook`, which refuses a second wrap. Any number of consumers can call it.
  Each mod that uses the feature calls it from the mod's `on_game_start`. `xpda.start_news_hook` and `xcreature.start_trader_hook` are the models.
  A wrapper installed in an xlibs `on_game_start` breaks the Passive library invariant, and every player of every mod pays for it.

---

## Engine Protection Reality

X-Ray's `alife():release()` and `SIMBOARD:remove_squad()` have no built-in protection.
Any script call will unconditionally destroy the entity and all children (cascading through squad member cleanup, smart terrain unregistration, and server_entity_on_unregister).
All NPC/squad protection is script-side. The engine tracks story_id objects in a registry but does not block their removal.

This means every mod that releases or scripts squads must implement its own guard chain.
xsquad provides four guards (`is_permanent_squad`, `has_active_role`, `is_task_target`, `is_scripted`) that match Anomaly's own protection layers in sim_offline_combat.

---

