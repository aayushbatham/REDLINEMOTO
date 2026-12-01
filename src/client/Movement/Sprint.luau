--!strict
-- Walking and sprinting on foot: hold Shift to sprint. Also reports how hard you are running and how out
-- of breath you are, which the camera turns into head motion.

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)
local Config = require(ReplicatedStorage.Shared.Config.MovementConfig)
local Lens = require(script.Parent.Parent.Camera.Lens)

local Sprint = {}

local player = Players.LocalPlayer
local amount, exertion = 0, 0

-- 0 walking or standing .. 1 flat-out sprint
function Sprint.amount(): number
	return amount
end

-- 0 rested .. 1 breathing hard
function Sprint.exertion(): number
	return exertion
end

local function held(): boolean
	if GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
		return false
	end
	for _, key in Keybinds.sprint do
		if UserInputService:IsKeyDown(key)
			or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, key) then
			return true
		end
	end
	return false
end

-- riding: whether you are on a bike
function Sprint.start(riding: () -> boolean)
	-- Shift sprints: swallow it above Roblox's shift-lock (below the riding controls, which use it to duck)
	ContextActionService:BindActionAtPriority("RedlineSprintKey", function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value - 1, table.unpack(Keybinds.sprint))

	RunService:BindToRenderStep("RedlineSprint", Enum.RenderPriority.Input.Value + 1, function(dt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local running = 0
		if humanoid and root and root:IsA("BasePart") and not riding() then
			local wants = held() and humanoid.MoveDirection.Magnitude > 0.1
			local target = if wants then Config.sprintSpeed else Config.walkSpeed
			local step = Config.acceleration * dt
			humanoid.WalkSpeed += math.clamp(target - humanoid.WalkSpeed, -step, step)
			local speed = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
			running = math.clamp((speed - Config.walkSpeed) / (Config.sprintSpeed - Config.walkSpeed), 0, 1)
		end
		amount += (running - amount) * (1 - math.exp(-7 * dt))
		exertion = math.clamp(exertion
			+ (if amount > 0.5 then dt / Config.tireTime else -dt / Config.recoverTime), 0, 1)
		Lens.setWiden("sprint", Config.sprintFov * amount)
	end)
end

return Sprint
