--!strict
-- Knows when you are inside the tunnel ("shelter" 0 outside .. 1 inside, easing over the mouths) so light,
-- rain, grip and sound can react, and switches on the real lights of the nearby tunnel lamps.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config.WorldConfig)

local Tunnel = {}

local MOUTH = 45 -- studs over which the effect fades in at each end

local shelter = 0

-- 0 .. 1 for any point in the world
function Tunnel.shelterAt(position: Vector3): number
	local cfg = Config.tunnel
	if position.Z < cfg.leftZ - 1 or position.Z > cfg.rightZ + 1 or position.Y > cfg.height + 1 then
		return 0
	end
	local depth = math.min(position.X - cfg.fromX, cfg.toX - position.X)
	return math.clamp((depth + 8) / MOUTH, 0, 1)
end

-- for the listener / viewer
function Tunnel.shelter(): number
	return shelter
end

function Tunnel.start()
	local cfg = Config.tunnel
	local lights: { [Instance]: PointLight } = {}
	local timer = 1

	RunService.Heartbeat:Connect(function(dt)
		local eye = workspace.CurrentCamera.CFrame.Position
		shelter += (Tunnel.shelterAt(eye) - shelter) * (1 - math.exp(-8 * dt))
		-- Roblox's own sounds (footsteps) get a corridor echo too
		local reverb = if shelter > 0.5 then Enum.ReverbType.StoneCorridor else Enum.ReverbType.NoReverb
		if SoundService.AmbientReverb ~= reverb then
			SoundService.AmbientReverb = reverb
		end

		timer += dt
		if timer < 0.25 then
			return
		end
		timer = 0
		for _, lamp in CollectionService:GetTagged("RedlineTunnelLamp") do
			if not lamp:IsA("BasePart") then
				continue
			end
			local near = math.abs(lamp.Position.X - eye.X) < cfg.lampDraw
			local light = lights[lamp]
			if near and (not light or light.Parent ~= lamp) then
				local created = Instance.new("PointLight")
				created.Color = Color3.fromRGB(255, 196, 126)
				created.Range = cfg.lampRange
				created.Brightness = 2.2
				created.Shadows = false
				created.Parent = lamp
				lights[lamp] = created
				light = created
			end
			if light then
				light.Enabled = near
			end
		end
	end)
end

return Tunnel
