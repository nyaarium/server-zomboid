# Extraction Mode server patch

Workshop item: `3785397275`.

Patch file: `docker/patches/3785397275/mods/ExtractionMode/42/media/lua/server/ServerPatch_ExtractionMode.lua`.

## Rules

### Settings

The patch sets these at every start. An edit to `servertest_SandboxVars.lua` does not last on a running server: Immersive Blackouts saves that file from memory at every outage.

| Setting | Value |
|---|---|
| `RaidMode` | 2, Free Roam |
| `DisableRaidLocationAfterDeath` | 3, Not Blocked |
| `ExtractionRadius` | 40 tiles, the maximum |

Change a value in the `settings` list at the top of the patch file.

### Solo Free Roam

Free Roam raids only.

- Solo: the raid has one member, and no one else lives in that member's hideout. A group keeps the mod's rules.
- A solo player drops with Extraction on.
- Extraction turns off after 5 seconds outside the landing town. The player must have been inside the town first. The map shows no border, as in plain Free Roam.
- While off: no hordes. Extraction points stay. Re-entering the town changes nothing.
- Firing a flare turns Extraction back on and restarts the horde timer.
- A solo raid never closes while its member is logged out.

### Hordes

All raids.

- The mod orders every horde zombie to walk to a raid member's exact position: once at spawn, then again every 5 seconds. The patch drops those orders.
- While a horde is active, the patch plays a noise every 5 seconds on a random tile near a random raid member. Reach 100, volume 10.
- The scatter shrinks from 100 tiles to 20 over the horde's active time, which is 1 game hour.

### Landing

Raids that keep their own start time, which covers Free Roam. Not the rotating shared raids of Normal mode.

- The mod clears zombies within `InsertionClearRadius` of the drop point for 5 seconds. The patch keeps that going until every landed player has moved 2 tiles.
- Zombies cannot attack a landed player until that player leaves the cleared radius.
- Both end 5 minutes after the landing.
- True invisibility is limited to admin roles in game version 42.23. Zombies may walk up to a player but cannot attack.

### Helicopter noise

Multi-hideout mode. The mod plays a noise with a 500-tile reach and volume 500 on the extraction tile every 5 seconds. A zombie leaves the noise it follows only for one over twice as attractive, so that noise outbids gunshots and shouts.

| Stage | Noise every 5 seconds |
|---|---|
| Approach, last 30 seconds | Reach 100, volume 10, on a random tile. The scatter shrinks from 100 tiles to 20 as the helicopter gets closer. |
| Arrived, rope down | Reach 12, volume 5, on the rope tile. |

A missed helicopter ends the noise. The next flare starts at the approach stage.

## After an Extraction Mode update

1. Boot the local server once so the update downloads, then stop it.
2. Check the boot log for `[ServerPatch] ExtractionMode`. The entrypoint copies the patch before the server checks the workshop. If the line is missing, boot again.
3. Run `bash patch-tests/3785397275/check-hooks.sh`. Each `MISSING` line names a mod file and the pattern it no longer has.
4. Run `bash patch-tests/3785397275/run.sh`. `PASS` means the server-side rules hold.
5. Do the in-game check below.
6. Commit, push, then `git pull` in `/root/app` on live. The patch loads at the next start.

### A hook is missing

1. Find where the mod moved or renamed the code. `git diff` does not help: the mod is not in this repo. Search the mod's `media/lua` for the old name.
2. Update the patch, then the matching `check` line in `check-hooks.sh`.
3. Run both scripts again.

### The mod moved to a new version folder

The game loads Lua from one version folder, such as `42` or `42.24`. The patch must sit in the same one.

1. `git mv` the patch's `42` folder to the new name.
2. Delete the old copy from `data/workshop/content/108600/3785397275/mods/ExtractionMode/42/media/lua/server/`. The entrypoint adds files and never removes them.

### The test fails

`run.sh` prints a diff. Left is `expected.txt`, right is the run.

- `PATCH ERROR`, `STATUS ERROR` or `NOISE ERROR`: the patch threw. The boot log in `temp/patch-test-3785397275/` has the stack trace.
- A changed value: read the hook that owns it in the table below.
- `[ServerPatch] ExtractionMode: <setting> set to <value>` as the only extra lines: the save had other settings. Run it again.
- `ABORT`: the save has fewer than two players who each own a hideout alone. Join once with two accounts in `GameMode = 2`.
- Missing lines: the server ran slow and a step ran late. Run it again.

Update `expected.txt` only when the rules changed on purpose.

## In-game check

The scripts cannot see the player's game. Check on the local server:

1. Drop solo. Stand still: no zombie comes within the cleared radius. Walk: zombies may approach but do not attack until you are 35 tiles from the drop point.
2. The HUD says `FREE ROAM` with a horde timer. The map shows no border.
3. Walk out of the town. A message announces the countdown. After 5 seconds a second message announces free roam.
4. The HUD says `FREE ROAM` with no horde timer. The `E` markers remain.
5. Log out for over 10 minutes with no one else online, then rejoin. The character is where it logged out, with all gear.
6. Fire a flare 40 tiles from an extraction point. The helicopter comes.
7. During the approach, zombies spread around the point. A gunshot pulls them away from it.
8. With the rope down, a few zombies stand at the rope.
9. A horde arrives spread over the area, not on the player's tile.

## What the patch uses

Lua paths are under the mod's `media/lua/`.

