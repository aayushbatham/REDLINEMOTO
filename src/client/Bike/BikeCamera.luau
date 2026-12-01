--!strict
-- Camera while riding. First person: at the rider's eyes, following part of the lean (riders keep their
-- head more level than the bike) with mouse / right-stick look that recentres. Third person: a chase
-- camera that swings round with the bike; drag with the right mouse button to look around.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)
local BikeController = require(script.Parent.BikeController)
local CameraController = require(script.Parent.Parent.Camera.CameraController)
local Lens = require(script.Parent.Parent.Camera.Lens)

local BikeCamera = {}

local STEP = "RedlineBikeCamera"
local cam = Config.camera
local player = Players.LocalPlayer

local lookYaw, lookPitch = 0, 0
local idle = 0
local chaseYaw: number? = nil
local distance = cam.chaseDistance
local connections: { RBXScriptConnection } = {}
local previousFov = 70

local function angleDelta(a: number, b: number): number
	return (b - a + math.pi) % (2 * math.pi) - math.pi
end

local function gamepadLook(): Vector2
	if UserInputService.GamepadEnabled then
		for _, object in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
			if object.KeyCode == Enum.KeyCode.Thumbstick2 and object.Position.Magnitude > 0.15 then
				return Vector2.new(object.Position.X, -object.Position.Y)
			end
		end
	end
	return Vector2.zero
end

local function update(isFirstPerson: () -> boolean, dt: number)
	local session = BikeController.session()
	if not session then
		return
	end
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local state = session.state
	local first = isFirstPerson()
	-- Camera/Cursor locks or frees the mouse; a free mouse reports no movement
	local mouse = UserInputService:GetMouseDelta()
	local delta = mouse * cam.mouseSensitivity + gamepadLook() * dt * 2.4 * Lens.lookScale()
	if delta.Magnitude > 1e-4 then
		idle = 0
		lookYaw = math.clamp(lookYaw - delta.X, -math.rad(110), math.rad(110))
		lookPitch = math.clamp(lookPitch - delta.Y, -math.rad(40), math.rad(35))
	else
		idle += dt
		if idle > cam.recenterDelay and math.abs(state.speed) > 2 then
			local k = math.exp(-3 * dt)
			lookYaw *= k
			lookPitch *= k
		end
	end

	if first then
		-- fixed to the bike (so it leans and dives with it), taken from the rendered physics body
		local eye = cam.eyePosition:Lerp(cam.tuckEyePosition, state.tuck)
		local position = BikeFrame.frameFromRoot(session.chassis):PointToWorldSpace(eye)
		camera.CFrame = CFrame.new(position)
			* CFrame.Angles(0, state.yaw, 0)
			* CFrame.Angles(state.pitch * 0.6 + state.wheelie * 0.8, 0, 0)
			* CFrame.Angles(0, 0, -state.lean * cam.rollFraction)
			* CFrame.Angles(0, lookYaw, 0)
			* CFrame.Angles(math.rad(cam.basePitchDeg + cam.tuckPitchDeg * state.tuck) + lookPitch, 0, 0)
		chaseYaw = nil
	else
		local yaw = chaseYaw or state.yaw
		yaw += angleDelta(yaw, state.yaw) * math.min(1, dt * 4)
		chaseYaw = yaw
		local focus = session.chassis.Position + Vector3.new(0, 1.2, 0)
		local rotation = CFrame.Angles(0, yaw + lookYaw, 0) * CFrame.Angles(lookPitch, 0, 0)
		-- over one shoulder: the bike sits to the side of the picture
		local aside = rotation.RightVector * cam.chaseShoulder * CameraController.shoulder()
		local offset = rotation:VectorToWorldSpace(Vector3.new(0, cam.chaseHeight * distance / 20, distance)) + aside
		local params = session.params
		local hit = workspace:Raycast(focus, offset, params)
		local position = if hit then focus + offset.Unit * math.max(hit.Distance - 0.5, 2) else focus + offset
		camera.CFrame = CFrame.lookAt(position, focus + aside + Vector3.new(0, 0.8, 0))
	end
	camera.Focus = CFrame.new(session.chassis.Position)
end

function BikeCamera.start(isFirstPerson: () -> boolean, setRiding: (boolean) -> ())
	BikeController.Started:Connect(function()
		lookYaw, lookPitch, idle, chaseYaw = 0, 0, 0, nil
		previousFov = Lens.base()
		Lens.setBase(cam.fieldOfView)
		setRiding(true)
		table.insert(connections, UserInputService.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseWheel and not isFirstPerson() then
				distance = math.clamp(distance - input.Position.Z * 2, cam.chaseMinDistance, cam.chaseMaxDistance)
			end
		end))
		RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 1, function(dt)
			update(isFirstPerson, dt)
		end)
	end)
	BikeController.Stopped:Connect(function()
		RunService:UnbindFromRenderStep(STEP)
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
		Lens.setBase(previousFov)
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		setRiding(false)
	end)
end

return BikeCamera
