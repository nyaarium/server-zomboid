-- Server-side changes to Extraction Mode. Sections: settings, solo Free Roam, noise, horde, landing, helicopter noise.
-- Update guide and test: patch-tests/3785397275/README.md in the server repo.
local Config, Util = ExtractionMode.Config, ExtractionMode.Util
local Runtime, Compatibility = ExtractionMode.RaidRuntime, ExtractionMode.ModCompatibility
local Hideouts, Threats = ExtractionMode.Hideouts, ExtractionMode.RaidThreatAuthority

local fieldStates = {
	[Config.STATE_RAID] = true,
	[Config.STATE_EXTRACTING] = true,
	[Config.STATE_BOARDING] = true,
}

----------------------------------------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------------------------------------

-- Set at every start. Other mods save the sandbox file from memory, so an edit to the file does not last.
local settings = {
	{ "RaidMode", 2 }, -- Free Roam
	{ "DisableRaidLocationAfterDeath", 3 }, -- Not Blocked
	{ "ExtractionRadius", 40 },
}

Events.OnInitGlobalModData.Add(function()
	local sandbox, changed = getSandboxOptions(), false
	for _, setting in ipairs(settings) do
		local key, value = setting[1], setting[2]
		if SandboxVars.ExtractionMode[key] ~= value then
			SandboxVars.ExtractionMode[key] = value
			sandbox:set("ExtractionMode." .. key, value)
			changed = true
			print("[ServerPatch] ExtractionMode: " .. key .. " set to " .. tostring(value))
		end
	end
	if changed then sandbox:saveServerLuaFile(getServerName()) end
end)

----------------------------------------------------------------------------------------------------
-- Solo Free Roam
-- A solo player who leaves the landing town stops playing Extraction.
-- Solo: the raid has one member, and no one else lives in that member's hideout.
-- While off: no hordes. Firing a flare turns it back on.
-- A solo raid never closes while its member is logged out.
----------------------------------------------------------------------------------------------------

local LEAVE_SECONDS = tonumber(Config.GROUND_EXTRACTION_SECONDS) or 5
local HOLD_MS = 365 * 24 * 60 * 60 * 1000

local function soloState(raid)
	local solo = raid and raid.serverPatchSolo
	if solo ~= nil and solo.raidId == raid.raidId and fieldStates[raid.state] then return solo end
end

-- A fired flare moves the raid out of STATE_RAID.
local function isOff(raid)
	local solo = soloState(raid)
	return solo ~= nil and solo.off == true and raid.state == Config.STATE_RAID
end

-- Returns the solo member, or nil and whether the raid belongs to a group.
local function soloMember(raid)
	local username
	for name, present in pairs(raid.participants or {}) do
		if present == true then
			if username ~= nil and username ~= name then return nil, true end
			username = name
		end
	end
	for name, record in pairs(raid.disconnectedRaidPlayers or {}) do
		if tonumber(record.raidId) == tonumber(raid.raidId) then
			if username ~= nil and username ~= name then return nil, true end
			username = name
		end
	end
	if username == nil then return nil, false end
	if Hideouts.isShared() then return username end
	local home = Hideouts.homeForAccount(username)
	if home == nil or home.owner ~= username then return nil, true end
	for account, resident in pairs(home.members or {}) do
		if resident == true and account ~= username then return nil, true end
	end
	return username
end

-- The mod closes a raid when every logged-out member's reservation is too old.
local function holdReservations(raid)
	local untilMs = Util.nowMs() + HOLD_MS
	for _, record in pairs(raid.disconnectedRaidPlayers or {}) do
		if tonumber(record.raidId) == tonumber(raid.raidId) then record.disconnectedAtMs = untilMs end
	end
end

local function releaseReservations(raid)
	local now = Util.nowMs()
	for _, record in pairs(raid.disconnectedRaidPlayers or {}) do
		if (tonumber(record.disconnectedAtMs) or 0) > now then record.disconnectedAtMs = now end
	end
end

local function isOutOfTown(raid, player)
	local point = Compatibility.playerPosition(player)
	return point ~= nil and Config.pointInsideRaidArea(raid, point)
		and not Config.pointInsideRaidBounds(raid.selectedTownKey, point)
end

local function announce(player, message, haloStyle)
	if player == nil then return end
	Runtime.deliver(player, "Announcement", { message = message, haloStyle = haloStyle, extendedHalo = true })
end

