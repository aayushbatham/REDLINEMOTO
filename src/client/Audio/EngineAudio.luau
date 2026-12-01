--!strict
-- Engine sound for every ridden bike:
--   * idle + on-throttle and off-throttle loops, equal-power crossfaded by rpm and engine load,
--     each pitched by rpm / its recorded rpm
--   * gear-change clicks and the starter (no exhaust pops or bangs; the rev limiter is heard as the
--     engine loops stuttering)
--   * wind at your helmet that builds with road speed
--   * 3D emitter at the silencer, muffled when you wear the helmet in first person
-- Your own bike reads the simulation directly; other riders' bikes read the replicated attributes.

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local BikeConfig = require(ReplicatedStorage.Shared.Config.BikeConfig)
local BikeDynamics = require(ReplicatedStorage.Shared.Bike.BikeDynamics)
local SoundConfig = require(ReplicatedStorage.Shared.Config.SoundConfig)
local Data = require(ReplicatedStorage.Shared.Config.EngineSoundData)
local BikeController = require(script.Parent.Parent.Bike.BikeController)
local Acoustics = require(script.Parent.Acoustics)
local Tunnel = require(script.Parent.Parent.World.Tunnel)
local World = require(ReplicatedStorage.Shared.Config.WorldConfig)

local EngineAudio = {}

local SHOT_VOICES = 4
local CLICK_VOICES = 3
local OPEN_CUTOFF = 20000

type Loop = { player: AudioPlayer, mode: string, rpm: number, band: number, gain: number }

type Sample = {
	rpm: number,
	load: number,
	gear: number,
	crashed: boolean,
	speed: number, -- m/s
	engine: number, -- 0 off, 1 cranking, 2 running
	crank: number,
}

-- a few players taking turns, so one-shots can overlap
type Pool = { players: { AudioPlayer }, next: number }

-- sounds at the rider's own ears: no distance, no helmet filter
type Cockpit = { clicks: Pool, windLow: AudioPlayer?, windHigh: AudioPlayer? }

type Voice = {
	attachment: Attachment,
	emitter: AudioEmitter,
	bus: AudioFader,
	filter: AudioFilter,
	loops: { Loop },
	shots: Pool,
	starter: Pool,
	cockpit: Cockpit?,
	sinceCatch: number,
	last: { [string]: number },
	rpm: number,
	load: number,
	gear: number,
	engine: number,
	crank: number,
	fadeIn: number,
}

local bands: { number } = {}
local voices: { [Model]: Voice } = {}
local exhaust = SoundConfig.defaultExhaust
local rng = Random.new()
local isFirstPerson: () -> boolean = function()
	return false
end

