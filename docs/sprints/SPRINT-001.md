# Sprint 001 — Full-game private co-op for Keep

**Status** `complete`

**Closure** On December 11, 2026, the user closed Sprint 1 based on the implementation and automated evidence. The human playtest and clean-machine checks are follow-ups.

## Source requirements and scope

The source is the multiplayer discussion and the planning interview. The user confirmed the **whole game**, **Windows and macOS**, and **Tailscale with individual accounts**. They also want multiplayer support to be expected for new gameplay. Keep currently exposes one playable title mode, **Defend the Keep** at Crown Terrace. This sprint ports that full mode. The one-enemy pilot is an engineering checkpoint and the last phase verifies the complete ten-wave campaign. [Current title modes](../../source/title/title_screen.tscn) · [Current campaign](../../keep_demo.tscn)

| ID | Requirement |
| --- | --- |
| R1 | One player hosts from the game and plays. Up to four friends join the private lobby by IP. Use the host’s shared Tailscale address across homes and support the same build on LAN. Deliver downloadable Windows and macOS builds that can play together. |
| R2 | Each player chooses Warrior, Ranger, or Caster, with independent input, camera, targeting, HUD, menus, death, and respawn. Keep the existing offline entry playable. |
| R3 | Port all ten waves and all twelve player skills, including the existing gold and skill shop, healer-controlled intermissions, NPCs and enemies, revival ward, and victory/defeat. Everyone sees one shared battle and result. |
| R4 | Run the two-home combat pilot first. Verify a five-person campaign on standalone builds, including departure, host loss, and starting a second session without restarting the game. |
| R5 | Treat multiplayer as a requirement for new gameplay going forward. Document where new features execute, how they reach the other players, and how to verify them in co-op and solo. |

**Scope boundary.** The shipped title mode defines gameplay parity. Prototype scenes and assets outside that mode stay outside this sprint. Follow-up options include public discovery, Steam integration, dedicated hosting, host migration, mid-match join and reconnect, and persistent profiles. [Playable entry](../../source/title/title_screen.tscn) · [Class catalog](../../source/skills/skill_catalog.tres)

## Completion evidence

| Requirement | Phases | Verification | Evidence |
| --- | --- | --- | --- |
| R1 | 1, 2, 5 | Same build revision joins over LAN and Tailscale. Five seats work, an extra client cannot play, and matching Windows/macOS packages launch and interoperate. | Five seats, sixth-seat refusal, occupied port, build mismatch, same-machine LAN and Tailscale IPv4 joins. Three packages exported with verified ZIPs. Native macOS launch and Windows x64 launch under CrossOver. Cross-runtime match used an instrumented copy. Clean Windows and two-home checks remain. |
| R2 | 1–5 | Independent class, controls, camera, target, HUD, and menus. Death/respawn rebinds the right player. Original solo flow passes regression. | Title and solo regressions, independent classes and inputs, local menus, and a guest camera/HUD rebound after respawn. Obsolete action and motion are rejected. |
| R3 | 2–5 | All twelve skills pass the matrix below. All ten waves, purchases, NPC and ward interactions, and both terminal outcomes are verified. | All twelve skills demonstrated a host-confirmed release and representative authored effect. Five processes exercised the ten-wave progression, two buyers, healer requests, ward outcomes, warnings, victory and defeat. Additional detailed skill matrix edges and gameplay balance remain for acceptance. |
| R4 | 2, 4, 5 | Two players complete the pilot across two homes before expanding. Five humans play a full exported campaign. Departure, host loss, and same-process reuse are observed separately. | Local combat pilot, five-process campaign, host termination and host/guest leave, and same-process lobby reuse passed. The two-home player pilot and five-human exported playtest remain. |
| R5 | 1, 5 | A contributor can use the documented authority and testing rules to extend an existing skill or encounter feature on both paths. The repo instructions point to the guide. | Contributor rules and player setup are linked from the repository. The co-op smoke drivers run alongside solo verification. |

## Architecture and adopted decisions

