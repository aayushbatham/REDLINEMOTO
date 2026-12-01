--!strict
-- Minimal riding readout: speed, gear, revs and assist state. The full dashboard (and the bike's own
-- TFT screen) belongs to the UI phase.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeController = require(script.Parent.BikeController)
local BikeInput = require(script.Parent.BikeInput)
local EngineAudio = require(script.Parent.Parent.Audio.EngineAudio)

local BikeHud = {}

local STEP = "RedlineBikeHud"

local function label(parent: Instance, name: string, position: UDim2, size: UDim2, textSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = position
	l.Size = size
	l.Font = Enum.Font.GothamBold
	l.TextSize = textSize
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.5
	l.TextXAlignment = Enum.TextXAlignment.Right
	l.Text = ""
	l.Parent = parent
	return l
end

function BikeHud.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "RedlineBikeHud"
	gui.ResetOnSpawn = false
	gui.Enabled = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(1, 1)
	panel.Position = UDim2.new(1, -24, 1, -24)
	panel.Size = UDim2.fromOffset(250, 128)
	panel.BackgroundColor3 = Color3.fromRGB(10, 10, 12)
	panel.BackgroundTransparency = 0.35
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = panel

	local speed = label(panel, "Speed", UDim2.fromOffset(10, 6), UDim2.fromOffset(150, 56), 52)
	local unit = label(panel, "Unit", UDim2.fromOffset(164, 34), UDim2.fromOffset(46, 22), 14)
	unit.Text = "km/h"
	local gear = label(panel, "Gear", UDim2.fromOffset(196, 6), UDim2.fromOffset(42, 50), 40)
	local revs = label(panel, "Rpm", UDim2.fromOffset(10, 66), UDim2.fromOffset(228, 16), 14)
	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(12, 86)
	back.Size = UDim2.fromOffset(226, 8)
	back.BackgroundColor3 = Color3.fromRGB(60, 60, 66)
	back.BorderSizePixel = 0
	back.Parent = panel
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromScale(0, 1)
	bar.BorderSizePixel = 0
	bar.Parent = back
	local mode = label(panel, "Mode", UDim2.fromOffset(10, 102), UDim2.fromOffset(228, 18), 13)

	local help = label(gui, "Help", UDim2.new(0, 16, 1, -30), UDim2.new(1, -300, 0, 18), 13)
	help.TextXAlignment = Enum.TextXAlignment.Left
	help.Text = "Shift+I engine   W throttle   S brake   Space rear   A/D lean   E/Q gears   Shift duck   T auto   G assists   R recover   B exhaust   V view   C side   Alt cursor   P weather   F get off"
	local notice = label(gui, "Notice", UDim2.new(0.5, -250, 0.3, 0), UDim2.fromOffset(500, 40), 28)
	notice.TextXAlignment = Enum.TextXAlignment.Center

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local function update()
		local session = BikeController.session()
		if not session then
			return
		end
		local state = session.state
		local limiter = Config.spec.engine.limiterRpm
		speed.Text = tostring(math.floor(math.abs(state.speed) * 3.6 + 0.5))
		gear.Text = if state.gear == 0 then "N" else tostring(state.gear)
		revs.Text = string.format("%d rpm", math.floor(state.rpm / 100 + 0.5) * 100)
		bar.Size = UDim2.fromScale(math.clamp(state.rpm / limiter, 0, 1), 1)
		bar.BackgroundColor3 = if state.rpm > Config.spec.engine.redlineRpm - 800
			then Color3.fromRGB(235, 40, 40) else Color3.fromRGB(235, 235, 240)
		if BikeInput.consume("exhaust") then
			EngineAudio.cycleExhaust()
		end
		mode.Text = (if state.auto then "AUTO" else "MANUAL") .. "   ABS/TC " .. (if state.assists then "ON" else "OFF")
			.. "   " .. string.upper(EngineAudio.exhaustName())
		notice.Text = if state.crashed then "Crashed: " .. state.crashed .. "  —  press R"
			elseif state.engine == "off" then "Press Shift + I to start the engine"
			elseif state.engine == "cranking" then "Starting..."
			else ""
	end

	BikeController.Started:Connect(function()
		gui.Enabled = true
		RunService:BindToRenderStep(STEP, Enum.RenderPriority.Last.Value, update)
	end)
	BikeController.Stopped:Connect(function()
		gui.Enabled = false
		RunService:UnbindFromRenderStep(STEP)
	end)
end

return BikeHud
