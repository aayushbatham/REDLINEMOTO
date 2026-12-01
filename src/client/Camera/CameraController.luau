--!strict
-- Owns the rider camera mode (first / third person), the toggle key, and first-person head motion.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.FirstPersonConfig)
local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)
local Movement = require(ReplicatedStorage.Shared.Config.MovementConfig)
local FirstPersonBody = require(script.Parent.FirstPersonBody)
local HeadMotion = require(script.Parent.HeadMotion)
local Lens = require(script.Parent.Lens)
local Sprint = require(script.Parent.Parent.Movement.Sprint)

local CameraController = {}

local player = Players.LocalPlayer
local firstPerson = false
local riding = false -- while true another camera (the bike's) owns the view; V still switches 1st/3rd
local appliedOffset = CFrame.identity
local changed = Instance.new("BindableEvent")
CameraController.Changed = changed.Event

local side = 1 -- third person: +1 camera over the right shoulder (character left of centre), -1 left
local sideBlend = 1

function CameraController.shoulder(): number
	return side
end

function CameraController.isFirstPerson(): boolean
	return firstPerson
end

local function currentHumanoid(): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return humanoid, (root and root:IsA("BasePart")) and root or nil
end

function CameraController.setFirstPerson(on: boolean)
	firstPerson = on
	if riding then
		FirstPersonBody.setMode(if on then "ride" else "all")
		changed:Fire(on)
		return
	end
	local humanoid = currentHumanoid()
	local tp = Config.thirdPerson
	if on then
		player.CameraMode = Enum.CameraMode.LockFirstPerson
		if humanoid then
			humanoid.CameraOffset = Config.eyeOffset
		end
		HeadMotion.reset()
	else
		player.CameraMode = Enum.CameraMode.Classic
		if humanoid then
			humanoid.CameraOffset = Vector3.zero
		end
		-- pull the camera out to the default distance, then give the zoom range back to the player
		player.CameraMinZoomDistance = tp.defaultZoom
		player.CameraMaxZoomDistance = tp.defaultZoom
		task.defer(function()
			player.CameraMinZoomDistance = tp.minZoom
			player.CameraMaxZoomDistance = tp.maxZoom
		end)
	end
	FirstPersonBody.setMode(if on then "first" else "off")
	changed:Fire(on)
end

function CameraController.setRiding(on: boolean)
	riding = on
	if on then
		appliedOffset = CFrame.identity
		player.CameraMode = Enum.CameraMode.Classic
		FirstPersonBody.setMode(if firstPerson then "ride" else "all")
	else
		local humanoid = currentHumanoid()
		local camera = workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		if humanoid then
			camera.CameraSubject = humanoid
		end
		FirstPersonBody.setMode("off")
		CameraController.setFirstPerson(firstPerson)
	end
end

local function onCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.CameraOffset = if firstPerson then Config.eyeOffset else Vector3.zero
	humanoid.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Landed then
			HeadMotion.onLanded()
		end
	end)
	HeadMotion.reset()
end

function CameraController.start()
	local camera = workspace.CurrentCamera
	Lens.setBase(Config.fieldOfView)
	Lens.start()
	FirstPersonBody.start()

	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player.CharacterAdded:Connect(onCharacter)

	-- Remove last frame's head-motion offset before the default camera reads camera.CFrame,
	-- so the offset never accumulates.
	RunService:BindToRenderStep("RedlineHeadMotionUndo", Enum.RenderPriority.First.Value, function()
		if appliedOffset ~= CFrame.identity then
			camera.CFrame = camera.CFrame * appliedOffset:Inverse()
			appliedOffset = CFrame.identity
		end
	end)
	RunService:BindToRenderStep("RedlineHeadMotion", Enum.RenderPriority.Camera.Value + 1, function(dt)
		sideBlend += (side - sideBlend) * (1 - math.exp(-9 * dt))
		if riding then
			return
		end
		local humanoid, root = currentHumanoid()
		local offset = HeadMotion.compute(dt, camera, root, humanoid, Sprint.amount(), Sprint.exertion())
		if not firstPerson then
			-- a calmer version of the head motion, from over one shoulder
			offset = CFrame.identity:Lerp(offset, Movement.thirdPersonShake)
			local tp = Config.thirdPerson
			local aside = Vector3.new(tp.shoulderOffset * sideBlend, tp.shoulderHeight, 0)
			local world = camera.CFrame:VectorToWorldSpace(aside)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { camera, player.Character :: Instance }
			params.RespectCanCollide = true
			local hit = workspace:Raycast(camera.CFrame.Position, world * 1.2, params)
			if hit then
				aside *= math.max(0, hit.Distance / (world.Magnitude * 1.2) - 0.1) -- don't push into walls
			end
			offset = CFrame.new(aside) * offset
		end
		camera.CFrame = camera.CFrame * offset
		appliedOffset = offset
	end)

	ContextActionService:BindAction("RedlineSwapShoulder", function(_, state)
		if state == Enum.UserInputState.Begin then
			side = -side
		end
		return Enum.ContextActionResult.Sink
	end, false, table.unpack(Keybinds.swapShoulder))

	ContextActionService:BindAction("RedlineToggleCamera", function(_, state)
		if state == Enum.UserInputState.Begin then
			CameraController.setFirstPerson(not firstPerson)
		end
		return Enum.ContextActionResult.Sink
	end, true, table.unpack(Keybinds.toggleCamera))
	ContextActionService:SetTitle("RedlineToggleCamera", "View")

	CameraController.setFirstPerson(Config.startInFirstPerson)
end

return CameraController