| Mod part | Use |
|---|---|
| `option ExtractionMode.<name>` in `media/sandbox-options.txt` | Set with `getSandboxOptions():set`, then saved to the sandbox file. |
| `RaidRuntime.processRaidThreats(data)` in `shared/ExtractionMode/Authority.lua` | Wrapped. Skipped while off, so no horde spawns. On a flare it restarts the horde timer before the mod reads it. Plays the horde noise while `hordeSpawned` is true, and reads `hordeActiveUntilHour` for the scatter. |
| `HordePursuit.issue(zombie, target)` in `shared/ExtractionMode/HordePursuit.lua` | Replaced with an empty function. It is the only place the mod orders a zombie to walk to a player. |
| `PvPvERaids.decorateSnapshot(snapshot, player)` in `shared/ExtractionMode/PvPvERaids.lua` | Wrapped. It builds the status sent to a player's game. While off: `lateRaidHordeEnabled = false`. |
| `hasReconnectReservation` in `Authority.lua` | Not wrapped. It closes a raid once `Util.nowMs() - disconnectedAtMs` passes the grace time. The patch sets `disconnectedAtMs` a year ahead on every tick. |
| `onInitGlobalModData` in `Authority.lua` | Resets every reservation to the restart time. The patch's handler runs after it and holds solo raids again. |
| `beginExtraction` in `Authority.lua` | Sets `STATE_EXTRACTING` when a flare is fired. The patch reads that state as the flare. |
| `finishRaidTransit` in `Authority.lua` | Sets `insertionCleanupUntilMs` and `raidStartMs` at the landing. The mod clears zombies while `insertionCleanupUntilMs` is ahead. The patch keeps moving it ahead. |
| `BoardingProtection` client command in `client/ExtractionMode/Client.lua` | Sent with `enabled = false`. The client then sets the flags it is sent and syncs them to the other clients. The patch sends `zombiesDontAttack`. |
| `protectBoardingPlayer` in `Authority.lua` | The mod's own protection makes the player invincible. The patch waits for that to end, then sets its flag. |
| `Threats.tickPvPHelicopterNoise(data)` in `RaidThreatAuthority.lua` | Wrapped. Replaced in multi-hideout mode. Reads `extractionHelicopterStarted`, `extractionEndMs`, `extractionRope`, `extractionSites` and `activeExtraction`. |
| `client/ExtractionMode/HUD.lua` | Shows plain `FREE ROAM` when `lateRaidHordeEnabled` is false. |

Raid fields read: `state`, `raidId`, `raidMode`, `selectedTownKey`, `participants`, `disconnectedRaidPlayers`, `raidSpawn`, `raidStartMs`.

Raid fields written: `disconnectedAtMs` in each reservation, `insertionCleanupUntilMs`, `hordeSpawned`, `hordeActiveUntilHour`, `hordeRetryAtMs`, `hordeAtHour`, `hordeWindowStartHour`, `hordeWindowEndHour`, `hordeWindowWarningHour`.

Patch state saved with the raid:

- `serverPatchSolo`: `raidId`, `username`, `off`, `wasInside`, `outSinceMs`.
- `serverPatchLanding`: `raidId`, `startMs`, `players`. `serverPatchLanded` holds the raid ID that already had its landing.

Patch state in the player's mod data: `ServerPatchLanding`, set while zombies cannot attack that player. A player who returns with it and has no landing loses the flag.

Hideout fields read: `owner`, `members`, through `Hideouts.homeForAccount`.

Engine facts the noise numbers rest on, from `zombie.WorldSoundManager` and `IsoZombie.RespondToSound`:

- A noise attracts a zombie by `volume * (1 - distance^2 / reach^2)`.
- A zombie following a noise switches only to one over twice as attractive, or after about 2 seconds without it.
- Zombie hearing scales the reach: Pinpoint 3, Normal 1, Poor 0.45. Worn items and weather lower it further. This server uses Normal and Poor at random.
- A zombie walks to a point near the noise, off by up to its distance divided by 2.5 on each axis.
- Vanilla firearms: volume 25 to 250, reach 60 to 200. Pistols are the quietest, at volume 25 to 75.

## Order the patch depends on

- The mod's `shared/` files load before any `server/` file.
- In `server/`, the patch file sorts after the mod's `ExtractionMode/` folder.
- Event handlers run in the order added. The patch's tick runs after the mod's tick in the same frame.
- A flare changes the state between ticks. The mod's next tick reaches `processRaidThreats` before the patch's tick, so the wrapper handles the flare.
- The mod records a logout inside its tick. The patch's tick holds the new reservation in the same frame, before an empty server pauses.
- Sandbox options load after all Lua files. The patch sets them in `OnInitGlobalModData`.

## The test

`run.sh` boots the local server twice. Never run it on a server people play on.

- It copies `0_0_TestCapture.lua` and `zz_TestRun.lua` into the mod's `server/` folder.
- The test makes raids with IDs from 9101 and moves a stand-in player in and out of Muldraugh.
- It calls the horde and helicopter noise with a fixed clock and records the noises instead of playing them.
- Boot 2 checks that the patch state survives a restart.
- It sets `PauseEmpty=false` for the run. An empty server does not tick otherwise.
- It restores `global_mod_data.bin` and `servertest.ini` at the end, and removes the test files.
- Logs and the result: `temp/patch-test-3785397275/`.

Not covered: the 5-minute end of the landing rules, and anything drawn or played by the player's game.
