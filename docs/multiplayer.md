# Multiplayer contribution guide

Keep gameplay playable offline and in private co-op. A co-op host plays in the same session and owns the authoritative gameplay simulation.

- Describe the command a player sends, the host checks at execution, and the resulting state or event guests receive. Bind a command to its real sender and current match and actor life. Validate cooldowns, costs, life, team, range and target eligibility on the host.
- Instantiate guest presentation without AI, timers, damage, progression or other gameplay processing. Use stable network IDs, host ticks and bounded messages. Keep camera, input, targeting feedback and menus local.
- Account for death, respawn, delayed messages, and departure. Own deferred work and effects under the match so they are freed when the match ends. A confirmed effect can finish after its caster dies.
- Exercise each shared change offline and with a playing host and guest. Observe the effect on both peers and verify cleanup and any affected results. Run across processes so input, scene ownership and teardown are independent.

## Session and test entry points

`CoopSession` owns ENet transport, admission, the load barrier, and match generations. `CoopMatch` owns seats, body lives, command validation, progression and the campaign. `CoopPlayerView` collects input and binds the local camera and HUD. `CoopReplication` owns the link between authoritative actors, their passive rigs, and the match's effects. Solo and co-op both instantiate Crown Terrace from the same scene.

Use reliable messages for commands that must occur once, such as actions and purchases, and for actor and effect lifecycles. Use the movement channel for replaceable held input and the snapshot channel for independent host-tick updates. A seat survives respawn, while its actor ID changes. Update the protocol when the message format changes and the content revision when the shared rules or authored content change.

Run `tests/multiplayer/session_smoke.gd` with two Godot processes using `--role=host` and `--role=guest`, on the same `--port`. Run `tests/multiplayer/gameplay_smoke.gd` the same way with `--case=pilot`. The `skills` case uses three processes with one of each class, and `campaign` uses five with one Ranger guest to drive healer interactions. The campaign driver controls spawn timing and enemy health to verify the authored wave progression and shared results. For a balance or responsiveness change, also take a normal run through the affected combat with both players participating.
