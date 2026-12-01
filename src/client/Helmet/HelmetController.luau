--!strict
-- Helmet input: asks the server to put the helmet on or take it off.

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)

local HelmetController = {}

function HelmetController.start()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("HelmetRequest") :: RemoteEvent
	ContextActionService:BindAction("RedlineToggleHelmet", function(_, state)
		if state == Enum.UserInputState.Begin then
			remote:FireServer("toggle")
		end
		return Enum.ContextActionResult.Sink
	end, true, table.unpack(Keybinds.toggleHelmet))
	ContextActionService:SetTitle("RedlineToggleHelmet", "Helmet")
end

return HelmetController
