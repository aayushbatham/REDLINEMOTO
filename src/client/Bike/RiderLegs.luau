--!strict
-- Two-bone leg solver for seated riders. IKControl can't hold feet on the pegs within the avatar's joint
-- limits, so the hip, knee and ankle joints are posed directly each frame (works on any R15 avatar,
-- whether its joints are AnimationConstraints or Motor6Ds).

local RiderLegs = {}

export type Leg = {
	hip: Instance,
	knee: Instance,
	ankle: Instance,
	pelvis: BasePart,
	side: number, -- -1 left, 1 right
	hipA: Attachment,
	hipB: Attachment,
	kneeA: Attachment,
	kneeB: Attachment,
	ankleA: Attachment,
	ankleB: Attachment,
}

local function jointNamed(character: Model, name: string): Instance?
	for _, d in character:GetDescendants() do
		if d.Name == name and (d:IsA("AnimationConstraint") or d:IsA("Motor6D")) then
			return d
		end
	end
	return nil
end

function RiderLegs.new(character: Model, side: "Left" | "Right"): Leg?
	local pelvis = character:FindFirstChild("LowerTorso")
	local upper = character:FindFirstChild(side .. "UpperLeg")
	local lower = character:FindFirstChild(side .. "LowerLeg")
	local foot = character:FindFirstChild(side .. "Foot")
	if not (pelvis and pelvis:IsA("BasePart") and upper and lower and foot) then
		return nil
	end
	local hip, knee, ankle = jointNamed(character, side .. "Hip"), jointNamed(character, side .. "Knee"),
		jointNamed(character, side .. "Ankle")
	local function att(part: Instance, name: string): Attachment?
		local a = part:FindFirstChild(side .. name .. "RigAttachment")
		return if a and a:IsA("Attachment") then a else nil
	end
	local hipA, hipB = att(pelvis, "Hip"), att(upper, "Hip")
	local kneeA, kneeB = att(upper, "Knee"), att(lower, "Knee")
	local ankleA, ankleB = att(lower, "Ankle"), att(foot, "Ankle")
	if not (hip and knee and ankle and hipA and hipB and kneeA and kneeB and ankleA and ankleB) then
		return nil
	end
	return {
		hip = hip, knee = knee, ankle = ankle, pelvis = pelvis, side = if side == "Left" then -1 else 1,
		hipA = hipA, hipB = hipB, kneeA = kneeA, kneeB = kneeB, ankleA = ankleA, ankleB = ankleB,
	}
end

-- Rotation whose -Y runs along `down` and whose X is as close to `lateral` as possible.
local function basis(down: Vector3, lateral: Vector3): CFrame
	local y = -down.Unit
	local x = (lateral - y * lateral:Dot(y)).Unit
	return CFrame.fromMatrix(Vector3.zero, x, y)
end

local function place(rotation: CFrame, localPoint: Vector3, worldPoint: Vector3): CFrame
	return rotation + (worldPoint - rotation:VectorToWorldSpace(localPoint))
end

-- Puts the ankle at `goal` (world), knee bent toward the front and slightly out. The foot stays level with
-- the bike unless `toeDown` (rad) points it at the road.
function RiderLegs.solve(leg: Leg, frame: CFrame, goal: Vector3, toeDown: number?)
	local pelvis = leg.pelvis.CFrame
	local hip = (pelvis * leg.hipA.CFrame).Position
	local thighBone = leg.kneeA.Position - leg.hipB.Position
	local shinBone = leg.ankleA.Position - leg.kneeB.Position
	local a, b = thighBone.Magnitude, shinBone.Magnitude
	local to = goal - hip
	if to.Magnitude < 1e-3 then
		return
	end
	local d = math.clamp(to.Magnitude, math.abs(a - b) + 0.05, a + b - 0.02)
	local along = to.Unit
	local pole = frame:VectorToWorldSpace(Vector3.new(0.45 * leg.side, 0.35, -1))
	local bend = (pole - along * pole:Dot(along)).Unit
	local cosHip = math.clamp((a * a + d * d - b * b) / (2 * a * d), -1, 1)
	local knee = hip + along * (a * cosHip) + bend * (a * math.sqrt(1 - cosHip * cosHip))
	local ankle = hip + along * d
	local lateral = bend:Cross(along)
	if lateral:Dot(frame.RightVector) < 0 then
		lateral = -lateral
	end

	local thigh = place(basis(knee - hip, lateral) * basis(thighBone, Vector3.xAxis):Inverse(), leg.hipB.Position, hip)
	local shin = place(basis(ankle - knee, lateral) * basis(shinBone, Vector3.xAxis):Inverse(), leg.kneeB.Position, knee)
	local foot = place(frame.Rotation * CFrame.Angles(-(toeDown or 0), 0, 0), leg.ankleB.Position, ankle)

	-- child = parent * parentAttachment * Transform * childAttachment^-1
	local function set(joint: Instance, parentAttachment: CFrame, childPart: CFrame, childAttachment: CFrame)
		(joint :: any).Transform = parentAttachment:Inverse() * childPart * childAttachment
	end
	set(leg.hip, pelvis * leg.hipA.CFrame, thigh, leg.hipB.CFrame)
	set(leg.knee, thigh * leg.kneeA.CFrame, shin, leg.kneeB.CFrame)
	set(leg.ankle, shin * leg.ankleA.CFrame, foot, leg.ankleB.CFrame)
end

function RiderLegs.reset(leg: Leg)
	for _, joint in { leg.hip, leg.knee, leg.ankle } do
		(joint :: any).Transform = CFrame.identity
	end
end

return RiderLegs