local function wire(source: Instance, target: Instance, parent: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = parent
end

local function getOutput(): AudioDeviceOutput
	local output = SoundService:FindFirstChildOfClass("AudioDeviceOutput")
	if output then
		return output
	end
	local created = Instance.new("AudioDeviceOutput")
	created.Name = "RedlineOutput"
	created.Parent = SoundService
	return created
end

-- The new audio API needs exactly one listener at the camera. Some experiences get one from the engine
-- (possibly after scripts start), so ours steps aside whenever another exists.
local function ensureListener()
	local camera = workspace.CurrentCamera
	local ours: AudioListener? = nil
	local function reconcile()
		local engine = false
		for _, child in camera:GetChildren() do
			if child:IsA("AudioListener") and child ~= ours then
				engine = true
			end
		end
		if engine then
			if ours then
				local old = ours
				ours = nil
				old:Destroy()
			end
		elseif not ours then
			local output = getOutput()
			local listener = Instance.new("AudioListener")
			listener.Name = "RedlineListener"
			ours = listener
			wire(listener, output, listener)
			listener.Parent = camera
		end
	end
	local function changed(child: Instance)
		if child:IsA("AudioListener") then
			task.defer(reconcile)
		end
	end
	camera.ChildAdded:Connect(changed)
	camera.ChildRemoved:Connect(changed)
	reconcile()
end

local function player(asset: string, parent: Instance): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Asset = asset
	p.Volume = 0
	p.Parent = parent
	return p
end

local function createPool(asset: string, size: number, target: Instance, parent: Instance): Pool
	local players = {}
	for _ = 1, size do
		local p = player(asset, parent)
		wire(p, target, p)
		table.insert(players, p)
	end
	return { players = players, next = 1 }
end

local function playLooped(loops: { AudioPlayer })
	task.spawn(function()
		ContentProvider:PreloadAsync(loops :: { any })
		for _, p in loops do
			if p.Parent then
				p:Play()
			end
		end
	end)
end

local function createCockpit(parent: Instance): Cockpit
	local fader = Instance.new("AudioFader")
	fader.Name = "Cockpit"
	fader.Parent = parent
	Acoustics.insert(fader, getOutput(), fader)
	local cockpit: Cockpit = {
		clicks = createPool(SoundConfig.shotsAsset, CLICK_VOICES, fader, fader), windLow = nil, windHigh = nil,
	}
	local wind = (Data :: any).wind
	if wind then
		local loops = {}
		for _, entry in { wind.low, wind.high } do
			local p = player(SoundConfig.loopsAsset, fader)
			p.Looping = true
			p.PlaybackRegion = NumberRange.new(entry.start, entry.stop)
			p.LoopRegion = NumberRange.new(entry.loopStart, entry.loopStop)
			p.TimePosition = entry.loopStart
			wire(p, fader, p)
			table.insert(loops, p)
		end
		cockpit.windLow, cockpit.windHigh = loops[1], loops[2]
		playLooped(loops)
	end
	return cockpit
end

local function createVoice(chassis: BasePart): Voice
	local attachment = Instance.new("Attachment")
	attachment.Name = "RedlineExhaustAudio"
	attachment.Position = SoundConfig.exhaustPosition - BikeConfig.rig.chassisOffset
	attachment.Parent = chassis

	local emitter = Instance.new("AudioEmitter")
	emitter:SetDistanceAttenuation(SoundConfig.rolloff)
	emitter.Parent = attachment
	local filter = Instance.new("AudioFilter")
	filter.FilterType = Enum.AudioFilterType.Lowpass12dB
	filter.Frequency = OPEN_CUTOFF
	filter.Parent = attachment
	local bus = Instance.new("AudioFader")
	bus.Volume = 0
	bus.Parent = attachment
	Acoustics.insert(bus, filter, filter)
	wire(filter, emitter, emitter)

	local loops: { Loop } = {}
	for _, entry in Data.loops do
		local p = player(SoundConfig.loopsAsset, attachment)
		p.Looping = true
		p.PlaybackRegion = NumberRange.new(entry.start, entry.stop)
		p.LoopRegion = NumberRange.new(entry.loopStart, entry.loopStop)
		p.TimePosition = entry.loopStart
		wire(p, bus, p)
		local nominal = math.floor(entry.rpm / 100 + 0.5) * 100
		table.insert(loops, {
			player = p, mode = entry.mode, rpm = entry.rpm, band = table.find(bands, nominal) or 1, gain = 0,
		})
	end
	local shots = createPool(SoundConfig.shotsAsset, SHOT_VOICES, bus, attachment)
	local engineLoops = {}
	for _, loop in loops do
		table.insert(engineLoops, loop.player)
	end
	playLooped(engineLoops)
	local starter = createPool(SoundConfig.starter.asset, 3, bus, attachment)
	task.spawn(function()
		ContentProvider:PreloadAsync(starter.players :: { any })
	end)

	return {
		attachment = attachment, emitter = emitter, bus = bus, filter = filter, loops = loops, shots = shots,
		starter = starter, sinceCatch = math.huge,
		cockpit = nil, last = {}, rpm = BikeConfig.spec.engine.idleRpm, load = 0, gear = 1,
		engine = -1, crank = 0, fadeIn = 0,
	}
end

local function destroyVoice(model: Model)
	local voice = voices[model]
	if voice then
		voices[model] = nil
		voice.attachment:Destroy()
	end
end

local function playShot(voice: Voice, kind: string, volume: number, speed: number, pool: Pool?)
	local clips = (Data.shots :: any)[kind] :: { NumberRange }?
	if not clips then
		return -- clip table older than this script
	end
	local index = rng:NextInteger(1, #clips)
	if index == voice.last[kind] then
		index = index % #clips + 1 -- never the same clip twice in a row
	end
	voice.last[kind] = index
	local from = pool or voice.shots
	local p = from.players[from.next]
	from.next = from.next % #from.players + 1
	p:Stop()
	p.PlaybackRegion = clips[index]
	p.TimePosition = clips[index].Min
	p.PlaybackSpeed = speed
	p.Volume = volume
	p:Play()
end

local function gearChanged(voice: Voice, from: number, to: number)
	-- your own gearbox is heard directly; other riders' clicks come from their bike
	local pool = if voice.cockpit then voice.cockpit.clicks else nil
	local neutral = from == 0 or to == 0
	local kind = if (Data.shots :: any).click then "click" -- older clip tables only have clunks
		elseif neutral then "neutral"
		else "clunk"
	playShot(voice, kind, SoundConfig.volume.click, if neutral then 0.9 else rng:NextNumber(0.96, 1.05), pool)
end

local function playStarter(voice: Voice, region: NumberRange, speed: number)
	local pool = voice.starter
	local p = pool.players[pool.next]
	pool.next = pool.next % #pool.players + 1
	p:Stop()
	p.PlaybackRegion = region
	p.TimePosition = region.Min
	p.PlaybackSpeed = speed
	p.Volume = SoundConfig.starter.volume
	p:Play()
end

local function updateWind(cockpit: Cockpit, speed: number, inHelmet: boolean, fade: number)
	local wind = SoundConfig.wind
	local low, high = cockpit.windLow, cockpit.windHigh
	if not (low and high) then
		return
	end
	local kmh = math.abs(speed) * 3.6
	local mix = if inHelmet then wind.helmet else wind.open
	local function strength(from: number, curve: number): number
		return math.clamp((kmh - from) / (wind.full - from), 0, 1) ^ curve
	end
	low.Volume = strength(wind.lowFrom, 1.25) * wind.low * mix.low * fade
	high.Volume = strength(wind.highFrom, 1.5) * wind.high * mix.high * fade
	local rate = 0.85 + 0.35 * math.clamp(kmh / wind.full, 0, 1)
	low.PlaybackSpeed, high.PlaybackSpeed = rate, rate
end

local function update(voice: Voice, sample: Sample, own: boolean, dt: number)
	local volume = SoundConfig.volume
	local style = SoundConfig.exhausts[exhaust]
	local engine = BikeConfig.spec.engine

	-- rpm and load, lightly smoothed (remote bikes only update 20 times a second)
	voice.rpm += (sample.rpm - voice.rpm) * math.min(1, dt * (if own then 60 else 18))
	voice.load += (sample.load - voice.load) * math.min(1, dt * (if own then 40 else 18))

	if own and not voice.cockpit then
		voice.cockpit = createCockpit(voice.attachment)
	end

	if voice.engine < 0 then
		voice.gear = sample.gear -- first frame: nothing has changed yet
	end
	if sample.gear ~= voice.gear then
		gearChanged(voice, voice.gear, sample.gear)
		voice.gear = sample.gear
	end

	-- ignition: one starter sound per crank, then the catch
	if sample.crank > 0 and sample.crank ~= voice.crank then
		playStarter(voice, SoundConfig.starter.crank, SoundConfig.starter.crankSpeed)
	end
	if voice.engine == 1 and sample.engine == 2 then
		playStarter(voice, SoundConfig.starter.catch, 1)
		voice.sinceCatch = 0
	end
	voice.sinceCatch += dt
	voice.engine, voice.crank = sample.engine, sample.crank

	-- crossfade the loops: neighbouring rev bands, then throttle open / closed
	local rpm = math.clamp(voice.rpm, bands[1], bands[#bands])
	local low = 1
	while low < #bands - 1 and rpm > bands[low + 1] do
		low += 1
	end
	local t = math.clamp(math.log(rpm / bands[low]) / math.log(bands[low + 1] / bands[low]), 0, 1)
	local lowGain, highGain = math.cos(t * math.pi / 2), math.sin(t * math.pi / 2)
	local onGain, offGain = math.sin(voice.load * math.pi / 2), math.cos(voice.load * math.pi / 2)
	-- silent while cranking (the starter clip plays instead); fades out as a stopped engine spins down
	local running = if sample.engine == 2 then math.clamp(voice.sinceCatch / SoundConfig.starter.engineFadeIn, 0, 1)
		elseif sample.engine == 1 then 0
		else math.clamp(voice.rpm / engine.idleRpm, 0, 1)
	local master = (0.78 + 0.22 * voice.load) * running
	for _, loop in voice.loops do
		local gain = if loop.band == low then lowGain elseif loop.band == low + 1 then highGain else 0
		if loop.mode == "on" then
			gain *= onGain
		elseif loop.mode == "off" then
			gain *= offGain
		end
		gain *= master
		loop.player.Volume = gain
		if gain > 0.001 or loop.gain > 0.001 then
			loop.player.PlaybackSpeed = math.clamp(math.max(voice.rpm, 300) / loop.rpm, 0.2, 3)
		end
		loop.gain = gain
	end

	-- bus: exhaust style, helmet muffling, fade in on mount
	voice.fadeIn = math.min(1, voice.fadeIn + dt * 2.5)
	local cutoff, level = OPEN_CUTOFF, volume.engine * style.volume
	if own then
		local character = Players.LocalPlayer.Character
		local inHelmet = isFirstPerson() and character ~= nil and character:GetAttribute("HelmetWorn") == true
		if inHelmet then
			cutoff, level = SoundConfig.helmetCutoff, level * SoundConfig.helmetVolume
		end
		if voice.cockpit then
			updateWind(voice.cockpit, sample.speed, inHelmet, voice.fadeIn)
		end
	else
		level *= volume.others
	end
	voice.filter.Frequency += (cutoff - voice.filter.Frequency) * math.min(1, dt * 6)
	local enclosed = 1 + World.acoustics.louder * Tunnel.shelter() -- walls throw the noise back
	voice.bus.Volume = level * voice.fadeIn * enclosed
end

local function sampleOf(model: Model): (Sample, boolean)
	local session = BikeController.session()
	if session and session.model == model then
		local s = session.state
		return {
			rpm = s.rpm, load = s.load, gear = s.gear,
			crashed = s.crashed ~= nil, speed = s.speed,
			engine = BikeDynamics.engineCode(s), crank = s.crank,
		}, true
	end
	local function attribute(name: string, default: number): number
		local v = model:GetAttribute(name)
		return if typeof(v) == "number" then v else default
	end
	return {
		rpm = attribute("Rpm", BikeConfig.spec.engine.idleRpm),
		load = attribute("Load", 0),
		gear = attribute("Gear", 1),
		crashed = model:GetAttribute("Crashed") == true,
		speed = attribute("Speed", 0),
		engine = attribute("Engine", 0),
		crank = attribute("Crank", 0),
	}, false
end

local function step(dt: number)
	local camera = workspace.CurrentCamera.CFrame.Position
	local seen: { [Model]: boolean } = {}
	for _, model in CollectionService:GetTagged(BikeConfig.tag) do
		if not model:IsA("Model") then
			continue
		end
		local chassis = model:FindFirstChild("Chassis")
		if not (chassis and chassis:IsA("BasePart")) or model:GetAttribute("RiderUserId") == nil
			or (chassis.Position - camera).Magnitude > SoundConfig.cullDistance then
			continue
		end
		seen[model] = true
		local voice = voices[model]
		if not voice then
			voice = createVoice(chassis)
			voices[model] = voice
		end
		local sample, own = sampleOf(model)
		update(voice :: Voice, sample, own, dt)
	end
	for model in voices do
		if not seen[model] then
			destroyVoice(model) -- engine off: nobody riding, or out of earshot
		end
	end
end

function EngineAudio.exhaustName(): string
	return SoundConfig.exhausts[exhaust].name
end

function EngineAudio.cycleExhaust()
	exhaust = exhaust % #SoundConfig.exhausts + 1
end

function EngineAudio.start(firstPerson: () -> boolean)
	isFirstPerson = firstPerson
	if SoundConfig.loopsAsset == "" or SoundConfig.shotsAsset == "" then
		warn("[EngineAudio] no audio assets configured in SoundConfig; engine sound is off")
		return
	end
	for _, entry in Data.loops do
		if entry.mode ~= "off" then
			table.insert(bands, math.floor(entry.rpm / 100 + 0.5) * 100)
		end
	end
	table.sort(bands)
	ensureListener()
	RunService.Heartbeat:Connect(step)
end

return EngineAudio
