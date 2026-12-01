--!strict
-- Client entry point. Controllers (camera, input, HUD) are required from here as they are built.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Version = require(ReplicatedStorage.Shared.Version)
local CameraController = require(script.Camera.CameraController)
local HelmetView = require(script.Camera.HelmetView)
local Focus = require(script.Camera.Focus)
local Cursor = require(script.Camera.Cursor)
local Scenery = require(script.Graphics.Scenery)
local Grain = require(script.Graphics.Grain)
local MotionBlur = require(script.Graphics.MotionBlur)
local SpeedFeel = require(script.Camera.SpeedFeel)
local Roadside = require(script.World.Roadside)
local Tunnel = require(script.World.Tunnel)
local Sprint = require(script.Movement.Sprint)
local Weather = require(script.Weather.Weather)
local Sky = require(script.Weather.Sky)
local Rain = require(script.Weather.Rain)
local VisorDrops = require(script.Weather.VisorDrops)
local Storm = require(script.Weather.Storm)
local BikeLights = require(script.Bike.BikeLights)
local DevMenu = require(script.UI.DevMenu)
local HelmetAnimator = require(script.Helmet.HelmetAnimator)
local HelmetController = require(script.Helmet.HelmetController)
local BikeController = require(script.Bike.BikeController)
local BikePresentation = require(script.Bike.BikePresentation)
local BikeCamera = require(script.Bike.BikeCamera)
local BikeHud = require(script.Bike.BikeHud)
local BikeDisplay = require(script.Bike.BikeDisplay)
local EngineAudio = require(script.Audio.EngineAudio)

print(`[{Version.name}] client {Version.version} started`)

Weather.start()
Tunnel.start()
Scenery.start()
task.spawn(Sky.start)
Grain.start()
CameraController.start()
Cursor.start()
HelmetAnimator.start(CameraController.isFirstPerson)
HelmetController.start()
task.spawn(HelmetView.start, CameraController.isFirstPerson, HelmetAnimator)
BikeCamera.start(CameraController.isFirstPerson, CameraController.setRiding)
BikeHud.start()
BikeDisplay.start()
BikePresentation.start()
BikeController.start()
EngineAudio.start(CameraController.isFirstPerson)
Focus.start(CameraController.isFirstPerson, function()
	local session = BikeController.session()
	return if session then session.model else nil
end)
local function riding()
	local session = BikeController.session()
	return if session then session.state else nil
end
SpeedFeel.start(CameraController.isFirstPerson, riding)
MotionBlur.start(riding)
Roadside.start()
Sprint.start(function()
	return BikeController.session() ~= nil
end)

-- air moving past you, m/s: wind minus your own velocity
local function airflow(): Vector3
	local character = game:GetService("Players").LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local own = if root and root:IsA("BasePart") then root.AssemblyLinearVelocity else Vector3.zero
	local session = BikeController.session()
	if session then
		own = session.chassis.AssemblyLinearVelocity
	end
	return (Weather.wind() - own) * 0.28
end
Rain.start()
VisorDrops.start(HelmetView.visible, airflow)
Storm.start(HelmetView.visible, airflow)
BikeLights.start()
DevMenu.start()
