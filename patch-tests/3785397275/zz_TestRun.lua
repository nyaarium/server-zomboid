-- Test file. Loads after the patch: drives it with made-up raids and a stand-in player.
-- Prints [SoloTest] lines. run.sh compares them with expected.txt.
Events.OnTick.Add = TestTickAdd
local Config, Util, Runtime = ExtractionMode.Config, ExtractionMode.Util, ExtractionMode.RaidRuntime
local Hideouts, Threats = ExtractionMode.Hideouts, ExtractionMode.RaidThreatAuthority
local MARKER = "solotest_phase2.txt"
local IN_TOWN_X, OUT_OF_TOWN_X, TOWN_Y = 10700, 11500, 9900

local reader = getFileReader(MARKER, false)
local secondBoot = reader ~= nil
if reader then reader:close() end

local position = { x = IN_TOWN_X, y = TOWN_Y, z = 0 }
local walkerName, walking = nil, false
local walkerModData, zombiesIgnore = {}, false
local walker = {
	getUsername = function() return walkerName end,
	isDead = function() return false end,
	getX = function() return position.x end,
	getY = function() return position.y end,
	getZ = function() return position.z end,
	getVehicle = function() return nil end,
	getModData = function() return walkerModData end,
	getPlayerNum = function() return 0 end,
	setZombiesDontAttack = function(_, value) zombiesIgnore = value == true end,
	isZombiesDontAttack = function() return zombiesIgnore end,
	isInvincible = function() return false end,
	isInvisible = function() return false end,
	avoidDamage = function() return false end,
}
local keyW, keyS

