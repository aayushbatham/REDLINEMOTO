--!strict
-- Things that rush past: marker posts and guard rails at the road edge, verges, trees and sign gantries
-- beside the temporary test track. Only the grass is solid; the rest is visual. Exists only on this client,
-- and only around the camera: pieces left behind are moved to the front.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config.GraphicsConfig)
local World = require(ReplicatedStorage.Shared.Config.WorldConfig)
local Weather = require(script.Parent.Parent.Weather.Weather)

local Roadside = {}

local BUILD_PER_FRAME = 24

type Kind = {
	spacing: number,
	build: () -> Model,
	place: (model: Model, x: number, index: number) -> (),
	open: boolean, -- only outside the tunnel
	live: { [number]: Model },
	free: { Model },
}

local function part(parent: Instance, name: string, size: Vector3, colour: Color3, material: Enum.Material,
	shadow: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = colour
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = shadow == true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function kinds(): { Kind }
	local cfg = Config.roadside
	assert(cfg)
	local sides = { { z = cfg.leftZ, out = -1 }, { z = cfg.rightZ, out = 1 } }
	local list: { Kind } = {}
	local function add(spacing: number, build: () -> Model, place: (Model, number, number) -> (), open: boolean?)
		table.insert(list, { spacing = spacing, build = build, place = place, open = open ~= false, live = {},
			free = {} })
	end

	-- street lamp: pole outside the rail, arm and head reaching over the road, alternating sides
	local street = World.streetLights
	add(street.spacing, function()
		local model = Instance.new("Model")
		model.Name = "StreetLamp"
		local steel = Color3.fromRGB(108, 112, 118)
		part(model, "Pole", Vector3.new(0.7, street.height, 0.7), steel, Enum.Material.Metal, true)
		part(model, "Arm", Vector3.new(0.4, 0.4, street.reach + 3), steel, Enum.Material.Metal)
		part(model, "Head", Vector3.new(2.4, 0.7, 1.5), steel, Enum.Material.Metal)
		local glass = part(model, "Glass", Vector3.new(1.9, 0.15, 1.1), Color3.fromRGB(190, 190, 180),
			Enum.Material.Glass)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Angle = 140
		light.Range = street.range
		light.Color = Color3.fromRGB(255, 208, 140)
		light.Enabled = false
		light.Parent = glass
		return model
	end, function(model, x, index)
		local side = sides[index % 2 + 1]
		local foot = side.z + side.out * 3
		local head = side.z - side.out * street.reach
		local function set(name: string, position: Vector3)
			(model:FindFirstChild(name) :: Part).Position = position
		end
		set("Pole", Vector3.new(x, street.height / 2, foot))
		set("Arm", Vector3.new(x, street.height - 0.2, (foot + head) / 2))
		set("Head", Vector3.new(x, street.height - 0.2, head))
		set("Glass", Vector3.new(x, street.height - 0.62, head))
	end)

	-- delineator post and one length of guard rail on each side
	add(cfg.postSpacing, function()
		local model = Instance.new("Model")
		model.Name = "Barrier"
		for i = 1, 2 do
			part(model, "Post" .. i, Vector3.new(0.45, 3.4, 0.45), Color3.fromRGB(225, 225, 222),
				Enum.Material.SmoothPlastic, true)
			part(model, "Reflector" .. i, Vector3.new(0.2, 0.55, 0.52),
				if i == 1 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(255, 140, 30), Enum.Material.Neon)
			part(model, "Rail" .. i, Vector3.new(cfg.postSpacing, 0.85, 0.2), Color3.fromRGB(150, 155, 160),
				Enum.Material.Metal, true)
		end
		return model
	end, function(model, x)
		for i, side in sides do
			local z = side.z
			local function set(name: string, offset: Vector3)
				(model:FindFirstChild(name .. i) :: Part).Position = offset
			end
			set("Post", Vector3.new(x, 1.7, z))
			set("Reflector", Vector3.new(x - 0.22, 2.8, z - side.out * 0.02))
			set("Rail", Vector3.new(x + cfg.postSpacing / 2, 1.55, z + side.out * 0.5))
		end
	end)

	-- grass either side, so there is ground rushing past beyond the rail
	add(cfg.vergeLength, function()
		local model = Instance.new("Model")
		model.Name = "Verge"
		for i = 1, 2 do
			local grass = part(model, "Grass" .. i, Vector3.new(cfg.vergeLength, 1, 240), Color3.fromRGB(74, 94, 52),
				Enum.Material.Grass)
			grass.CanCollide = true -- solid ground (slippery for the bike), so running wide doesn't fall out of
			grass.CanQuery = true -- the world
		end
		return model
	end, function(model, x)
		for i, side in sides do
			(model:FindFirstChild("Grass" .. i) :: Part).Position =
				Vector3.new(x + cfg.vergeLength / 2, -0.65, side.z + side.out * 120.5)
		end
	end, false)

	add(cfg.treeSpacing, function()
		local model = Instance.new("Model")
		model.Name = "Trees"
		for i = 1, 2 do
			local trunk = part(model, "Trunk" .. i, Vector3.new(8, 1.4, 1.4), Color3.fromRGB(86, 64, 46),
				Enum.Material.Wood, true)
			trunk.Shape = Enum.PartType.Cylinder
			for _, name in { "Crown", "Top" } do
				local ball = part(model, name .. i, Vector3.one * 8, Color3.fromRGB(52, 82, 40),
					Enum.Material.Grass, true)
				ball.Shape = Enum.PartType.Ball
			end
		end
		return model
	end, function(model, x, index)
		local rng = Random.new(index * 7919) -- the same tree always returns to the same place
		for i, side in sides do
			local position = Vector3.new(x + rng:NextNumber(-12, 12), 0,
				side.z + side.out * rng:NextNumber(9, 62))
			local scale = rng:NextNumber(0.75, 1.6)
			local shade = rng:NextNumber(-0.06, 0.06)
			local colour = Color3.fromHSV(0.27 + shade * 0.4, 0.5, 0.31 + shade)
			local trunk = model:FindFirstChild("Trunk" .. i) :: Part
			local crown = model:FindFirstChild("Crown" .. i) :: Part
			local top = model:FindFirstChild("Top" .. i) :: Part
			trunk.Size = Vector3.new(8 * scale, 1.4 * scale, 1.4 * scale)
			trunk.CFrame = CFrame.new(position + Vector3.new(0, 4 * scale, 0)) * CFrame.Angles(0, 0, math.pi / 2)
			crown.Size = Vector3.one * 9.5 * scale
			crown.Position = position + Vector3.new(0, 10 * scale, 0)
			crown.Color = colour
			top.Size = Vector3.one * 6.5 * scale
			top.Position = position + Vector3.new(rng:NextNumber(-1.5, 1.5), 14.5 * scale, rng:NextNumber(-1.5, 1.5))
			top.Color = colour
		end
	end)

	-- overhead sign gantry
	add(cfg.gantrySpacing, function()
		local model = Instance.new("Model")
		model.Name = "Gantry"
		local steel = Color3.fromRGB(122, 126, 132)
		part(model, "Left", Vector3.new(1, 24, 1), steel, Enum.Material.Metal, true)
		part(model, "Right", Vector3.new(1, 24, 1), steel, Enum.Material.Metal, true)
		part(model, "Beam", Vector3.new(1, 1.4, cfg.rightZ - cfg.leftZ + 4), steel, Enum.Material.Metal, true)
		part(model, "Sign", Vector3.new(0.3, 6, 18), Color3.fromRGB(24, 74, 160), Enum.Material.SmoothPlastic, true)
		return model
	end, function(model, x)
		local middle = (cfg.leftZ + cfg.rightZ) / 2
		local function set(name: string, position: Vector3)
			(model:FindFirstChild(name) :: Part).Position = position
		end
		set("Left", Vector3.new(x, 12, cfg.leftZ - 1.5))
		set("Right", Vector3.new(x, 12, cfg.rightZ + 1.5))
		set("Beam", Vector3.new(x, 23, middle))
		set("Sign", Vector3.new(x - 0.7, 20.5, middle))
	end)

	return list
end

-- whether a piece starting at x (reaching `length` further) would stand in or beside the tunnel
local function inTunnel(x: number, length: number): boolean
	local tunnel = World.tunnel
	return x + length > tunnel.fromX - 12 and x < tunnel.toX + 12
end

-- street lamps come on when it gets dark
local function switchLamps(lamps: Kind)
	local look = Weather.look()
	local dark = math.clamp(math.max(Weather.night(), ((look.dim or 0) - 0.4) * 1.6), 0, 1)
	for _, model in lamps.live do
		local glass = model:FindFirstChild("Glass") :: Part
		local light = glass:FindFirstChildOfClass("SpotLight") :: SpotLight
		local on = dark > 0.18
		light.Enabled = on
		light.Brightness = World.streetLights.brightness * dark
		glass.Material = if on then Enum.Material.Neon else Enum.Material.Glass
		glass.Color = if on then Color3.fromRGB(255, 214, 150) else Color3.fromRGB(190, 190, 180)
	end
end

function Roadside.start()
	local cfg = Config.roadside
	if not cfg then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "RedlineRoadside"
	folder.Parent = workspace
	local list = kinds()
	local lamps = list[1] -- street lamps are the first kind added

	RunService.Heartbeat:Connect(function()
		local x = workspace.CurrentCamera.CFrame.Position.X
		local budget = BUILD_PER_FRAME
		for _, kind in list do
			local first = math.ceil((math.max(cfg.fromX, x - cfg.behind) - cfg.fromX) / kind.spacing)
			local last = math.floor((math.min(cfg.toX, x + cfg.ahead) - cfg.fromX) / kind.spacing)
			for index, model in kind.live do
				if index < first or index > last then
					kind.live[index] = nil
					model.Parent = nil
					table.insert(kind.free, model)
				end
			end
			for index = first, last do
				if budget <= 0 then
					break
				end
				local at = cfg.fromX + index * kind.spacing
				-- trees keep a wider berth: they would poke into the hill
				if kind.open and inTunnel(at - 14, math.max(kind.spacing, 28)) then
					continue
				end
				if not kind.live[index] then
					local model = table.remove(kind.free) or kind.build()
					kind.place(model, at, index)
					model.Parent = folder
					kind.live[index] = model
					budget -= 1
				end
			end
		end
		switchLamps(lamps)
	end)
end

return Roadside
