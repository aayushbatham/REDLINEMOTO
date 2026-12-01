--!strict
-- The mouse is locked to the middle and hidden, in first and third person, so moving it looks around.
-- Left Alt (or M) frees it and locks it again; the Roblox menu and typing free it too.

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)

local Cursor = {}

local free = false
local holds: { [string]: boolean } = {}

-- keep the mouse free while something (a menu) needs it
function Cursor.hold(reason: string, held: boolean)
	holds[reason] = if held then true else nil
end

function Cursor.start()
	ContextActionService:BindActionAtPriority("RedlineFreeCursor", function(_, state)
		if state == Enum.UserInputState.Begin then
			free = not free
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 1, table.unpack(Keybinds.freeCursor))

	-- last in the frame: the cameras set the mouse behaviour themselves, this has the final word
	RunService:BindToRenderStep("RedlineCursor", Enum.RenderPriority.Last.Value, function()
		local open = free or next(holds) ~= nil or GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() ~= nil
		UserInputService.MouseBehavior = if open then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = open
	end)
end

return Cursor
