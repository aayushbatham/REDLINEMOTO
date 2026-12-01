--!strict
-- The only writer of the camera's field of view. Cameras set the base view with Lens.setBase; holding
-- the zoom button eases in on top of it and eases back out on release.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config.FirstPersonConfig)
local Keybinds = require(ReplicatedStorage.Shared.Config.Keybinds)

local Lens = {}

local base = Config.fieldOfView
local amount, velocity = 0, 0 -- 0 = normal view, 1 = fully zoomed
local widen: { [string]: number } = {} -- extra degrees, by cause
local normalSensitivity: number? = nil

local function magnification(): number
	return 1 + (Config.zoom.magnification - 1) * amount
end

local function held(): boolean
	if GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() then
		return false
	end
	for _, binding in Keybinds.zoom :: { any } do
		if binding.EnumType == Enum.UserInputType then
			if UserInputService:IsMouseButtonPressed(binding) then
				return true
			end
		elseif UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, binding) then
			return true
		end
	end
	return false
end

-- 0 = normal view, 1 = fully zoomed (eased)
function Lens.amount(): number
	return amount
end

function Lens.base(): number
	return base
end

-- degrees added to the view (sense of speed), one value per cause; fades out as you zoom
function Lens.setWiden(cause: string, degrees: number)
	widen[cause] = degrees
end

function Lens.setBase(fieldOfView: number)
	base = fieldOfView
end

-- multiply look speed by this so aiming stays steady while zoomed
function Lens.lookScale(): number
	return magnification() ^ -0.85
end

local function step(dt: number)
	dt = math.min(dt, 1 / 30)
	local target = if held() then 1 else 0
	-- critically damped spring: soft start, soft stop
	local w = Config.zoom.response
	velocity += (w * w * (target - amount) - 2 * w * velocity) * dt
	amount = math.clamp(amount + velocity * dt, 0, 1)
	if target == 0 and amount < 0.001 then
		amount, velocity = 0, 0
	end

	local extra = 0
	for _, degrees in widen do
		extra += degrees
	end
	local half = math.tan(math.rad(base + extra * (1 - amount)) / 2) / magnification()
	workspace.CurrentCamera.FieldOfView = math.deg(2 * math.atan(half))

	if amount > 0 then
		local normal = normalSensitivity or UserInputService.MouseDeltaSensitivity
		normalSensitivity = normal
		UserInputService.MouseDeltaSensitivity = normal * Lens.lookScale()
	elseif normalSensitivity then
		UserInputService.MouseDeltaSensitivity = normalSensitivity
		normalSensitivity = nil
	end
end

function Lens.start()
	RunService:BindToRenderStep("RedlineLens", Enum.RenderPriority.Camera.Value + 2, step)
end

return Lens