- **Playing host.** Use Godot ENet in a listen-server topology. The host also has a player seat. Use UDP 7000 by default and support manual IPv4 address entry. Place RPCs at the same stable node path under the co-op session scene on each peer. That scene owns the connection through lobby, loading, match, and results. Use the existing title mode list to enter co-op. The host starts with two to five ready players. On a failed load, invalidate that load and return the remaining seats to the lobby. Admission closes during loading and play. [Godot ENet](https://docs.godotengine.org/en/stable/classes/class_enetmultiplayerpeer.html) · [Godot RPCs](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html#remote-procedure-calls) · [Title flow](../../source/title/title_screen.gd)
- **One gameplay simulation.** The host owns movement, world collision, rolls and immunity, targeting validation, cooldowns, resource spend, damage, effects, AI, objectives, waves, gold, unlocks, and respawn. Each player owns device input, camera, local selection and previews, and UI. On clients, passive replicas show host state and offer query-only shapes for picking. Share the arena’s authored geometry, routes and defender placements with solo and leave the existing solo title behavior available. Select simulation roles before entering the scene tree. The solo controller, live combat NPCs, and autostart timers belong outside guest presentation. [Arena wiring](../../keep_demo.tscn) · [Player scene](../../source/player.tscn) · [Solo lifecycle](../../source/player_spawn.gd)
- **Identity and messages.** Associate a remote command with its actual ENet sender. Route local host commands through the same validation and physics queue. Keep separate IDs for the match, the stable player seat, each actor life, and each effect. Send bounded inputs and requests for actions, targets, interactions and purchases. Resolve range, visibility, team, life, surface, costs and cooldowns on the host. Keep Godot object IDs and references local. Use reliable ordered delivery for lobby/lifecycle, action edges, purchases, and confirmed releases and results. Send latest-wins movement inputs on a separate channel and independent bounded snapshots with host ticks on another. A new actor gets initial state and snapshots repair missed pose updates. Tag commands by life, sequence and input generation so duplicates and stale inputs cannot move a respawned player or undo a pause or result. [Godot networking and channels](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html#channels) · [Current cast logic](../../source/skills/player_skills.gd)
- **Responsiveness and menus.** Start with responsive local camera, aim and pending-action feedback, and interpolate replicas. Log host confirmations and client timing in the pilot. If the guest cannot steer or intentionally dodge from visual cues, tune pacing and buffering, then add owner-only movement prediction and reconciliation if needed. Repeat the pilot after any prediction change. Dodge immunity and damage use host state. Opening a local menu or losing focus clears held inputs, queued actions and auto-attack. Resume requires fresh input. A started non-repeat cast or roll can finish under existing rules. A launched projectile keeps its source through death or disconnect and lives within the match’s effects container. Host termination frees all pending work and returns clients to title with a reason. [Player motion and roll](../../source/player.gd) · [Projectile lifetime](../../source/projectiles/combat_projectile.gd)
- **Progression and intermission.** Keep current prices, class slot order, reward amounts and fresh-run resets. Proposed co-op policy is personal gold credited to the player whose attack lands the killing blow. Keep attribution through respawn, award a kill once, and preserve the current payout rules for defender kills. Purchased skills and gold live on the seat and survive a death. The host validates vendor availability, range, life, unlock eligibility, price and request ID at purchase time. Any living player in range can ask the healer to advance the intermission. First valid request wins. If combat starts while a shop is open, the shop closes and late purchases are rejected. A player shopping never pauses the campaign. Gold sharing or rebalance can be revisited if five-player evidence shows a problem. [Current progression](../../source/skills/skill_progression.gd) · [Shop behavior](../../source/skills/skill_shop.gd) · [Wave progression](../../source/enemies/enemy_spawner.gd)
- **Campaign rules.** Preserve all ten authored waves, group compositions, spawn routes and delays as the parity baseline. The host owns intermission, healer recovery and the revival ward with its authored spawn cadence and lifetime. The ward revives fallen non-king defenders. Resolve victory or defeat once, with king death taking priority if the king and final enemy die in the same tick. Keep wave accounting independent of scene teardown. Preserve authored balance initially and record any five-player tuning as an explicit decision. [Waves and results](../../source/enemies/enemy_spawner.gd) · [Ward rules](../../source/pickups/revival_ward.gd) · [Ward timings](../../source/pickups/revival_ward.tscn)

## Implementation

### Phase 1 — Session, lobby, and solo baseline

**Requirements** R1, R2, R4, R5. Record a solo baseline through the real title using class selection, combat, pause, respawn, healer/shop and title return. Confirm which Windows and macOS architectures the group has and which two machines can do the pilot.

- [x] Add **Private Co-op** to the existing title mode list. Add Host, Join by IP, class and ready controls and a labeled roster. Account for one host plus four ENet guests, verify build/protocol compatibility, and release pending connections on refusal, timeout or leave. A full lobby may be refused at the ENet boundary, so make timeouts actionable and give specific reasons when the application handshake runs.
- [x] Load an empty match using the real session and scene path. Require each current participant to acknowledge the same load generation before sending initial state and starting simulation. Cover a delayed or departed peer, failed load, retry on the same port, and a new clean session. Host exit sends a bounded graceful notice and closes. Abrupt disconnect uses the local connection-lost path. A guest leaving clears only that seat.
- [x] Add the multiplayer contribution guide and link it from the repository instructions before feature work starts. Apply the authority, guest presentation and solo verification rules to the rest of this sprint and future gameplay.
- [x] Add a narrow two-process smoke driver using the production session API for admission, loading, and teardown. This catches cross-process and repeated-session failures that solo checks cannot exercise.

**Files** Modify `source/title/title_screen.tscn`. Create `source/multiplayer/coop_session.tscn`, `source/multiplayer/coop_session.gd`, `source/multiplayer/coop_match.tscn`, `source/multiplayer/coop_match.gd`, `tests/multiplayer/session_smoke.gd`, and `docs/multiplayer.md`. Add a guide link to `AGENTS.md`. Reuse `source/title/game_mode.gd` and `source/title/title_screen.gd`.

**Verify** Headless loopback passes for host and client. In two desktop windows, choose classes independently, join, cancel an unreachable join, drop a client during load, retry, and return to solo. Check an occupied port and a mismatched build separately.

### Phase 2 — Two players, one Shambler, two homes

**Requirements** R1, R2, R3, R4. Start after Phase 1 passes. Use the same session and court that the full campaign will use, with a temporary authored proof encounter consisting of two Warriors and one Shambler.

- [x] Reuse the existing Crown Terrace geometry and routes. Extract terrain, lighting and static collision as needed. Keep the solo scene's route, king, healer, vendor and signal references valid. Create the authoritative player body and an independently bound local view. Retain the host's roll motion and melee origin used by the real combat rules. For guests, adapt click/Tab targeting and HUD state to replica IDs and snapshots, with pick-only collision.
- [x] Sample movement, facing, jump, dodge and aim on the owning machine. Send primitives to the host. Add compatible pose and animation feedback, hit/dodge cues and owner resource/cooldown state. Rebind the camera and HUD to a new actor life after a host-timed respawn. Keep popups and projectiles under match-owned effects parents so freeing the match also frees deferred feedback.
- [ ] Export the proof for the confirmed Windows and macOS pilot machines using matching Godot templates. Exercise the two-window scenario first, then let two people in separate homes join with their own Tailscale accounts. Keep entry to the proof scenario out of the final player build.

**Files** Create `source/world/crown_terrace.tscn`, `source/multiplayer/coop_player_view.gd`, `source/multiplayer/actor_replica.tscn`, `source/multiplayer/actor_replica.gd`, `source/multiplayer/coop_replication.gd`, and `export_presets.cfg`. Adapt `keep_demo.tscn`, `source/player.tscn`, `source/player.gd`, `source/projectiles/projectile_aim.gd`, `source/skills/player_skills.gd`, `source/skills/skill_hud.gd`, and `source/combat_numbers.gd` where needed. Reuse `source/melee/melee_skill.gd`, `source/player_resources.gd`, and the existing Shambler.

**Verify before expanding** Each player takes a turn attacking and dodging. Use one single Slash to draw retaliation, then show one strike dealing damage and one incoming strike explicitly producing the host's dodge event with one stamina spend. A roll out of reach only proves movement. Verify empty swing, cooldown, death, fresh body, obsolete action rejection and independent menus. Record RTT, owner input-to-feedback and confirmation measured on the same client clock, interruptions or corrections, and both players' ability to steer and time a dodge. Use the same sequence after network or prediction fixes. Keep feedback and gameplay checks separate from successful connection.

### Phase 3 — All class skills, gold, and unlocks

**Requirements** R2, R3, R4. Start after the exported two-home pilot passes. Reuse authored skill effects and their normal timings through one host-side cast path. Apply the same owner/replica rules to all twelve skills and the shop. Use controlled vendor availability in the integration check here, then connect it to the real countdown and intermission in Phase 4.

- [x] Route casts by seat, actor life and slot. Map targets to the host’s current actors. Check clicked surfaces, legal reach, movement collision and line of sight where the skill requires it, and revalidate delayed targets at the rule’s existing start or release boundary. Preserve cast queue behavior, resource spend at start, cooldown at release, auto-attack repeat/cancel and interaction with stun and displacement.
- [x] Replicate releases, interrupted casts, hits, status durations, traversal poses, and healing to presentation. Give each projectile an authoritative lifecycle and distinguish a piercing hit from projectile end. Exercise the following matrix from host and guest input through the shared path, using controlled targets to make each effect observable.
- [x] Move co-op progression to the stable seat and adapt the shop UI to show confirmed offers, gold and purchases. Replicate only what each seat needs for its private HUD and purchases. Test two buyers, duplicate purchase requests, insufficient gold, wave closure and respawn with unlocked slots. Test a killing shot after its caster dies, no double payout on multi-hit events, and a departed seat's already-released shot finishing safely.

| Class | Authored skills and observable coverage |
| --- | --- |
| Warrior | **Slash** target-lock repeat and free swing; **Slam** valid and blocked leaps, dodge protection and one landing blast/stun; **Crash** dash travel, a hit per enemy, displacement and stun; **Taunt** nearby enemies redirect and release the target on expiry or loss. |
| Ranger | **Shoot** target-lock, piercing and eventual projectile removal; **Agility** stamina recovery and speed effect expiry; **Predation** separate arrows to eligible enemies and cripple expiry; **Bomb Shot** valid ground targeting, flight and one area explosion. |
| Caster | **Blast** selected enemy, bounded splash and repeat; **Collapse** movement toward the center and timed stun; **Mend** the authored player self-heal and separate NPC ally-heal coverage in Phase 4; **Blink** a valid destination and rejection of a blocked or invalid destination. |

**Files** Adapt `source/player.gd`, `source/skills/player_skills.gd`, `source/skills/player_skill_movement.gd`, `source/skills/skill_hud.gd`, `source/skills/skill_shop.gd`, `source/skills/skill_progression.gd`, `source/projectiles/projectile_aim.gd`, `source/projectiles/combat_projectile.gd`, and `source/projectiles/projectile_damage.gd` where the authority or presentation boundary requires it. Reuse the definitions under `source/skills/` and the existing melee, displacement and resource rules. Extend the match replication and smoke driver.

**Verify** Record each skill and authored slot, one cost per start, one release per cast, one mutation per eligible effect target, and consistent owner HUD state. Check interrupted and stale actions, expired modifiers, invalid ground, vanished targets and client departure with casts or projectiles pending. Verify solo gold, shop, combat and respawn after the shared changes. [Class catalog](../../source/skills/skill_catalog.tres) · [Cast implementation](../../source/skills/player_skills.gd)

### Phase 4 — Ten-wave world and outcomes

**Requirements** R2, R3, R4. Wire the full host encounter after Phase 2. Its final integration follows Phase 3 so the five-player run has the complete class kits and economy.

- [x] Share the Crown Terrace defender placements and spawner dependencies with solo. Bind routes, objective, healer, vendor and ward from the owning match. Spawn five labeled players at distinct grounded positions. Start timers, AI and pickup monitoring on the host after the load barrier. Replicate wave progress, king health, defender life, NPC casts, the healer prompt, and ward state. Confirm passive replicas stay passive after a revival.
- [x] Cover Shamblers, Magma Hurlers, guards, archers, healer and king. Replicate the Hurler’s warning when it is configured and remove it on impact, expiry or teardown. Use host timing for warning countdown and wave clocks. Count scheduled groups and completed enemy lives separately from removal events. Let a live player trigger the healer once per intermission, preserving healer recovery. Validate ward collection once, its normal timing and expiry, and the king exclusion.
- [x] Settle the campaign once per match. Test all ten wave transitions and shared victory, then king death in a separate run, including the same-tick final-enemy case. Clear combat, ward and respawn work on result. Keep the co-op lobby and network usable for a fresh match. A guest departure removes their actor and queued work while the others keep playing.

**Files** Modify `keep_demo.tscn`, `source/enemies/enemy_spawner.gd`, `source/npcs/castle_defender.gd`, `source/npcs/npc_interaction.gd`, `source/pickups/revival_ward.gd`, and `source/pickups/revival_ward.tscn` where shared configuration is needed. Add `source/world/crown_terrace_defenders.tscn` if extracting placements. Review the warning hooks in `source/enemies/lava_rock_attack.gd` and `source/projectiles/ground_impact_warning.gd` and the existing prompts in `source/npcs/skill_vendor.tscn`. Extend the co-op match, replication and smoke driver.

**Verify** Run a complete campaign locally and controlled cases for concurrent shop/healer/ward actions, ward zero-revive and expiry, defeat, stale pose/effect records and cleanup during a wave. Verify the original solo menu, class, waves, shop, healer, ward, respawn and results via the title screen. Record host frame pacing, packet sizes, and guest warning-to-impact visibility in a heavy late wave with five occupied seats. Tune only against an observed failure.

### Phase 5 — Windows/macOS playtest and ongoing multiplayer support

**Requirements** R1–R5. Start once the full campaign passes locally.

- [ ] Package the same content/protocol revision for Windows and macOS with native export templates matched to the engine, targeting the group's confirmed architectures. Verify clean-machine launch on both platforms, allowing time for macOS distribution and OS security prompts. Record version, platform, architecture and checksum for each private download. Retest LAN and Tailscale with the release builds.
- [x] Write player instructions for choosing Host or Join, selecting classes, firewall setup for the host OS, and joining via the documented UDP port. Friends use their own Tailscale accounts and accept a share of the host computer. Use the host's LAN address for same-network play. Verify that a friend can install and join using the instructions. [Tailscale private game hosting](https://tailscale.com/docs/use-cases/personal-or-at-home-use/share-private-game-server)
- [ ] Run a five-human campaign with all three classes represented across Windows and macOS. Play all ten waves in one run to a shared victory, observe shop purchases and unlocks, intermissions, a ward outcome and player respawn. Verify the opposite result, client leave, host leave or loss, and a second session in focused runs. Check a sixth join attempt and an in-progress join with a vacant slot separately. Keep local automation, two-home pilot, and final human playtest records distinct.
- [x] Verify the contribution guide against the final implementation. New gameplay declares its authoritative commands and state, guest presentation, interaction with death and teardown, and solo behavior. Where a feature changes shared gameplay, exercise a playing host and guest and verify the effect, result and cleanup.

**Files** Finalize `export_presets.cfg`. Create `docs/coop-playtest.md` and finalize `docs/multiplayer.md`. Keep export packages and detailed logs under `Scratch/sprint-001/` during execution.

## File ownership summary

| Area | Planned files and responsibility |
| --- | --- |
| Entry and transport | `source/title/title_screen.tscn` and `source/multiplayer/coop_session.*` own entry, lobby, connection, protocol and scene load. |
| Match and presentation | `source/multiplayer/coop_match.*`, `coop_player_view.gd`, `actor_replica.*` and `coop_replication.gd` own case-specific simulation wiring, local controls and network presentation. |
| Shared game | `keep_demo.tscn`, `source/world/`, and the existing player, skill, NPC, enemy, projectile and ward files listed per phase own the authored rules and reusable scene content. |
| Verification and handoff | `tests/multiplayer/session_smoke.gd`, `export_presets.cfg`, `docs/coop-playtest.md`, `docs/multiplayer.md`, and `AGENTS.md` cover the integration smoke, release builds and guidance. |

## Definition of done

Unchecked verification criteria were deferred at sprint close.

- [ ] The same release revision supports private IP joins on LAN and Tailscale, plays across Windows and macOS, and has a verified download and launch for each required desktop package.
- [ ] The exported two-home combat checkpoint has a recorded pass and any change to movement prediction has been retested.
- [ ] The five-human playtest completes the ten-wave campaign with the full progression loop. All twelve skills, both objective outcomes, host and guest departure, capacity and new-session recovery have passing evidence in the scope above.
- [x] The original offline title mode passes its class, combat, pause, shop, campaign and result regression.
- [x] The playtest and contribution guides are in place, and the requirement coverage table points to evidence and any decisions made during execution.

## Risks and open decisions

- The group confirmed Windows and macOS. Confirm the CPU architectures, software versions and which machines will host during execution. Pick the private delivery location before sharing builds.
- The two-home test decides whether owner movement prediction is needed. Keep that decision and measured evidence in the record. The final heavy wave checks where a small pilot can miss responsiveness problems.
- **Proposed multiplayer policies** include personal kill credit, ending a shop visit when combat begins, and defeat taking priority on a simultaneous finish. Check economy and difficulty against a normal five-player run. Any changes to authored rewards, skill balance or wave composition belong in the record.
- The repository has no committed baseline as of planning. Recheck the working tree at execution start and preserve changes made after this plan.

## Execution record

**Execution** The full playable mode and automated checks were delivered. The sprint closed with the remaining human checks deferred. The execution baseline was a clean worktree at `2d39165`. Local execution used an Apple Silicon Mac and Godot 4.7.2.

### Phase 1 — Entry and lifecycle

- Passed the production title and lobby flow in two independent headless processes and two rendered desktop windows. Covered separate classes and readiness, a two-peer load barrier, a second match, guest leave and immediate same-port reuse.
- Passed incompatible-build refusal, occupied UDP port, cancelled join, failed scene staging and retry, peer departure during load, full lobby and sixth-client refusal, and refused in-progress admission with a free seat. Separate graceful-exit and externally killed-host cases returned guests to the title with their respective reasons. Closing the ENet transport inside its disconnect callback crashed during the abrupt-loss check. Deferring transport teardown until after polling resolved it.
- Evidence includes `desktop-lifecycle.log`, `mismatch.log`, `drop.log`, `failed.log`, `capacity-final.log`, `late.log`, `host-exit.log`, and `abrupt.log` in [the local evidence directory](../../Scratch/sprint-001/evidence/).

### Phase 2 — Local combat pilot

- Two Warriors fought one Shambler using the real terrain, body and skill scenes. A normal Slash drew retaliation. Observed ten damage from an incoming strike and a separate authoritative dodge event with one stamina spend. The guest's Slash damaged the same actor. The guest menu cleared movement, a held key did not resume it, and the camera and HUD rebound after respawn. Stale life commands could not move the new body.
- The pilot passed on the local LAN IPv4 address and the Mac's own Tailscale IPv4 address. These runs used one machine. Local ENet RTT was 7–8 ms in those runs, and the guest Slash confirmation took 268–276 ms including its 250 ms cast. Automated movement onset varied across runs. Measure steering and dodge timing again across homes before deciding whether to add owner movement prediction.
- Evidence includes `pilot-final.log`, `pilot-lan-final.log` and `pilot-tailscale-self-final.log`. The proof scenario is selected only by the automation, with no title entry or test scripts in the release archive.

### Phase 3 — Classes and economy

- The three-process skill driver confirmed a representative authored effect from each of the twelve slots. It repeated with the Ranger and Caster hosting so that the same slot and command path were exercised from both sides. Verified strike damage, leap impact and stun, dash impact and displacement, taunt, projectile damage, stamina and speed recovery, cripple, ground detonation, collapse stun, self-heal and teleport.
- The five-process driver checked independent host and guest purchases, retrying an already learned slot without paying again, vendor closure, personal gold for the final blow, and fresh-run economy reset. Stable seat progression stays attached across respawns. Detailed coverage of every matrix edge, modifier expiry, and a departing caster's in-flight kill still needs focused acceptance evidence.
- Evidence includes `skills-final.log`, `skills-ranger-host.log`, `skills-caster-host.log` and `campaign-diagnostic.log`.

### Phase 4 — Shared campaign and solo regression

- Five automated processes loaded separate, grounded bodies. The host exercised every authored wave and enemy group. A remote Ranger advanced the nine intermissions, and the host checked ward revival, zero-revive collection and expiry. All five saw victory. A second match verified a clean economy and simultaneous-win-candidate defeat priority. The driver used controlled spawn timers and enemy health, to check progression and replication. Campaign difficulty still needs a normal playthrough.
- Wave 10 held at least 30 live enemies. A batch of eight poses was 936 bytes excluding RPC and transport overhead. The sampled host physics interval was about 16.1 ms. All four guests observed the Magma Hurler warning appear and clear, with the measured display interval around 1.36 seconds. Evidence is in `campaign-diagnostic.log`. The final source retest passed the same checks in `campaign-release-source.log`.
- The original title entry, pause/restart, progression and all ten solo waves were exercised. The focused `solo-combat-current.log` and `solo-defeat-current.log` checks passed keyboard Slash, respawn, defeat and restart using the current scene nodes. The pre-existing shop fixture's timing-dependent single-Shambler Slash assertion failed on the clean baseline and rerun. Its purchase, progression, respawn and result assertions passed. The older defeat fixture also uses stale UI node paths. The maintained wave fixture passed its solo victory and defeat checks. Godot's dummy renderer reported the same material diagnostic in baseline and regression tear-downs.

### Phase 5 — Packages and acceptance

- Built `sprint-001.0.1` with the standard Godot 4.7.2 export templates for universal macOS, Windows x86_64 and Windows ARM64. The pilot group did not specify CPU architectures, so the packages cover both desktop architectures. Validated ZIP integrity, [SHA-256 checksums](../../Scratch/sprint-001/builds/SHA256SUMS.txt), the universal Mach-O architectures, and the macOS ad-hoc signature.
- The unmodified macOS application booted natively, and the unmodified Windows x86_64 executable booted in CrossOver. The release check caught a binary resource load cycle around the player and skill catalog. Passing the movement input reader as a callable and loading the match scene at runtime removed the dependency cycle. An instrumented copy using the same export runtimes and game scenes completed a cross-runtime lobby, match load, independent class/camera binding and shared defeat. Native Windows x86_64 and ARM64 clean-machine launch, clean-macOS distribution, a real two-home Tailscale pilot, and the five-human campaign remain unverified.
- The [player setup guide](../coop-playtest.md) and [contributor guide](../multiplayer.md) record the LAN and Tailscale entry points and the authority, guest presentation, cleanup and validation conventions.

Run the session smoke in two terminals from the project root.

```sh
mkdir -p Scratch/sprint-001/evidence
godot --headless --path . --log-file Scratch/sprint-001/evidence/host.log --script res://tests/multiplayer/session_smoke.gd -- --role=host --port=7000
godot --headless --path . --log-file Scratch/sprint-001/evidence/guest.log --script res://tests/multiplayer/session_smoke.gd -- --role=guest --host=127.0.0.1 --port=7000
```

## Outcome handoff

Private co-op and the automated implementation checks are available. Local release archives are [macOS universal](../../Scratch/sprint-001/builds/Keep-macOS.zip), [Windows x86_64](../../Scratch/sprint-001/builds/Keep-Windows-x86_64.zip), and [Windows ARM64](../../Scratch/sprint-001/builds/Keep-Windows-ARM64.zip). A co-op session with a friend is the planned follow-up. The two-home pilot, clean-machine launches, and five-player campaign still have unchecked verification criteria.
