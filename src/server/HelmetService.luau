--!strict
-- Server authority for the rider helmet. Clients only ask to toggle; the server decides, drives the
-- wearing-animation timeline through character attributes, and attaches the real (replicated) accessory.
--
-- Character attributes (read by every client):
--   HelmetWorn: boolean          helmet is on the head
--   HelmetAnim: "Equip"|"Unequip" an animation is playing (nil otherwise)
--   HelmetAnimStart: number      workspace:GetServerTimeNow() when it started

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.HelmetConfig)
local HelmetRig = require(ReplicatedStorage.Shared.Helmet.HelmetRig)

local HelmetService = {}

local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("HelmetRequest") :: RemoteEvent
local lastRequest: { [Player]: number } = {}
local PREV_TRANSPARENCY = "RLM_PrevTransparency"

local function isOnHead(part: BasePart, head: BasePart): boolean
	for _, j in part:GetChildren() do
		if j:IsA("JointInstance") or j:IsA("WeldConstraint") then
			local w = j :: any
			if w.Part0 == head or w.Part1 == head then
				return true
			end
		elseif j:IsA("RigidConstraint") then
			local a0, a1 = j.Attachment0, j.Attachment1
			if (a0 and a0.Parent == head) or (a1 and a1.Parent == head) then
				return true
			end
		end
	end
	return false
end

-- Hair, hats and face accessories would poke through the helmet: hide them while it is worn.
local function setHeadAccessoriesHidden(character: Model, head: BasePart, hidden: boolean)
	for _, acc in character:GetChildren() do
		if acc:IsA("Accessory") and acc.Name ~= Config.accessoryName then
			local handle = acc:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") and isOnHead(handle, head) then
				if hidden then
					if handle:GetAttribute(PREV_TRANSPARENCY) == nil then
						handle:SetAttribute(PREV_TRANSPARENCY, handle.Transparency)
					end
					handle.Transparency = 1
				else
					local prev = handle:GetAttribute(PREV_TRANSPARENCY)
					if typeof(prev) == "number" then
						handle.Transparency = prev
					end
					handle:SetAttribute(PREV_TRANSPARENCY, nil)
				end
			end
		end
	end
end

local function attachHelmet(character: Model, head: BasePart): boolean
	local model = HelmetRig.cloneShell(head)
	if not model then
		warn("[HelmetService] ReplicatedStorage.Assets." .. Config.shellAssetName .. " missing")
		return false
	end
	model:PivotTo(HelmetRig.wornCFrame(head))
	local shell = model:FindFirstChildWhichIsA("BasePart", true)
	if not shell then
		model:Destroy()
		return false
	end
	-- A plain welded Model rather than an Accessory: Roblox re-welds attachment-less accessories to the top
	-- of the head and rescales accessories by the avatar's body-scale values, both of which would undo
	-- the per-head fit computed by HelmetRig.
	local helmet = Instance.new("Model")
	helmet.Name = Config.accessoryName
	shell.Name = "Handle"
	shell.Anchored = false
	shell.Parent = helmet
	model:Destroy()

	local weld = Instance.new("Weld")
	weld.Name = "HelmetWeld"
	weld.Part0 = head
	weld.Part1 = shell
	weld.C0 = head.CFrame:ToObjectSpace(shell.CFrame)
	weld.Parent = shell
	helmet.Parent = character
	return true
end

local function detachHelmet(character: Model)
	local existing = character:FindFirstChild(Config.accessoryName)
	if existing then
		existing:Destroy()
	end
end

local function toggle(player: Player)
	local now = os.clock()
	if now - (lastRequest[player] or 0) < Config.cooldown then
		return
	end
	lastRequest[player] = now

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	if not (character and humanoid and humanoid.Health > 0 and head and head:IsA("BasePart")) then
		return
	end
	if character:GetAttribute("HelmetAnim") ~= nil then
		return -- already animating
	end
	if (character:GetAttribute("RidingSpeed") or 0) > 1 then
		return -- both hands are needed on the bars while moving
	end
	if not HelmetRig.getShellTemplate() then
		warn("[HelmetService] helmet asset missing; cannot toggle")
		return
	end

	local token = (character:GetAttribute("HelmetToken") or 0) + 1
	character:SetAttribute("HelmetToken", token)
	local wearing = character:GetAttribute("HelmetWorn") == true

	if not wearing then
		character:SetAttribute("HelmetAnimStart", workspace:GetServerTimeNow())
		character:SetAttribute("HelmetAnim", "Equip")
		setHeadAccessoriesHidden(character, head, true)
		task.delay(Config.equipDuration, function()
			if character.Parent and character:GetAttribute("HelmetToken") == token then
				if attachHelmet(character, head) then
					character:SetAttribute("HelmetWorn", true)
				else
					setHeadAccessoriesHidden(character, head, false)
				end
				character:SetAttribute("HelmetAnim", nil)
			end
		end)
	else
		detachHelmet(character)
		character:SetAttribute("HelmetWorn", false)
		character:SetAttribute("HelmetAnimStart", workspace:GetServerTimeNow())
		character:SetAttribute("HelmetAnim", "Unequip")
		task.delay(Config.unequipDuration, function()
			if character.Parent and character:GetAttribute("HelmetToken") == token then
				setHeadAccessoriesHidden(character, head, false)
				character:SetAttribute("HelmetAnim", nil)
			end
		end)
	end
end

function HelmetService.start()
	remote.OnServerEvent:Connect(function(player, action)
		if action == "toggle" then
			toggle(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
	end)
end

return HelmetService
