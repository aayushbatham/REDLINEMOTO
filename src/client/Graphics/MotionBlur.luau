--!strict
-- Motion blur as far as Roblox allows: there is no per-pixel motion blur, so the whole view softens when
-- it turns quickly and, slightly, at high speed. Zooming in keeps the speed part off.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)
local Lens = require(script.Parent.Parent.Camera.Lens)

local MotionBlur = {}

-- riding: the local rider's simulation state, nil on foot
function MotionBlur.start(riding: () -> any)
	local cfg = Config.motionBlur
	if not cfg.enabled then
		return
	end
	local camera = workspace.CurrentCamera
	local effect = Instance.new("BlurEffect")
	effect.Name = "RedlineMotionBlur"
	effect.Size = 0
	effect.Enabled = false
	effect.Parent = camera

	local last = camera.CFrame.LookVector
	local size = 0
	RunService:BindToRenderStep("RedlineMotionBlur", Enum.RenderPriority.Camera.Value + 5, function(dt)
		local look = camera.CFrame.LookVector
		local angle = math.acos(math.clamp(look:Dot(last), -1, 1))
		last = look
		-- a jump (respawn, view change) is not motion
		local turning = if angle > 0.6 then 0 else angle / math.max(dt, 1 / 240)
		local target = math.clamp((turning - cfg.turnFrom) * cfg.turnGain, 0, cfg.turnMax)

		local state = riding()
		if state then
			local full = Config.speed.full / 3.6
			target += cfg.speed * math.clamp(math.abs(state.speed) / full, 0, 1) ^ 2 * (1 - Lens.amount())
		end
		size += (target - size) * (1 - math.exp(-(if target > size then 22 else 12) * dt))
		effect.Size = size
		effect.Enabled = size > 0.4
	end)
end

return MotionBlur
