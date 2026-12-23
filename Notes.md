# Operator Notes

## First boot: admin password

If the `admin` account does not exist, `start-server.sh` prompts on stdin:

```
User 'admin' not found, creating it
Command line admin password: null
Enter new administrator password:
```

`docker-entrypoint.sh` omits `-adminpassword`. Use the app server manager to respond to the prompt:

1. Start the server.
2. Watch the logs for `Enter new administrator password:`.
3. Send the password through the server console.

The account persists in the user database, so this is required only once per world. The manager
holds the stdin FIFO open with `O_RDWR`; a raw `docker exec -i` does not and can cause EOF instead
of waiting for the password.

## Granting admin

From the server console, run:

```
setaccesslevel "Nyaa" "admin"
```

Available levels: Admin, Moderator, Overseer, GM, Observer. Access persists in the user database;
players must relog for a changed level to apply.

## Workshop mods

- Mod path: `/app/steamapps/workshop/content/108600/<workshop id>/`.
- Mount: `./data/workshop`, nested inside the `./data/game` install volume.
- Separate cache mount. Survives game revalidation and reinstall.

## ZombieBuddy

- Java agent for Java mods. `docker-entrypoint.sh` copies `ZombieBuddy.jar` from its workshop item into `/app` when newer, then launches with `-javaagent:ZombieBuddy.jar=policy=allow-all --`.
- `allow-all`: every Java mod in the mod list loads without a prompt. The server has no display for approval dialogs.
- A ZombieBuddy update reaches the server one boot later. The workshop download runs after the JVM starts.
- Every player also needs ZombieBuddy installed on their own PC.

## Player join and leave lines

`docker/player-log-tail.sh` runs in the background before `start-server.sh` and echoes the current
boot's `Logs/<boot-time>_user.txt` to stdout from line 1. It ignores files present at boot and
switches to a newer `*_user.txt` when one appears. It exits with the server process. The join and
leave patterns in `server-config.json5` match these lines.

## Mod list

- `start.sh game` writes `Mods=`, `WorkshopItems=` and `Map=` from `mod-table.md` before every start.
- Change mods in the table. Edits to those three lines in `servertest.ini` are overwritten.
- The running game saves its ini from memory about every 10 minutes, so edits made while it runs are lost.

## Map load order

- `Map=` folder order. Earlier entries win. Vanilla `Muldraugh, KY` last.
- Map rows at the bottom of `mod-table.md`. Workshop ID and enabled-key validation in `write-mod-config.sh`.
- Map-cell files: `*.lotheader`, `*.lotpack`, `chunkdata_*.bin`. Spawn-location mods use `servertest_spawnregions.lua` instead.
- Map changes: save reset required. Wipe `Saves/`.

## Spawn regions

- Labels and descriptions: `<Map>.json` under `media/lua/shared/Translate/EN/`; not `map.info`.
- B41 `title.txt` layouts display the raw placeholder. McCoy Estate uses this layout.
- Client-side ordering: `MapsOrder.lua` places `Muldraugh, KY` first; `SpawnRegions()` orders the rest.
- Sandbox-only maps: Echo Creek, Fallas Lake, March Ridge, and Valley Station. Omitted from
  `servertest_spawnregions.lua`.
- Restart after region-list changes.

## Hideout onboarding table

- Multi hideout mode. Hideout slot `s` is cell `(90 + s mod 32, 75 + s div 32)`. B42 cells are 256 tiles.
- Cell `90:75`: shared lobby. Slots 1 to 512: identical copies from map `ExtractionModeHideouts`.
- Onboarding table: Shoddy Table `carpentry_01_60` at local `127,138,0`.
- World position: x = `cellX*256 + 127`, y = `cellY*256 + 138`. Slot 1: `23423,19338,0`. Slot 2: `23679,19338,0`.
- A player's slot: `playerHideoutKeys` in `Saves/Multiplayer/servertest/global_mod_data.bin`, as `<user>` then `<cellX>:<cellY>`.
- A player's position: run `save` in the console, then read table `networkPlayers` in `Saves/Multiplayer/servertest/players.db`.

## Console commands

