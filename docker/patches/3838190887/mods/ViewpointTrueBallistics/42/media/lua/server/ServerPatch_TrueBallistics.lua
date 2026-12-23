Events.OnInitGlobalModData.Add(function()
	SandboxVars.VTB.ServerValidation = false
	getSandboxOptions():set("VTB.ServerValidation", false)
	-- A dedicated server never reads the mod's sandbox options without this call.
	VTB_onGameStart()
	print("[ServerPatch] TrueBallistics: server hit validation off")
end)