local function turnOff(raid, solo, player)
	solo.off, solo.outSinceMs = true, nil
	raid.hordeSpawned, raid.hordeActiveUntilHour, raid.hordeRetryAtMs = false, nil, nil
	announce(player, "Enjoy free roaming! Fire a flare at an extraction point to resume.")
	print("[ServerPatch] ExtractionMode: raid " .. tostring(raid.raidId) .. " left "
		.. tostring(raid.selectedTownKey) .. ", Extraction off")
	Runtime.broadcastState()
end

local function turnOn(raid, solo, player)
	solo.off, solo.wasInside = nil, nil
	-- A horde that came due while Extraction was off must not arrive with the helicopter.
	if tonumber(raid.hordeAtHour) then
		local hour = Util.worldHours() + (tonumber(raid.freeRoamHordeIntervalHours) or 24)
		raid.hordeAtHour, raid.hordeWindowStartHour, raid.hordeWindowEndHour = hour, hour, hour
		raid.hordeWindowWarningHour, raid.hordeRetryAtMs = nil, nil
	end
	announce(player, "Extraction mode is back on.", "warning")
	print("[ServerPatch] ExtractionMode: raid " .. tostring(raid.raidId) .. " fired a flare, Extraction on")
	Runtime.broadcastState()
end

local function watchBorder(raid, solo, player)
	if isOutOfTown(raid, player) then
		if not solo.wasInside then return end
		local now = Util.nowMs()
		if solo.outSinceMs == nil then
			solo.outSinceMs = now
			announce(player, "Leaving raid zone. Free roam in " .. LEAVE_SECONDS .. " seconds.", "warning")
		elseif now - solo.outSinceMs >= LEAVE_SECONDS * 1000 then
			turnOff(raid, solo, player)
		end
	else
		solo.wasInside, solo.outSinceMs = true, nil
	end
end

local function stepSolo(raid, online)
	if not fieldStates[raid.state] or not Config.isFreeRoam(raid) then
		raid.serverPatchSolo = nil
		return
	end
	local username, isGroup = soloMember(raid)
	local solo = raid.serverPatchSolo
	if username == nil then
		if isGroup and solo ~= nil then
			raid.serverPatchSolo = nil
			releaseReservations(raid)
			Runtime.broadcastState()
		end
		return
	end
	if solo == nil or solo.raidId ~= raid.raidId then
		solo = { raidId = raid.raidId }
		raid.serverPatchSolo = solo
	end
	if solo.username ~= username then
		solo.username = username
		Runtime.broadcastState()
	end
	holdReservations(raid)
	local player = online[username]
	if solo.off then
		if raid.state ~= Config.STATE_RAID then turnOn(raid, solo, player) end
	elseif raid.state == Config.STATE_RAID and player ~= nil and not player:isDead()
		and raid.participants[username] == true and Config.raidBounds(raid.selectedTownKey) ~= nil then
		watchBorder(raid, solo, player)
	else
		solo.outSinceMs = nil
	end
end

local function onlinePlayer(username)
	for _, player in ipairs(Util.players()) do
		if Util.username(player) == username then return player end
	end
end

-- Runs before the mod's horde logic. Returns true while Extraction is off.
local function soloSkipsThreats(data)
	local solo = soloState(data)
	if solo == nil or not solo.off then return false end
	if data.state == Config.STATE_RAID then return true end
	-- The flare must restart the horde timer before the mod reads it.
	turnOn(data, solo, onlinePlayer(solo.username))
	return false
end

local decorateSnapshot = ExtractionMode.PvPvERaids.decorateSnapshot
ExtractionMode.PvPvERaids.decorateSnapshot = function(snapshot, player)
	local result = decorateSnapshot(snapshot, player)
	local raid = Runtime.raidForPlayer(player)
	local solo = soloState(raid)
	-- The HUD hides its horde text for this value.
	if solo ~= nil and solo.username == Util.username(player) and isOff(raid) then result.lateRaidHordeEnabled = false end
	return result
end

-- A restart resets every reservation to a short one, and an empty server may not tick.
Events.OnInitGlobalModData.Add(function()
	for _, raid in pairs(Runtime.getRootStore().raids) do
		if soloState(raid) ~= nil then holdReservations(raid) end
	end
end)

----------------------------------------------------------------------------------------------------
-- Noise
-- Hordes and the helicopter draw zombies with a quiet noise on a random tile near the target.
-- The scatter shrinks over time, so zombies end up in the area and not on one tile.
----------------------------------------------------------------------------------------------------

