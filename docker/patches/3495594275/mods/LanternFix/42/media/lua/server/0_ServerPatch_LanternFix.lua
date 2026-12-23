-- The "0_" prefix loads this before LanternFix_ClientCommands.lua, so this handler runs first.
Events.OnClientCommand.Add(function(module, command, character, args)
	if module ~= "LanternFix" or command ~= "SwapCandle" then return end

	local inv = character:getInventory()
	local item = args.id and inv:getItemWithID(args.id)
	-- The mod's own handler finds no item for -1 and stops.
	args.id = -1
	if not item then return end

	local lit = item:getType():match("Lit")
	local candle = instanceItem("Base.Candle" .. (lit and "Lit" or ""))
	candle:setUsedDelta(item:getCurrentUsesFloat())
	candle:setCondition(item:getCondition())
	-- The mod files the upright and lit flags under the item ID.
	candle:setID(item:getID())

	inv:Remove(item)
	inv:AddItem(candle)
	sendReplaceItemInContainer(inv, item, candle)
end)
print("[ServerPatch] LanternFix: candle swap keeps the item ID")
