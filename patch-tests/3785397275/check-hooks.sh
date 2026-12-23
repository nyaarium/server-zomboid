#!/bin/bash
# Usage: check-hooks.sh
# Checks the installed Extraction Mode for every name and line the server patch relies on.
# Exit 1 when one is missing.
cd "$(dirname "$0")/../.." || exit 1
MOD=data/workshop/content/108600/3785397275/mods/ExtractionMode
PATCH=docker/patches/3785397275/mods/ExtractionMode
missing=0

for folder in "$PATCH"/*/; do
	version=$(basename "$folder")
	if [ -d "$MOD/$version/media/lua" ]; then
		echo "ok       version folder $version"
	else
		echo "MISSING  version folder $version (mod has: $(ls "$MOD" | tr '\n' ' '))"
		missing=1
	fi
done
LUA="$MOD/$(basename "$(ls -d "$PATCH"/*/ | head -1)")/media/lua"

# check <file> <regex> <what the patch needs it for>
check() {
	if grep -qE "$2" "$LUA/$1" 2>/dev/null; then
		echo "ok       $3"
	else
		echo "MISSING  $3"
		echo "         $1: $2"
		missing=1
	fi
}

O=../sandbox-options.txt
check $O '^option ExtractionMode\.RaidMode \{ type = enum, numValues = 2,' 'setting RaidMode, 2 is Free Roam'
check $O '^option ExtractionMode\.DisableRaidLocationAfterDeath \{ type = enum, numValues = 3,' 'setting DisableRaidLocationAfterDeath, 3 is Not Blocked'
check $O '^option ExtractionMode\.ExtractionRadius \{ type = integer, min = 4, max = 40,' 'setting ExtractionRadius, 40 is the maximum'
check $O '^option ExtractionMode\.InsertionClearRadius \{ type = integer,' 'setting InsertionClearRadius'

A=shared/ExtractionMode/Authority.lua
T=shared/ExtractionMode/RaidThreatAuthority.lua
C=shared/ExtractionMode/Config.lua

