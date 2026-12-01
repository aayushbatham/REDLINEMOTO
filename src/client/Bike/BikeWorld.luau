--!strict
-- The simulated bike's contact with the Roblox world: ground under each wheel (height and grip) and a
-- shape cast along the direction of travel for obstacles.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.BikeConfig)

local BikeWorld = {}

local S = Config.studsPerMetre

function BikeWorld.params(bike: Model): RaycastParams
	local ignore: { Instance } = { bike, workspace.CurrentCamera }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return params
end

-- Heights are in metres.
function BikeWorld.ground(state: any, params: RaycastParams): { frontY: number?, rearY: number?, grip: number }
	local half = Config.spec.wheelbase / 2
	local fx, fz = -math.sin(state.yaw), -math.cos(state.yaw)
	local gripSum, gripCount = 0, 0
	local function sample(offset: number): number?
		local origin = Vector3.new(state.x + fx * offset, state.y + 1.1, state.z + fz * offset) * S
		local hit = workspace:Raycast(origin, Vector3.new(0, -4 * S, 0), params)
		if not hit then
			return nil
		end
		gripSum += (Config.grip.byMaterial :: any)[hit.Material.Name] or Config.grip.default
		gripCount += 1
		return hit.Position.Y / S
	end
	local front = sample(half)
	local rear = sample(-half)
	return {
		frontY = front,
		rearY = rear,
		grip = if gripCount > 0 then gripSum / gripCount else Config.grip.default,
	}
end

-- Sweeps the body from where it was to where the simulation wants it. Returns the obstacle hit, if any.
function BikeWorld.sweep(fromFrame: CFrame, toFrame: CFrame, params: RaycastParams): RaycastResult?
	local move = (toFrame.Position - fromFrame.Position) * Vector3.new(1, 0, 1)
	if move.Magnitude < 1e-3 then
		return nil
	end
	local look = fromFrame.LookVector * Vector3.new(1, 0, 1)
	local start = CFrame.lookAt(fromFrame.Position, fromFrame.Position + look.Unit)
		* CFrame.new(Config.rig.sweepOffset)
	local hit = workspace:Blockcast(start, Config.rig.sweepSize, move + move.Unit * 0.1, params)
	if hit and hit.Normal.Y < 0.7 then
		return hit
	end
	return nil
end

return BikeWorld
