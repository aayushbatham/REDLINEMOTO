--!strict
-- Full-body awareness in first person: the player's own Roblox character stays visible (arms, hands,
-- torso, legs) instead of being hidden by the default camera. The head and anything attached to it
-- (hair, hats, the helmet shell) stay hidden so they don't block the view.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.FirstPersonConfig)
local HelmetConfig = require(ReplicatedStorage.Shared.Config.HelmetConfig)

local FirstPersonBody = {}

local RENDER_STEP = "RedlineFirstPersonBody"
local player = Players.LocalPlayer
local visible: { BasePart } = {}
local hidden: { BasePart } = {}
local torso: { BasePart } = {} -- upper body and what is worn on it: the eyes sit inside it
local waist: { BasePart } = {} -- lower torso and what is worn on it: hidden while riding
local NEAR = 1.05 -- studs: any part but a hand closer to the eye than this is hidden
export type Mode = "off" | "first" | "ride" | "all"
local mode: Mode = "off"

-- The two parts a joint connects. Weld/WeldConstraint use Part0/Part1; RigidConstraint uses attachments.
local function jointParts(joint: Instance): (Instance?, Instance?)
	if joint:IsA("JointInstance") or joint:IsA("WeldConstraint") then
		local j = joint :: any
		return j.Part0, j.Part1
	elseif joint:IsA("RigidConstraint") then
		local a0, a1 = joint.Attachment0, joint.Attachment1
		return a0 and a0.Parent, a1 and a1.Parent
	end
	return nil, nil
end

-- Parts attached to the head (hair, hats, helmets, face accessories) would sit inside the view.
local function isHeadAccessoryPart(part: BasePart): boolean
	-- Our own helmet (a welded Model, not an Accessory) is always on the head.
	if part.Parent and part.Parent.Name == HelmetConfig.accessoryName then
		return true
	end
	local accessory = part:FindFirstAncestorWhichIsA("Accessory")
	if not accessory then
		return false
	end
	for _, joint in part:GetChildren() do
		local p0, p1 = jointParts(joint)
		local other = if p0 == part then p1 else p0
		if other and Config.hiddenPartNames[other.Name] then
			return true
		end
	end
	local attachment = part:FindFirstChildWhichIsA("Attachment")
	return attachment ~= nil and (string.find(attachment.Name, "Hat") ~= nil
		or string.find(attachment.Name, "Hair") ~= nil
		or string.find(attachment.Name, "Face") ~= nil)
end

-- upper arms are included: they sit beside the eyes and shoulder armour would fill the view
local UPPER = { UpperTorso = true, LeftUpperArm = true, RightUpperArm = true }
local LOWER = { LowerTorso = true }

local function belongsTo(part: BasePart, body: { [string]: boolean }): boolean
	if body[part.Name] then
		return true
	end
	if not part:FindFirstAncestorWhichIsA("Accessory") then
		return false
	end
	for _, joint in part:GetChildren() do
		local p0, p1 = jointParts(joint)
		local other = if p0 == part then p1 else p0
		if other and body[other.Name] then
			return true
		end
	end
	return false
end

-- distance from a point to the box around a part
local function distanceTo(part: BasePart, point: Vector3): number
	local p = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	local closest = Vector3.new(math.clamp(p.X, -half.X, half.X), math.clamp(p.Y, -half.Y, half.Y),
		math.clamp(p.Z, -half.Z, half.Z))
	return (p - closest).Magnitude
end

local function collect(character: Model)
	local parts, head, body, lower = {}, {}, {}, {}
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			if Config.hiddenPartNames[d.Name] or isHeadAccessoryPart(d) then
				table.insert(head, d)
			elseif belongsTo(d, UPPER) then
				table.insert(body, d)
			elseif belongsTo(d, LOWER) then
				table.insert(lower, d)
			else
				table.insert(parts, d)
			end
		end
	end
	visible, hidden, torso, waist = parts, head, body, lower
end

local function onCharacter(character: Model)
	collect(character)
	local pending = false
	character.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") or d:IsA("JointInstance") or d:IsA("RigidConstraint") then
			if not pending then
				pending = true
				task.defer(function()
					pending = false
					collect(character)
				end)
				-- joint references (Part0/Part1, attachments) can resolve after the instances arrive
				task.delay(0.5, collect, character)
			end
		end
	end)
	character.DescendantRemoving:Connect(function(d)
		if d:IsA("BasePart") then
			task.defer(collect, character)
		end
	end)
end

-- "first": own body visible, head hidden. "ride": the helmet camera sits where the upper body is, so
-- only arms and legs show. "all": whole character visible (custom third-person camera).
-- "off": leave visibility to the default camera.
function FirstPersonBody.setMode(nextMode: Mode)
	if nextMode == mode then
		return
	end
	mode = nextMode
	RunService:UnbindFromRenderStep(RENDER_STEP)
	if mode == "off" then
		for _, list in { hidden, torso, waist, visible } do
			for _, part in list do
				part.LocalTransparencyModifier = 0
			end
		end
		return
	end
	-- After the default camera, which sets LocalTransparencyModifier = 1 on the whole body in first person.
	RunService:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Camera.Value + 2, function()
		local eye = workspace.CurrentCamera.CFrame.Position
		local own = mode ~= "all" -- looking out of the character's own head
		-- anything that would cut through the view is hidden; hands stay (they come close on purpose)
		local function show(part: BasePart, hide: boolean)
			if own and not hide and not string.find(part.Name, "Hand") then
				hide = distanceTo(part, eye) < NEAR
			end
			part.LocalTransparencyModifier = if hide then 1 else 0
		end
		for _, part in visible do
			show(part, false)
		end
		for _, part in torso do
			show(part, own)
		end
		for _, part in waist do
			show(part, mode == "ride")
		end
		local headValue = if mode == "all" then 0 else 1
		for _, part in hidden do
			-- the worn helmet shell is driven by the helmet view while it animates
			part.LocalTransparencyModifier = headValue
		end
	end)
end

function FirstPersonBody.start()
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player.CharacterAdded:Connect(onCharacter)
end

return FirstPersonBody
