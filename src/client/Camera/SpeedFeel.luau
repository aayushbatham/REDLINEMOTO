--!strict
-- What a rider's eyes and neck report at speed, on top of the riding camera: the view widens so the road
-- rushes past, the road shakes your head, the wind buffets it, and you tuck in behind the screen.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)
local Lens = require(script.Parent.Lens)

local SpeedFeel = {}

-- riding: the local rider's simulation state, nil on foot
function SpeedFeel.start(isFirstPerson: () -> boolean, riding: () -> any)
	local cfg = Config.speed
	local camera = workspace.CurrentCamera
	local amount = 0 -- 0 slow .. 1 flat out

	-- after the riding camera has placed the view, before the helmet follows it
	RunService:BindToRenderStep("RedlineSpeedFeel", Enum.RenderPriority.Camera.Value + 2, function(dt)
		local state = riding()
		local target = 0
		if state and not state.crashed then
			local kmh = math.abs(state.speed) * 3.6
			target = math.clamp((kmh - cfg.from) / (cfg.full - cfg.from), 0, 1)
		end
		amount += (target - amount) * (1 - math.exp(-6 * dt))
		Lens.setWiden("speed", cfg.fovBoost * amount ^ 1.2)
		if not state or amount < 0.002 then
			return
		end

		local first = isFirstPerson()
		local steady = (1 - 0.75 * Lens.amount()) * (if first then 1 else 0.35)
		local rough = amount ^ 1.6 * steady
		local wind = rough * (1 - 0.65 * state.tuck) -- ducked, you are out of the blast
		local t = os.clock()
		local function noise(rate: number, seed: number): number
			return math.clamp(math.noise(t * rate, seed) * 2, -1, 1)
		end
		local offset = CFrame.new(noise(21, 1.3) * cfg.jitter * rough, noise(26, 7.7) * cfg.jitter * rough, 0)
			* CFrame.Angles(
				math.rad(noise(17, 3.1) * cfg.shakeDeg * rough),
				math.rad(noise(3.3, 9.4) * cfg.buffetDeg * 0.5 * wind),
				math.rad(noise(4.6, 5.2) * cfg.buffetDeg * wind))
		if first then
			offset = CFrame.new(0, -cfg.tuck * 0.4 * amount, -cfg.tuck * amount) * offset
		end
		camera.CFrame = camera.CFrame * offset
	end)
end

return SpeedFeel