local SCATTER_FAR, SCATTER_NEAR = 100, 20
-- Quieter than the quietest firearm, so a zombie following this noise leaves it for a gunshot.
local NOISE_REACH, NOISE_VOLUME = 100, 10
-- Zombies with poor hearing hear at 0.45 of the reach.
local WHISPER_REACH, WHISPER_VOLUME = 12, 5

local function isNoiseBeat()
	return math.floor(Util.timerNowMs() / 1000) % 5 == 0
end

-- A random tile around a point. closeness 0 scatters over SCATTER_FAR tiles, 1 over SCATTER_NEAR.
local function scatterTile(x, y, closeness)
	closeness = math.max(0, math.min(1, closeness))
	local scatter = SCATTER_FAR + (SCATTER_NEAR - SCATTER_FAR) * closeness
	local angle = ZombRand(36000) / 36000 * math.pi * 2
	-- Square root spreads the tiles evenly over the disc.
	local length = scatter * math.sqrt(ZombRand(10001) / 10000)
	return math.floor(x + math.cos(angle) * length), math.floor(y + math.sin(angle) * length)
end

----------------------------------------------------------------------------------------------------
-- Horde
-- The mod orders every horde zombie to walk to a raid member's exact position: once at spawn,
-- then again every 5 seconds. The patch drops those orders.
-- While a horde is active, a noise near a raid member draws the zombies to the area.
----------------------------------------------------------------------------------------------------

-- The mod keeps a horde active for this long after it spawns.
local HORDE_ACTIVE_HOURS = 1

ExtractionMode.HordePursuit.issue = function() end

