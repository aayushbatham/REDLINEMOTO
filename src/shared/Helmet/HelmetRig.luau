--!strict
-- Shared helmet maths: fitting the shell to any Roblox head, and the wearing-animation path.
-- Used by the server (to attach the real accessory) and by every client (to animate it).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.HelmetConfig)

local HelmetRig = {}

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function HelmetRig.getShellTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(Config.shellAssetName)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

-- Uniform scale from the helmet template to this head: the cavity must enclose the head on every axis.
function HelmetRig.headScale(head: BasePart): number
	local h, c = head.Size, Config.interiorCavity
	return math.max(h.X / c.X, h.Y / c.Y, h.Z / c.Z, 0.2)
end

-- Helmet head-centre frame when worn, in world space: neck opening seated at the bottom of the head.
function HelmetRig.wornCFrame(head: BasePart): CFrame
	local s = HelmetRig.headScale(head)
	local y = -head.Size.Y / 2 + (Config.neckDrop + Config.seatOffset.Y) * s
	return head.CFrame * CFrame.new(Config.seatOffset.X * s, y, Config.seatOffset.Z * s)
end

-- Clone of the shell model scaled to the head. Its pivot is the helmet's head centre.
function HelmetRig.cloneShell(head: BasePart): Model?
	local template = HelmetRig.getShellTemplate()
	if not template then
		return nil
	end
	local model = template:Clone()
	model:ScaleTo(model:GetScale() * HelmetRig.headScale(head))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
		end
	end
	return model
end

-- Catmull-Rom through the keyframe positions with eased timing; returns the helmet offset in the
-- worn head-centre frame for progress t (0 = held at the chest, 1 = worn), already scaled.
function HelmetRig.pathOffset(t: number, scale: number): CFrame
	local keys = Config.keyframes
	t = math.clamp(t, 0, 1)
	local i = 1
	while i < #keys - 1 and t > keys[i + 1].t do
		i += 1
	end
	local k1, k2 = keys[i], keys[i + 1]
	local k0 = keys[math.max(i - 1, 1)]
	local k3 = keys[math.min(i + 2, #keys)]
	local u = smoothstep((t - k1.t) / math.max(k2.t - k1.t, 1e-4))
	local u2, u3 = u * u, u * u * u
	local p = 0.5 * ((2 * k1.pos) + (-k0.pos + k2.pos) * u
		+ (2 * k0.pos - 5 * k1.pos + 4 * k2.pos - k3.pos) * u2
		+ (-k0.pos + 3 * k1.pos - 3 * k2.pos + k3.pos) * u3)
	local pitch = k1.pitch + (k2.pitch - k1.pitch) * u
	return CFrame.new(p * scale) * CFrame.Angles(math.rad(pitch), 0, 0)
end

-- IK hand weight along the path (same curve for putting on and taking off).
function HelmetRig.handWeight(t: number): number
	local w = Config.handWeight
	if t < w.inEnd then
		return smoothstep(t / w.inEnd)
	elseif t > w.outStart then
		return 1 - smoothstep((t - w.outStart) / (1 - w.outStart))
	end
	return 1
end

-- Visibility of the helmet at the very start of the path (it appears in the hands).
function HelmetRig.fade(t: number): number
	return smoothstep(t / Config.fadeInEnd)
end

return HelmetRig
