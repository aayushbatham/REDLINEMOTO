--!strict
-- The bike's own instrument screen: rev bar with shift light, gear, speed and rpm, drawn on the TFT
-- panel of every ridden bike. Your bike reads the simulation; others read the replicated attributes.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeFrame = require(ReplicatedStorage.Shared.Bike.BikeFrame)
local BikeController = require(script.Parent.BikeController)
local EngineAudio = require(script.Parent.Parent.Audio.EngineAudio)

local BikeDisplay = {}

local CANVAS = Vector2.new(340, 158)
local SEGMENTS = 26
local THICKNESS = 0.05
local SHIFT_MARGIN = 600 -- rpm below the redline where the shift light starts

local WHITE = Color3.fromRGB(235, 242, 255)
local AMBER = Color3.fromRGB(255, 176, 32)
local RED = Color3.fromRGB(255, 42, 42)
local GREEN = Color3.fromRGB(60, 230, 120)
local DIM = Color3.fromRGB(34, 40, 52)
local PANEL = Color3.fromRGB(16, 21, 31)

type Screen = {
	part: Part,
	gui: SurfaceGui,
	segments: { Frame },
	gearBox: Frame,
	gear: TextLabel,
	speed: TextLabel,
	rpm: TextLabel,
	mode: TextLabel,
}

local screens: { [Model]: Screen } = {}

local function box(parent: Instance, x: number, y: number, w: number, h: number, colour: Color3): Frame
	local frame = Instance.new("Frame")
	frame.Position = UDim2.fromOffset(x, y)
	frame.Size = UDim2.fromOffset(w, h)
	frame.BackgroundColor3 = colour
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function text(parent: Instance, name: string, x: number, y: number, w: number, h: number, size: number,
	align: Enum.TextXAlignment): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = UDim2.fromOffset(x, y)
	label.Size = UDim2.fromOffset(w, h)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = size
	label.TextColor3 = WHITE
	label.TextXAlignment = align
	label.Text = ""
	label.Parent = parent
	return label
end

local function build(model: Model, chassis: BasePart): Screen
	local screen = Config.rig.screen
	local frame = BikeFrame.frameFromRoot(chassis)
	local normal = frame:VectorToWorldSpace(screen.normal).Unit
	local up = frame:VectorToWorldSpace(Vector3.new(0, screen.normal.Z, -screen.normal.Y)).Unit
	local centre = frame:PointToWorldSpace(screen.position) + normal * (screen.lift - THICKNESS / 2)

	local part = Instance.new("Part")
	part.Name = "RedlineDisplay"
	part.Size = Vector3.new(screen.size.X, screen.size.Y, THICKNESS)
	part.CFrame = CFrame.lookAt(centre, centre + normal, up) -- front face towards the rider
	part.Transparency = 1
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = chassis
	weld.Part1 = part
	weld.Parent = part

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = CANVAS
	gui.LightInfluence = 0
	gui.MaxDistance = 90
	gui.Enabled = false
	gui.Parent = part

	local back = box(gui, 0, 0, CANVAS.X, CANVAS.Y, Color3.fromRGB(5, 7, 12))
	local segments = {}
	for i = 1, SEGMENTS do
		-- bars grow taller towards the redline
		local height = 18 + math.floor(20 * (i / SEGMENTS) ^ 1.5)
		table.insert(segments, box(back, math.floor(8 + (i - 1) * 12.5), 44 - height, 10, height, DIM))
	end
	local gearBox = box(back, 8, 52, 84, 98, PANEL)
	local gear = text(gearBox, "Gear", 0, 0, 84, 98, 86, Enum.TextXAlignment.Center)
	local speed = text(back, "Speed", 96, 48, 188, 80, 82, Enum.TextXAlignment.Right)
	local unit = text(back, "Unit", 288, 96, 48, 24, 17, Enum.TextXAlignment.Left)
	unit.Text = "km/h"
	local rpm = text(back, "Rpm", 102, 126, 130, 26, 21, Enum.TextXAlignment.Left)
	local mode = text(back, "Mode", 214, 128, 118, 24, 15, Enum.TextXAlignment.Right)
	mode.TextColor3 = Color3.fromRGB(130, 175, 235)

	part.Parent = model
	return {
		part = part, gui = gui, segments = segments, gearBox = gearBox, gear = gear, speed = speed,
		rpm = rpm, mode = mode,
	}
end

local function show(screen: Screen, rpm: number, gear: number, speed: number, mode: string)
	local engine = Config.spec.engine
	local top = engine.limiterRpm + 500
	local lit = math.floor(rpm / top * SEGMENTS + 0.5)
	for i, segment in screen.segments do
		local at = i / SEGMENTS * top
		local colour = if at > engine.redlineRpm - 1000 then RED
			elseif at > engine.redlineRpm - 3500 then AMBER
			else WHITE
		segment.BackgroundColor3 = if i <= lit then colour else DIM
	end
	local shift = rpm >= engine.redlineRpm - SHIFT_MARGIN and os.clock() * 12 % 1 < 0.5
	screen.gearBox.BackgroundColor3 = if shift then RED else PANEL
	screen.gear.Text = if gear == 0 then "N" else tostring(gear)
	screen.gear.TextColor3 = if gear == 0 then GREEN else WHITE
	screen.speed.Text = tostring(math.floor(math.abs(speed) * 3.6 + 0.5))
	screen.rpm.Text = `{math.floor(rpm / 100 + 0.5) * 100} rpm`
	screen.mode.Text = mode
end

local function update()
	local session = BikeController.session()
	for _, model in CollectionService:GetTagged(Config.tag) do
		if not model:IsA("Model") then
			continue
		end
		local chassis = model:FindFirstChild("Chassis")
		if not (chassis and chassis:IsA("BasePart")) then
			continue
		end
		local screen = screens[model]
		if not screen or screen.part.Parent ~= model then
			screen = build(model, chassis)
			screens[model] = screen
		end
		local s = screen :: Screen
		local own = session ~= nil and session.model == model
		local ridden = own or model:GetAttribute("RiderUserId") ~= nil
		s.gui.Enabled = ridden -- switched off, the model's own dial artwork shows
		if not ridden then
			continue
		end
		if own and session then
			local state = session.state
			local mode = if state.engine == "off" then "SHIFT + I"
				elseif state.engine == "cranking" then "STARTING"
				else `{if state.auto then "AUTO" else "MAN"}  {string.upper(EngineAudio.exhaustName())}`
			show(s, state.rpm, state.gear, state.speed, mode)
		else
			show(s, model:GetAttribute("Rpm") or 0, model:GetAttribute("Gear") or 0,
				model:GetAttribute("Speed") or 0, "")
		end
	end
end

function BikeDisplay.start()
	RunService.Heartbeat:Connect(update)
end

return BikeDisplay