check $A '^function RaidRuntime\.processRaidThreats\(data\)' 'horde spawner, wrapped'
check $A 'then RaidRuntime\.processRaidThreats\(data\) end' 'horde spawner called through its table'
check $T '^ExtractionMode\.RaidThreatAuthority = Threats' 'threat table name'
check shared/ExtractionMode/HordePursuit.lua '^function Pursuit\.issue\(zombie, target\)' 'walk-to-player order, replaced'
check shared/ExtractionMode/HordePursuit.lua '^ExtractionMode\.HordePursuit = Pursuit' 'order table name'
check $T 'ExtractionMode\.HordePursuit\.issue\(zombie, target\)' 'orders issued through the table'
check $A 'data\.hordeActiveUntilHour = Util\.worldHours\(\) \+ 1' 'horde stays active for 1 hour'
check $T 'if data\.hordeSpawned and force ~= true then return 0 end' 'active horde flag hordeSpawned'
check shared/ExtractionMode/PvPvERaids.lua '^function Rotation\.decorateSnapshot\(snapshot, player\)' 'status snapshot, wrapped'
check $A 'ExtractionMode\.PvPvERaids\.decorateSnapshot\(snapshot, player\)' 'status snapshot called through its table'
check $A 'now - disconnectedAtMs <= graceMs' 'raid closing reads disconnectedAtMs'
check $A 'disconnectedAtMs = Util\.nowMs\(\)' 'logout reservation uses Util.nowMs'
check $A 'data\.state = Config\.STATE_EXTRACTING' 'flare moves the raid to STATE_EXTRACTING'
check $A 'data\.raidMode = Config\.isFreeRoam\(\) and 2 or 1' 'raid keeps its mode in raidMode'
check $A '^function RaidRuntime\.getRootStore\(' 'RaidRuntime.getRootStore'
check $A '^function RaidRuntime\.raidForPlayer\(' 'RaidRuntime.raidForPlayer'
check $A '^function RaidRuntime\.deliver\(' 'RaidRuntime.deliver'
check $A '^function RaidRuntime\.broadcastState\(' 'RaidRuntime.broadcastState'
check $A '^Events\.OnTick\.Add\(onTick\)' 'mod tick registered before the patch tick'
check $T 'data\.hordeAtHour = anchor \+ interval' 'Free Roam horde timer fields'
check $T 'data\.freeRoamHordeIntervalHours = interval' 'Free Roam horde interval field'
check $C '^function Config\.isFreeRoam\(' 'Config.isFreeRoam'
check $C '^function Config\.raidBounds\(' 'Config.raidBounds'
check $C '^function Config\.pointInsideRaidBounds\(' 'Config.pointInsideRaidBounds'
check $C '^function Config\.pointInsideRaidArea\(' 'Config.pointInsideRaidArea'
check $C 'GROUND_EXTRACTION_SECONDS = ' 'Config.GROUND_EXTRACTION_SECONDS'
check $C 'STATE_RAID = "RAID"' 'Config.STATE_RAID'
check shared/ExtractionMode/Util.lua '^function Util\.players\(' 'Util.players'
check shared/ExtractionMode/Util.lua '^function Util\.username\(' 'Util.username'
check shared/ExtractionMode/Util.lua '^function Util\.nowMs\(' 'Util.nowMs'
check shared/ExtractionMode/Util.lua '^function Util\.worldHours\(' 'Util.worldHours'
check shared/ExtractionMode/ModCompatibility.lua '^function Compatibility\.playerPosition\(' 'ModCompatibility.playerPosition'
check shared/ExtractionMode/Hideouts.lua '^function Hideouts\.isShared\(' 'Hideouts.isShared'
check shared/ExtractionMode/Hideouts.lua '^function Hideouts\.homeForAccount\(' 'Hideouts.homeForAccount'
check shared/ExtractionMode/Hideouts.lua 'owner = owner, legacySharedAccess = legacy == true, members = \{\}' 'hideout record has owner and members'
check $A 'data\.insertionCleanupUntilMs = Util\.timerNowMs\(\) \+ 5000' 'landing sets insertionCleanupUntilMs'
check $A 'if Util\.timerNowMs\(\) <= tonumber\(data\.insertionCleanupUntilMs\) then' 'mod clears zombies while insertionCleanupUntilMs is ahead'
check $A 'data\.raidStartMs = sharedRaid and sharedRaid\.raidStartMs or Util\.timerNowMs\(\)' 'landing sets raidStartMs'
check $A 'player:setInvincible\(true\)' 'mod protection makes the player invincible'
check $A 'deliver\(player, "BoardingProtection", \{' 'BoardingProtection command'
check client/ExtractionMode/Client.lua 'if command == "BoardingProtection" then' 'client handles BoardingProtection'
check client/ExtractionMode/Client.lua 'ExtractionMode\.TransitionProtection\.restore\(player, \{' 'client restore path sets the flags it is sent'
check shared/ExtractionMode/TransitionProtection.lua 'player:setZombiesDontAttack\(baseline\.wasIgnoredByZombies == true\)' 'restore sets zombiesDontAttack'
check shared/ExtractionMode/TransitionProtection.lua 'sendPlayerExtraInfo\(player\)' 'restore syncs the flags to other clients'
check $T '^function Threats\.tickPvPHelicopterNoise\(data\)' 'helicopter noise, wrapped'
check $A 'Threats\.tickPvPHelicopterNoise\(data\) end' 'helicopter noise called through its table'
check $T 'addSound\(nil, math\.floor\(site\.x\), math\.floor\(site\.y\), math\.floor\(site\.z or 0\), 500, 500\)' 'mod noise still 500 reach on the site tile'
check $A 'data\.extractionRope = \{' 'rope position in extractionRope'
check $A 'data\.extractionHelicopterStarted = nil' 'approach flag extractionHelicopterStarted'
check $C 'HELICOPTER_ACTIVE_APPROACH_SECONDS = ' 'Config.HELICOPTER_ACTIVE_APPROACH_SECONDS'
check client/ExtractionMode/HUD.lua 'if data\.lateRaidHordeEnabled == false then' 'HUD hides horde text for lateRaidHordeEnabled false'

[ "$missing" = 0 ] && echo "All found." || echo "Something is missing. See README.md."
exit "$missing"
