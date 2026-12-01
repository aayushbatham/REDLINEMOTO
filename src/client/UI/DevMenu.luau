--!strict
-- Developer menu (P): set the time of day, weather and wind, and call a lightning strike. Shown to anyone
-- in Studio and otherwise only to the game's owner; the server checks the same rule.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)
local Config = require(ReplicatedStorage.Shared.Config.WeatherConfig)
local Cursor = require(script.Parent.Parent.Camera.Cursor)

local DevMenu = {}

local IDLE = Color3.fromRGB(40, 44, 54)
local CHOSEN = Color3.fromRGB(220, 60, 40)

local function make(class: string, properties: { [string]: any }, parent: Instance): any
	local instance = Instance.new(class :: any) :: any
	for key, value in properties do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function corner(parent: Instance, radius: number)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function title(text: string): string
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

function DevMenu.start()
	local player = Players.LocalPlayer
	local allowed = RunService:IsStudio()
		or (game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId)
	if not allowed then
		return
	end
	local state = ReplicatedStorage:WaitForChild("Weather")
	local request = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("WeatherRequest") :: RemoteEvent

	local gui = make("ScreenGui", { Name = "RedlineDevMenu", ResetOnSpawn = false, Enabled = false,
		DisplayOrder = 50 }, player:WaitForChild("PlayerGui"))
	local panel = make("Frame", { Name = "Panel", Position = UDim2.new(0, 20, 0.5, -170),
		Size = UDim2.fromOffset(440, 340), BackgroundColor3 = Color3.fromRGB(14, 16, 22),
		BackgroundTransparency = 0.08, BorderSizePixel = 0 }, gui)
	corner(panel, 12)

	local function text(label: string, y: number, size: number)
		make("TextLabel", { Position = UDim2.fromOffset(16, y), Size = UDim2.new(1, -32, 0, size + 6),
			BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = size,
			TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Left, Text = label }, panel)
	end

	local function button(name: string, x: number, y: number, width: number, label: string,
		onClick: () -> ()): TextButton
		local b = make("TextButton", { Name = name, Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(width, 30), BackgroundColor3 = IDLE, BorderSizePixel = 0,
			Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.new(1, 1, 1), Text = label,
			AutoButtonColor = true }, panel)
		corner(b, 7)
		b.Activated:Connect(onClick)
		return b
	end

	text("Developer menu: weather  (P to close)", 10, 17)

	local choices: { { button: TextButton, key: string, value: string } } = {}
	local function row(label: string, key: string, values: { string }, y: number)
		text(label, y, 13)
		local width = math.floor((408 - (#values - 1) * 6) / #values)
		for i, value in values do
			local b = button(key .. value, 16 + (i - 1) * (width + 6), y + 22, width, title(value), function()
				request:FireServer(key, value)
			end)
			table.insert(choices, { button = b, key = key, value = value })
		end
	end
	row("Time of day", "Time", Config.order.times, 44)
	row("Weather", "Weather", Config.order.weathers, 104)
	row("Wind", "Wind", Config.order.winds, 164)

	button("WindTurn", 16, 232, 200, "Turn wind 45 degrees", function()
		request:FireServer("WindFrom", (state:GetAttribute("WindFrom") or 0) + 45)
	end)
	button("Strike", 224, 232, 200, "Lightning strike now", function()
		request:FireServer("Strike")
	end)
	button("Night storm", 16, 272, 200, "Preset: night storm", function()
		request:FireServer("Time", "night")
		request:FireServer("Weather", "storm")
	end)
	button("Reset", 224, 272, 200, "Preset: clear day", function()
		request:FireServer("Time", "day")
		request:FireServer("Weather", "clear")
		request:FireServer("Wind", "auto")
	end)
	make("TextLabel", { Name = "Status", Position = UDim2.fromOffset(16, 308), Size = UDim2.new(1, -32, 0, 20),
		BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13,
		TextColor3 = Color3.fromRGB(150, 170, 200), TextXAlignment = Enum.TextXAlignment.Left }, panel)

	local function refresh()
		for _, choice in choices do
			choice.button.BackgroundColor3 = if state:GetAttribute(choice.key) == choice.value then CHOSEN else IDLE
		end
		panel.Status.Text = `Wind from {state:GetAttribute("WindFrom")} degrees`
	end
	state.AttributeChanged:Connect(refresh)
	refresh()

	ContextActionService:BindAction("RedlineDevMenu", function(_, input)
		if input == Enum.UserInputState.Begin then
			gui.Enabled = not gui.Enabled
			Cursor.hold("devmenu", gui.Enabled) -- the mouse is free while the menu is open
		end
		return Enum.ContextActionResult.Sink
	end, false, table.unpack(Keybinds.devMenu))
end

return DevMenu