local function hordeNoise(data)
	if data.hordeSpawned ~= true or not isNoiseBeat() then return end
	local targets = {}
	for _, player in ipairs(Util.players()) do
		if not player:isDead() and (data.participants or {})[Util.username(player)] == true then
			targets[#targets + 1] = player
		end
	end
	if #targets == 0 then return end
	local target = targets[ZombRand(#targets) + 1]
	local untilHour = tonumber(data.hordeActiveUntilHour)
	local closeness = untilHour and 1 - (untilHour - Util.worldHours()) / HORDE_ACTIVE_HOURS or 0
	local x, y = scatterTile(target:getX(), target:getY(), closeness)
	addSound(nil, x, y, math.floor(target:getZ()), NOISE_REACH, NOISE_VOLUME)
end

local processRaidThreats = Runtime.processRaidThreats
Runtime.processRaidThreats = function(data)
	if soloSkipsThreats(data) then return end
	processRaidThreats(data)
	hordeNoise(data)
end

----------------------------------------------------------------------------------------------------
-- Landing
-- The mod clears zombies around the drop point for 5 seconds and protects players for 5.5.
-- A slow client is still loading then. Clearing goes on until every player has moved.
-- Zombies cannot attack a player until that player leaves the cleared radius.
----------------------------------------------------------------------------------------------------

local LANDING_MS = 5 * 60 * 1000
local LANDING_FRESH_MS = 10000
local LANDING_GRANT_AFTER_MS = 7000
local LANDING_MOVED_TILES = 2
local LANDING_KEY = "ServerPatchLanding"

local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- The mod's client code applies these flags and syncs them to the other clients.
local function setZombiesIgnore(player, ignore)
	player:setZombiesDontAttack(ignore)
	Runtime.deliver(player, "BoardingProtection", {
		enabled = false,
		zombiesDontAttack = ignore,
		invincible = player:isInvincible() == true,
		invisible = player:isInvisible() == true,
		avoidDamage = player:avoidDamage() == true,
	})
end

-- Extends the mod's clearing while a player has not moved. Marks players who are safe on this tick in safeNow.
local function stepLanding(raid, online, safeNow)
	local landing = raid.serverPatchLanding
	local now = Util.nowMs()
	if landing == nil then
		if raid.state ~= Config.STATE_RAID or raid.insertionCleanupUntilMs == nil then return end
		if raid.serverPatchLanded == raid.raidId then return end
		-- The mod also clears around a player it puts back after a reconnect. Only a raid that just started is a landing.
		if math.abs(Util.timerNowMs() - (tonumber(raid.raidStartMs) or 0)) > LANDING_FRESH_MS then return end
		landing = { raidId = raid.raidId, startMs = now, players = {} }
		raid.serverPatchLanding, raid.serverPatchLanded = landing, raid.raidId
		for username, present in pairs(raid.participants or {}) do
			local point = present == true and online[username] and Compatibility.playerPosition(online[username])
			if point then landing.players[username] = { x = point.x, y = point.y } end
		end
	end
	if landing.raidId ~= raid.raidId or not fieldStates[raid.state] or now - landing.startMs > LANDING_MS then
		raid.serverPatchLanding = nil
		return
	end
	local radius = math.max(10, tonumber(Config.value("InsertionClearRadius")) or 35)
	local waiting, safe = false, false
	for username, record in pairs(landing.players) do
		local player = online[username]
		local point = player and not player:isDead() and raid.participants[username] == true
			and Compatibility.playerPosition(player)
		if not point then
			record.left = true
		else
			if not record.moved then
				if distance(point, record) > LANDING_MOVED_TILES then record.moved = true else waiting = true end
			end
			if not record.left and distance(point, raid.raidSpawn or record) > radius then record.left = true end
			if not record.left then
				safe = true
				-- The mod's own protection ends first. It leaves the player invincible until then.
				if now - landing.startMs > LANDING_GRANT_AFTER_MS and not player:isInvincible() then
					safeNow[username] = true
				end
			end
		end
	end
	if not waiting and not safe then
		raid.serverPatchLanding = nil
	elseif waiting then
		raid.insertionCleanupUntilMs = Util.timerNowMs() + 3000
	end
end

-- The flag is kept in the player's mod data, so a player who logs out with it loses it on return.
local function applyLandingSafety(online, safeNow)
	for username, player in pairs(online) do
		local data = player:getModData()
		local saved = data[LANDING_KEY]
		if safeNow[username] then
			if saved == nil then
				data[LANDING_KEY] = { was = player:isZombiesDontAttack() == true, sentMs = Util.nowMs() }
				setZombiesIgnore(player, true)
			elseif Util.nowMs() - (tonumber(saved.sentMs) or 0) > 10000 then
				saved.sentMs = Util.nowMs()
				setZombiesIgnore(player, true)
			end
		elseif saved ~= nil and not player:isInvincible() then
			-- Invincible: the mod is protecting the player and would restore the flag it captured.
			data[LANDING_KEY] = nil
			setZombiesIgnore(player, saved.was == true)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Helicopter noise
-- The mod plays a 500-tile noise on the extraction tile every 5 seconds, which outbids every other
-- noise and piles all zombies onto one tile.
-- Approach: the noise scatters around the extraction point, closer as the helicopter gets closer.
-- Arrived: a whisper on the rope tile.
----------------------------------------------------------------------------------------------------

local tickPvPHelicopterNoise = Threats.tickPvPHelicopterNoise
Threats.tickPvPHelicopterNoise = function(data)
	if Hideouts.isShared() or data.campaignHandoff then return tickPvPHelicopterNoise(data) end
	if data.extractionHelicopterStarted ~= true and data.state ~= Config.STATE_BOARDING then return end
	if not isNoiseBeat() then return end
	local site = data.extractionRope
	if not site then
		for _, candidate in ipairs(data.extractionSites or {}) do
			if candidate.id == data.activeExtraction then site = candidate break end
		end
	end
	if not site then return end
	local z = math.floor(site.z or 0)
	if data.state == Config.STATE_BOARDING then
		addSound(nil, math.floor(site.x), math.floor(site.y), z, WHISPER_REACH, WHISPER_VOLUME)
		return
	end
	local remainingMs = (tonumber(data.extractionEndMs) or 0) - Util.timerNowMs()
	local x, y = scatterTile(site.x, site.y, 1 - remainingMs / (Config.HELICOPTER_ACTIVE_APPROACH_SECONDS * 1000))
	addSound(nil, x, y, z, NOISE_REACH, NOISE_VOLUME)
end

----------------------------------------------------------------------------------------------------
-- Tick
----------------------------------------------------------------------------------------------------

-- Every tick: a new reservation must be held before an empty server pauses.
Events.OnTick.Add(function()
	local online, safeNow = {}, {}
	for _, player in ipairs(Util.players()) do online[Util.username(player)] = player end
	for _, raid in pairs(Runtime.getRootStore().raids) do
		stepSolo(raid, online)
		stepLanding(raid, online, safeNow)
	end
	applyLandingSafety(online, safeNow)
end)
print("[ServerPatch] ExtractionMode: settings, solo Free Roam, landing, horde noise, helicopter noise")
