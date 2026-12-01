--!strict
-- Applies the lighting, sky and post effects from GraphicsConfig on this client.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)

local Scenery = {}

local function apply(instance: Instance, properties: { [string]: any })
	for name, value in properties do
		(instance :: any)[name] = value
	end
end

-- reuse the effect the place already has, so there is only ever one of each
local function effect(parent: Instance, class: string, name: string?): Instance
	local found = if name then parent:FindFirstChild(name) else parent:FindFirstChildOfClass(class)
	if found then
		return found
	end
	local created = Instance.new(class :: any) :: Instance
	created.Name = name or class
	created.Parent = parent
	return created
end

-- dress the template baseplate (appearance only, on this client; the place is not changed)
local function dressGround()
	local ground = Config.ground
	if not ground then
		return
	end
	local part = workspace:WaitForChild(ground.name, 10)
	if not (part and part:IsA("BasePart")) then
		return
	end
	part.Material = ground.material
	part.Color = ground.color
	for _, child in part:GetChildren() do
		if child:IsA("Texture") then
			child.Transparency = 1 -- the grid overlay
		end
	end
end

function Scenery.start()
	task.spawn(dressGround)
	apply(Lighting, Config.lighting)
	apply(effect(Lighting, "Atmosphere"), Config.atmosphere)
	apply(effect(Lighting, "BloomEffect"), Config.bloom)
	apply(effect(Lighting, "SunRaysEffect"), Config.sunRays)
	apply(effect(Lighting, "ColorCorrectionEffect", "RedlineGrade"), Config.grade)
	apply(effect(workspace.Terrain, "Clouds"), Config.clouds)
end

return Scenery
