--!strict
-- Plays the helmet wearing / removing animation for every character this client can see.
-- The server only publishes the timeline (character attributes); each client moves a local copy of the
-- helmet along the shared path and pulls both hands onto it with IKControls, so it works on any R15
-- Roblox avatar without uploaded animation assets.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.HelmetConfig)
local HelmetRig = require(ReplicatedStorage.Shared.Helmet.HelmetRig)

local HelmetAnimator = {}

-- One hand: the IK aims at `target`, which is the grip point plus a learned correction. IKControl on
-- physics-jointed avatars (AnimationConstraint rigs) settles ~0.6 studs short of its target, so each
-- frame the remaining hand-to-grip error is fed back into the target until the hand sits on the grip.
type Side = {
	ik: IKControl,
	hand: BasePart,
	grip: Attachment,
	target: Attachment,
	correction: Vector3, -- in shell space
}

type Anim = {
	character: Model,
	head: BasePart,
	visual: Model,
	shell: BasePart,
	sides: { Side },
	kind: string,
}

local CORRECTION_GAIN = 0.35
local CORRECTION_MAX = 1.5 -- studs at reference scale

local localPlayer = Players.LocalPlayer
local active: { [Model]: Anim } = {}

-- For the local character: helmet displacement from its worn pose (world-space delta, H_now * H_worn^-1)
-- and whether it is close enough to the head that the interior should replace the shell.
HelmetAnimator.localDelta = nil :: CFrame?
HelmetAnimator.localNearHead = false
-- The local character's animated shell, so the helmet view can hide it in the same frame it shows the interior.
HelmetAnimator.localShell = nil :: BasePart?
HelmetAnimator.isFirstPerson = function(): boolean
	return false
end

local function timeline(character: Model): (string?, number, number)
	local kind = character:GetAttribute("HelmetAnim")
	local start = character:GetAttribute("HelmetAnimStart")
	if typeof(kind) ~= "string" or typeof(start) ~= "number" then
		return nil, 0, 0
	end
	local duration = if kind == "Equip" then Config.equipDuration else Config.unequipDuration
	local progress = (workspace:GetServerTimeNow() - start) / duration
	local t = if kind == "Equip" then progress else 1 - progress
	return kind, math.clamp(t, 0, 1), progress
end

local function makeIK(humanoid: Humanoid, character: Model, side: string, target: Attachment): IKControl?
	local upper = character:FindFirstChild(side .. "UpperArm")
	local hand = character:FindFirstChild(side .. "Hand")
	if not (upper and hand) then
		return nil -- not R15
	end
	local ik = Instance.new("IKControl")
	ik.Name = "RedlineHelmetIK_" .. side
	ik.Type = Enum.IKControlType.Position
	ik.ChainRoot = upper
	ik.EndEffector = hand
	ik.Target = target
	ik.Weight = 0
	ik.SmoothTime = 0
	ik.Priority = 10 -- above the riding pose, so the hands can leave the bars
	ik.Parent = humanoid
	return ik
end

local function stop(character: Model)
	local anim = active[character]
	if not anim then
		return
	end
	active[character] = nil
	for _, side in anim.sides do
		side.ik:Destroy()
	end
	anim.visual:Destroy()
	if character == localPlayer.Character then
		HelmetAnimator.localDelta = nil
		HelmetAnimator.localNearHead = false
		HelmetAnimator.localShell = nil
	end
end

local function begin(character: Model)
	if active[character] then
		stop(character)
	end
	local head = character:FindFirstChild("Head")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (head and head:IsA("BasePart") and humanoid) then
		return
	end
	local visual = HelmetRig.cloneShell(head)
	local shell = visual and visual:FindFirstChildWhichIsA("BasePart", true)
	if not (visual and shell) then
		return
	end
	for _, d in visual:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CastShadow = true
		end
	end
	local scale = HelmetRig.headScale(head)
	local pivotToShell = visual:GetPivot():ToObjectSpace(shell.CFrame)
	local function grip(name: string, offset: Vector3): Attachment
		local a = Instance.new("Attachment")
		a.Name = name
		-- grip offsets are defined in the helmet's head-centre frame
		a.CFrame = pivotToShell:Inverse() * CFrame.new(offset * scale)
		a.Parent = shell
		return a
	end
	local left = grip("GripLeft", Config.gripLeft)
	local right = grip("GripRight", Config.gripRight)
	visual.Name = "RedlineHelmetAnim"
	visual.Parent = workspace -- created by this client: local only, never replicated

	local sides: { Side } = {}
	for _, pair in { { "Left", left }, { "Right", right } } do
		local hand = character:FindFirstChild(pair[1] .. "Hand")
		local target = Instance.new("Attachment")
		target.Name = "IKTarget" .. pair[1]
		target.CFrame = pair[2].CFrame
		target.Parent = shell
		local ik = makeIK(humanoid, character, pair[1], target)
		if ik and hand and hand:IsA("BasePart") then
			table.insert(sides, { ik = ik, hand = hand, grip = pair[2], target = target, correction = Vector3.zero })
		end
	end
	active[character] = { character = character, head = head, visual = visual, shell = shell, sides = sides, kind = "" }
end

local function update()
	for character, anim in active do
		local kind, t, progress = timeline(character)
		if character.Parent == nil then
			stop(character)
			continue
		end
		local finished = kind == nil
			or (kind == "Equip" and progress >= 1 and character:FindFirstChild(Config.accessoryName) ~= nil)
			or (kind == "Unequip" and progress >= 1)
			or progress > 1.6
		if finished then
			stop(character)
			continue
		end
		local worn = HelmetRig.wornCFrame(anim.head)
		local scale = HelmetRig.headScale(anim.head)
		local now = worn * HelmetRig.pathOffset(t, scale)
		anim.visual:PivotTo(now)
		anim.shell.Transparency = 1 - HelmetRig.fade(t)
		local w = HelmetRig.handWeight(t)
		local shellCF = anim.shell.CFrame
		for _, side in anim.sides do
			side.ik.Weight = w
			if w > 0.3 then
				local err = shellCF:VectorToObjectSpace(side.hand.Position - side.grip.WorldPosition)
				local c = side.correction - err * CORRECTION_GAIN
				local limit = CORRECTION_MAX * scale
				if c.Magnitude > limit then
					c = c.Unit * limit
				end
				side.correction = c
			end
			side.target.Position = side.grip.Position + side.correction
		end
		if character == localPlayer.Character then
			local near = (now.Position - worn.Position).Magnitude < Config.interiorSwapDistance * scale
			HelmetAnimator.localDelta = now * worn:Inverse()
			HelmetAnimator.localNearHead = near
			HelmetAnimator.localShell = anim.shell
		end
	end
end

local function watch(character: Model)
	local function onAnim()
		if character:GetAttribute("HelmetAnim") ~= nil then
			begin(character)
		end
	end
	character:GetAttributeChangedSignal("HelmetAnim"):Connect(onAnim)
	onAnim()
end

local function watchPlayer(player: Player)
	if player.Character then
		task.spawn(watch, player.Character)
	end
	player.CharacterAdded:Connect(watch)
	player.CharacterRemoving:Connect(stop)
end

function HelmetAnimator.start(isFirstPerson: () -> boolean)
	HelmetAnimator.isFirstPerson = isFirstPerson
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	-- Before animation/IK solve each frame so the hands track the helmet's new position.
	RunService.PreAnimation:Connect(update)
end

return HelmetAnimator