- Give an item: `additem "<user>" "Base.LightBulb" 10`. Lit candle: `Base.CandleLit`.
- The console cannot place items in the world.
- `reloadlua` reloads only Lua files the game already loaded. Any other path: `Unknown Lua file`.

## Player setup

The server turns its mods on when a player joins. Body models load at game start, so these need a manual step.

1. In the main menu, open Mods and turn on: Spongie's Character Customisation, Tomb's Player Body, Hotsco's New Body, Hotsco's New Body - Male, Hotsco's New Body EX.
2. Leave the other Hotsco's and Tomb's entries off. The server runs without them.
3. Restart the game, then join.

Skipped: bodies and skin textures look wrong.

## Onboarding kit

Player must be online. Replace `<user>` with the account name from the join line.

```
additem "<user>" "Base.Matches" 1
additem "<user>" "Base.CandleLit" 5
additem "<user>" "Base.WaterBottle" 2
additem "<user>" "Base.Cereal" 2
```

- `Base.WaterBottle` spawns full, 1 L. Water or carbonated water at random.

## AnimSets case workaround

The engine lowercases paths while resolving `x_extends`. On Linux, that does not match mods'
`AnimSets` directories and causes `PZXmlParserException` errors.

On every boot, `docker-entrypoint.sh` creates an `animsets` symlink beside each `AnimSets` directory
under the workshop content. The patch runs at startup because workshop content is mounted and empty
when the image is built. On a fresh host, mods download after the entrypoint runs, so the first boot
may still log these errors; the next boot applies the links.

While resolving `x_extends`, the engine also lowercases the mod folder and every name below
`AnimSets`. For each mod with an `x_extends` AnimSets file, the entrypoint adds lowercase aliases
for its mod folder and for each mixed-case file and folder under `AnimSets`.

## Server patches

Server-only fixes for mods. Clients never receive them; this works because `DoLuaChecksum=false`.

- Layout: `docker/patches/<workshop id>/` mirrors `steamapps/workshop/content/108600/<workshop id>/`.
- On every boot, the entrypoint copies each patch over its installed workshop item. It skips items that are not installed.
- Add files; don't replace mod files. Put Lua in the mod's version folder under `media/lua/server/`.
- Each patch prints a `[ServerPatch]` line when it loads.
- Rebuilds on `start.sh game`. On a fresh host, the first boot skips patches for mods not yet downloaded.

Patches:
- `3120702374` Extra Gun Slot: registers the `holsterbackb` attachment location on the server.
- `3495594275` Lantern Fix: a picked-up upright candle keeps its item ID, so it can be placed upright and lit again.
- `3785397275` Extraction Mode: enforced settings, solo Free Roam, no horde pursuit, longer landing safety, quieter helicopter noise. Rules, update steps and test: `patch-tests/3785397275/README.md`.
- `3838190887` True Ballistics: server hit validation off, so strong gun hits are not counted as misses. The sandbox option alone does nothing on a dedicated server.

## Mod sandbox options

- `media/sandbox-options.txt` defaults merged into `servertest_SandboxVars.lua` on next boot.
- Existing table values preserved.
- File growth after boot expected.

## Updating the game

- `docker-entrypoint.sh` runs `steamcmd` at startup.
- Game install: `./data/game`; persistent and separate from the image.
- `STEAM_BRANCH`: `-beta` value. Default: `public`. List branches with:
  `steamcmd +login anonymous +app_info_update 1 +app_info_print 380870`.
- `STEAM_VALIDATE=1`: integrity validation for partial or damaged installs.
- Steam unavailable: warning and boot from the installed files. An empty install still fails.
- Superseded install: remove `data/game/steamapps/appmanifest_380870.acf`, then run once with
  `STEAM_VALIDATE=1`.

## Client kicked for a Lua checksum mismatch

- `File doesn't match the one on the server`: build mismatch on a **vanilla** path. Not a mod error.
- Build comparison: `grep '"buildid"' data/game/steamapps/appmanifest_380870.acf` with
  `branches.public.buildid` from `app_info_print 380870`.
- Restart after updating. Server app `380870` and client app `108600` use separate build IDs.