-- The last held-back handler is the patch's. It runs with the stand-in as the only online player.
local patchTick = TestTicks[#TestTicks]
for index = 1, #TestTicks - 1 do TestTickAdd(TestTicks[index]) end
TestTickAdd(function()
	if not walking then return patchTick() end
	local raid = Runtime.getRootStore().raids[keyW]
	-- The mod sees no such player online and keeps removing them.
	if raid then raid.participants[walkerName] = true end
	local players, deliver, broadcast = Util.players, Runtime.deliver, Runtime.broadcastState
	Util.players = function() return { walker } end
	Runtime.deliver = function(_, command, args)
		if command == "Announcement" then
			print("[SoloTest] message: " .. tostring(args.message))
		elseif command == "BoardingProtection" then
			print("[SoloTest] player's game told: zombies cannot attack = " .. tostring(args.zombiesDontAttack)
				.. ", invincible = " .. tostring(args.invincible))
		end
	end
	Runtime.broadcastState = function() end
	local ok, err = pcall(patchTick)
	Util.players, Runtime.deliver, Runtime.broadcastState = players, deliver, broadcast
	if not ok then print("[SoloTest] PATCH ERROR " .. tostring(err)) end
end)

local function soloHideoutOwners()
	local owners = {}
	for _, record in pairs(Runtime.getRootStore().hideouts or {}) do
		local alone = record.owner ~= nil
		for account, resident in pairs(record.members or {}) do
			if resident == true and account ~= record.owner then alone = false end
		end
		if alone and Hideouts.homeForAccount(record.owner) == record then owners[#owners + 1] = record.owner end
	end
	table.sort(owners)
	return owners
end

local function makeRaid(key, id)
	local raid = Runtime.raidForKey(key)
	raid.state, raid.raidId, raid.raidMode, raid.selectedTownKey = Config.STATE_RAID, id, 2, "muldraugh"
	raid.raidStartMs, raid.raidStartHour = Util.timerNowMs(), Util.worldHours()
	raid.raidSpawn = { x = IN_TOWN_X, y = TOWN_Y, z = 0 }
	raid.hordeAtHour, raid.freeRoamHordeIntervalHours, raid.hordeEventType = Util.worldHours() + 24, 24, "ZOMBIES"
	raid.hordeWindowStartHour, raid.hordeWindowEndHour = raid.hordeAtHour, raid.hordeAtHour
	raid.hordeSpawned = false
	raid.participants, raid.disconnectedRaidPlayers = {}, {}
	raid.serverPatchSolo, raid.serverPatchLanding, raid.serverPatchLanded = nil, nil, nil
	return raid
end

local function logOut(raid, name, agoMs)
	raid.disconnectedRaidPlayers[name] = {
		raidId = raid.raidId, disconnectedAtMs = Util.nowMs() - agoMs, x = IN_TOWN_X, y = TOWN_Y, z = 0,
	}
end

local function show(label, key, name)
	local raid = Runtime.getRootStore().raids[key]
	if not raid then print("[SoloTest] " .. label .. ": raid missing") return end
	local solo = raid.serverPatchSolo
	local record = raid.disconnectedRaidPlayers and raid.disconnectedRaidPlayers[name]
	local held = "-"
	if record then held = record.disconnectedAtMs - Util.nowMs() > 24 * 60 * 60 * 1000 and "yes" or "no" end
	local horde = "none"
	if raid.hordeAtHour then horde = raid.hordeAtHour <= Util.worldHours() and "due" or "later" end
	print("[SoloTest] " .. label .. ": state=" .. tostring(raid.state)
		.. " solo=" .. tostring(solo ~= nil and solo.username ~= nil)
		.. " off=" .. tostring(solo ~= nil and solo.off == true)
		.. " leaving=" .. tostring(solo ~= nil and solo.outSinceMs ~= nil)
		.. " held=" .. held .. " horde=" .. horde)
end

local function showStatus(label)
	-- The mod's own lookup can match a real account to an older raid in the save.
	local raidForPlayer = Runtime.raidForPlayer
	Runtime.raidForPlayer = function() return Runtime.getRootStore().raids[keyW], keyW end
	local ok, snapshot = pcall(ExtractionMode.PvPvERaids.decorateSnapshot,
		{ raidMode = 2, lateRaidHordeEnabled = true, vehiclesBlocked = true }, walker)
	Runtime.raidForPlayer = raidForPlayer
	if not ok then print("[SoloTest] " .. label .. ": STATUS ERROR " .. tostring(snapshot)) return end
	print("[SoloTest] " .. label .. ": raidMode=" .. tostring(snapshot.raidMode)
		.. " border=" .. tostring(snapshot.raidBounds ~= nil)
		.. " hordeText=" .. tostring(snapshot.lateRaidHordeEnabled)
		.. " roadsBlocked=" .. tostring(snapshot.vehiclesBlocked))
end

local function showLanding(label, raid)
	local clearing = raid.insertionCleanupUntilMs ~= nil and raid.insertionCleanupUntilMs >= Util.timerNowMs()
	print("[SoloTest] " .. label .. ": clearing=" .. tostring(clearing)
		.. " zombiesCannotAttack=" .. tostring(zombiesIgnore))
end

-- Runs a noise maker with a fixed clock and the stand-in online. Reports where the noises went.
local function showNoise(label, center, clock, count, makeNoise)
	local samples = {}
	local realAddSound, realTimer, realPlayers = addSound, Util.timerNowMs, Util.players
	addSound = function(_, x, y, _, reach, volume) samples[#samples + 1] = { x = x, y = y, reach = reach, volume = volume } end
	Util.timerNowMs = function() return clock end
	Util.players = function() return { walker } end
	local ok, err = pcall(function()
		for _ = 1, count do makeNoise() end
	end)
	addSound, Util.timerNowMs, Util.players = realAddSound, realTimer, realPlayers
	if not ok then print("[SoloTest] " .. label .. ": NOISE ERROR " .. tostring(err)) return end
	local farthest, reach, volume, same = 0, nil, nil, true
	for _, sample in ipairs(samples) do
		farthest = math.max(farthest, math.sqrt((sample.x - center.x) ^ 2 + (sample.y - center.y) ^ 2))
		if reach ~= nil and (reach ~= sample.reach or volume ~= sample.volume) then same = false end
		reach, volume = sample.reach, sample.volume
	end
	local spread = "on the tile"
	if farthest > 22.5 then spread = farthest <= 101.5 and "up to 100 tiles" or "BEYOND 100 TILES"
	elseif farthest > 0 then spread = "up to 20 tiles" end
	print("[SoloTest] " .. label .. ": noises=" .. #samples .. " spread=" .. spread
		.. " reach=" .. tostring(reach) .. " volume=" .. tostring(volume) .. " allSame=" .. tostring(same))
end

local function showAfterRestart(label)
	local owners = soloHideoutOwners()
	if #owners < 2 then return end
	show(label .. ", solo player who turned Extraction off", "pvpve:lobby:" .. owners[1], owners[1])
	show(label .. ", solo player logged out", "pvpve:lobby:" .. owners[2], owners[2])
	show(label .. ", group logged out", "test:group2", "TestX")
end

if secondBoot then
	Events.OnInitGlobalModData.Add(function() showAfterRestart("restart, before the first tick") end)
end

Events.OnServerStarted.Add(function()
	local hordeSeen = {}
	local spawnHorde = Threats.spawnHorde
	Threats.spawnHorde = function(...)
		local id = tonumber(Runtime.context and Runtime.context.raidId) or 0
		if id >= 9100 and not hordeSeen[id] then
			hordeSeen[id] = true
			print("[SoloTest] horde spawner called for raid " .. id)
		end
		return spawnHorde(...)
	end
	local start, stage = Util.nowMs(), 0
	if secondBoot then
		TestTickAdd(function()
			if stage == 0 and Util.nowMs() - start > 4000 then
				stage = 1
				showAfterRestart("restart, 4s in")
				print("[SoloTest] phase 2 done")
			end
		end)
		return
	end

	local owners = soloHideoutOwners()
	if #owners < 2 then
		print("[SoloTest] ABORT: the save needs two players who each own a hideout alone, found " .. #owners)
		return
	end
	local A, B = owners[1], owners[2]
	keyW, keyS = "pvpve:lobby:" .. A, "pvpve:lobby:" .. B
	walkerName = A
	local W, S
	TestTickAdd(function()
		local seconds = (Util.nowMs() - start) / 1000
		if stage == 0 and seconds > 2 then
			stage = 1
			W = makeRaid(keyW, 9101); W.participants[A] = true; walking = true
			-- The mod's own clearing lasts 5 seconds from the landing.
			W.insertionCleanupUntilMs = Util.timerNowMs() + 5000
			S = makeRaid(keyS, 9102); logOut(S, B, 595000)
			local G = makeRaid("test:group", 9103); logOut(G, "TestX", 595000); logOut(G, "TestY", 595000)
		elseif stage == 1 and seconds > 12 then
			stage = 2
			showLanding("L1 landed 10s ago, never moved", W)
			position.x = IN_TOWN_X + 5
		elseif stage == 2 and seconds > 17 then
			stage = 3
			showLanding("L2 moved 5 tiles", W)
			show("1 solo in town", keyW, A); showStatus("1 status")
			position.x = OUT_OF_TOWN_X
		elseif stage == 3 and seconds > 20 then
			stage = 4
			showLanding("L3 left the cleared radius", W)
			show("2 out of town 3s", keyW, A)
		elseif stage == 4 and seconds > 25 then
			stage = 5
			show("3 out of town 8s", keyW, A); showStatus("3 status")
			show("3 solo logged out over 10 min", keyS, B)
			show("3 group logged out over 10 min", "test:group", "TestX")
			W.hordeAtHour, S.hordeAtHour = Util.worldHours() - 1, Util.worldHours() - 1
			print("[SoloTest] hordes made due for raids 9101 and 9102")
		elseif stage == 5 and seconds > 28 then
			stage = 6
			show("4 off with a horde due", keyW, A)
			position.x = IN_TOWN_X
		elseif stage == 6 and seconds > 31 then
			stage = 7
			show("5 back in town", keyW, A); showStatus("5 status")
			W.state, W.activeExtraction = Config.STATE_EXTRACTING, 1
			W.extractionSites = { { id = 1, x = IN_TOWN_X, y = TOWN_Y, z = 0, radius = 40 } }
			print("[SoloTest] flare fired for raid 9101")
			-- Either tick can see the flare first. The mod's tick first is the case that could spawn the due horde.
			W.extractionHelicopterStarted, W.extractionEndMs = false, Util.timerNowMs() + 600000
			Runtime.processRaidThreats(Runtime.raidView(W))

			local site = W.extractionSites[1]
			local function helicopter() Threats.tickPvPHelicopterNoise(Runtime.raidView(W)) end
			W.extractionHelicopterStarted, W.extractionEndMs = true, 1030000
			showNoise("H1 helicopter 30s out", site, 1000000, 40, helicopter)
			W.extractionEndMs = 1000000
			showNoise("H2 helicopter arriving", site, 1000000, 40, helicopter)
			showNoise("H3 between the 5s beats", site, 1001000, 40, helicopter)
			W.state, W.extractionRope = Config.STATE_BOARDING, { x = IN_TOWN_X, y = TOWN_Y, z = 0 }
			showNoise("H4 helicopter arrived", site, 1000000, 5, helicopter)
			W.state, W.extractionRope = Config.STATE_EXTRACTING, nil
			W.extractionHelicopterStarted, W.extractionEndMs = false, Util.timerNowMs() + 600000

			for _ = 1, 3 do ExtractionMode.HordePursuit.issue({}, walker) end
			print("[SoloTest] O1 walk-to-player orders that reached the mod: " .. TestOrders .. " of 3")
			local function horde() Runtime.processRaidThreats(Runtime.raidView(W)) end
			W.hordeSpawned, W.hordeActiveUntilHour = true, Util.worldHours() + 1
			showNoise("N1 horde just arrived", position, 1000000, 40, horde)
			W.hordeActiveUntilHour = Util.worldHours() + 0.0005
			showNoise("N2 horde about to end", position, 1000000, 40, horde)
			W.hordeSpawned, W.hordeActiveUntilHour = false, nil
			showNoise("N3 no horde", position, 1000000, 40, horde)
		elseif stage == 7 and seconds > 34 then
			stage = 8
			show("6 after the flare", keyW, A)
			W.state, W.activeExtraction, W.extractionEndMs = Config.STATE_RAID, nil, nil
		elseif stage == 8 and seconds > 37 then
			stage = 9
			show("7 helicopter missed, in town", keyW, A); showStatus("7 status")
			position.x = OUT_OF_TOWN_X
			Hideouts.homeForAccount(B).members.TestGhost = true
		elseif stage == 9 and seconds > 40 then
			stage = 10
			show("8 second resident moved in", keyS, B)
			Hideouts.homeForAccount(B).members.TestGhost = nil
		elseif stage == 10 and seconds > 45 then
			stage = 11
			show("9 second resident moved out", keyS, B)
			show("9 out of town again 8s", keyW, A)
			showLanding("L4 long after the landing", W)
			local G2 = makeRaid("test:group2", 9104); logOut(G2, "TestX", 60000); logOut(G2, "TestY", 60000)
			walking = false
			local writer = getFileWriter(MARKER, true, false); writer:write("1"); writer:close()
			print("[SoloTest] phase 1 done")
		end
	end)
end)
