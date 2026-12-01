--!strict
-- Pure motorcycle dynamics: no Instances, SI units, so it can be unit tested headless.
-- Sprung mass (heave + pitch) on two spring/dampers, engine/clutch/gearbox, friction-circle tyres with
-- load transfer, ABS / traction control, lean-driven cornering with counter-steer, and crashes.
--
-- Heading convention (matches CFrame.Angles(0, yaw, 0)): forward = (-sin yaw, 0, -cos yaw).
-- lean > 0 = leaning right, steer > 0 = bars turned right, pitch > 0 = nose up.

local BikeDynamics = {}

local G = 9.81
local SUBSTEP = 1 / 240
local LIMIT_PERIOD = 0.055 -- s per rev-limiter cut cycle (about 18 Hz)
local LIMIT_DROP = 450 -- rpm the engine falls during a cut
local BLIP_TIME = 0.2 -- s of rev-matching throttle blip on a downshift
local BLIP_RPM = 1100
local QUICKSHIFT_CUT = 0.08 -- s of ignition cut you hear on an upshift
local MANUAL_HOLD = 5 -- s

export type Input = {
	throttle: number, -- 0..1
	brake: number, -- 0..1 (front biased, both wheels)
	rearBrake: number, -- 0..1
	steer: number, -- -1 (left) .. 1 (right)
	shiftUp: boolean, -- edge
	shiftDown: boolean, -- edge
	tuck: boolean?, -- held
	paddle: boolean, -- edge: brake pressed while stopped, walk the bike backwards while held
}

export type Ground = {
	frontY: number?, -- ground height under each wheel (m); nil = nothing there
	rearY: number?,
	grip: number,
}

export type State = {
	x: number,
	y: number,
	z: number,
	yaw: number,
	yawRate: number,
	speed: number,
	vy: number,
	pitch: number,
	pitchRate: number,
	lean: number,
	leanRate: number,
	steer: number,
	gear: number, -- 0 = neutral
	rpm: number,
	shiftTimer: number,
	sinceShift: number,
	auto: boolean,
	assists: boolean,
	compF: number,
	compR: number,
	loadF: number,
	loadR: number,
	groundF: number?,
	groundR: number?,
	wheelAngleF: number,
	wheelAngleR: number,
	accel: number,
	slipTimer: number,
	lockTimer: number,
	rearSlip: boolean,
	frontLock: boolean,
	airborne: boolean,
	paddling: boolean,
	crashed: string?,
	fallDir: number,
	-- engine signals for audio and instruments
	throttle: number, -- rider's throttle
	load: number, -- 0..1, what the engine is actually doing (cuts and blips included)
	limiting: boolean,
	limitTimer: number,
	limitCount: number, -- increases once per rev-limiter cut
	blipTimer: number,
	engine: string, -- "off", "cranking" or "running"
	crankTimer: number,
	cranksNeeded: number,
	crank: number, -- which crank the starter is on (1..cranksNeeded), 0 when not cranking
	flareTimer: number,
	manualHold: number, -- s the automatic box leaves your own gear choice alone
	tuck: number, -- 0 sitting up .. 1 ducked
	wheelie: number, -- rad the front wheel is up, about the rear tyre
	wheelieRate: number,
	throttleSlow: number,
	kickTimer: number,
}

local function clamp(x: number, a: number, b: number): number
	return math.max(a, math.min(b, x))
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(t: number): number
	t = clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function approach(current: number, target: number, maxDelta: number): number
	return current + clamp(target - current, -maxDelta, maxDelta)
end

function BikeDynamics.torqueAt(spec: any, rpm: number): number
	local curve = spec.engine.torqueCurve
	if rpm <= curve[1][1] then
		return curve[1][2]
	end
	for i = 2, #curve do
		if rpm <= curve[i][1] then
			local a, b = curve[i - 1], curve[i]
			return lerp(a[2], b[2], (rpm - a[1]) / (b[1] - a[1]))
		end
	end
	return curve[#curve][2]
end

function BikeDynamics.ratio(spec: any, gear: number): number
	local box = spec.gearbox
	return box.primary * box.ratios[gear] * box.final
end

-- Engine rpm implied by road speed with the clutch fully engaged.
function BikeDynamics.wheelRpm(spec: any, gear: number, speed: number): number
	if gear < 1 then
		return 0
	end
	return math.abs(speed) / spec.rearWheelRadius * BikeDynamics.ratio(spec, gear) * 60 / (2 * math.pi)
end

function BikeDynamics.staticSag(spec: any): (number, number)
	local half = spec.mass * G / 2
	return half / spec.suspension.frontStiffness, half / spec.suspension.rearStiffness
end

function BikeDynamics.newState(spec: any, x: number, y: number, z: number, yaw: number): State
	local sagF, sagR = BikeDynamics.staticSag(spec)
	return {
		x = x, y = y, z = z, yaw = yaw, yawRate = 0, speed = 0, vy = 0,
		pitch = 0, pitchRate = 0, lean = 0, leanRate = 0, steer = 0,
		gear = 1, rpm = spec.engine.idleRpm, shiftTimer = 0, sinceShift = 1,
		auto = true, assists = true,
		compF = sagF, compR = sagR, loadF = spec.mass * G / 2, loadR = spec.mass * G / 2,
		groundF = y, groundR = y, wheelAngleF = 0, wheelAngleR = 0, accel = 0,
		slipTimer = 0, lockTimer = 0, rearSlip = false, frontLock = false, airborne = false,
		paddling = false, crashed = nil, fallDir = 1,
		throttle = 0, load = 0, limiting = false, limitTimer = 0, limitCount = 0, blipTimer = 0,
		engine = "running", crankTimer = 0, cranksNeeded = 0, crank = 0, flareTimer = 0, manualHold = 0, tuck = 0,
		wheelie = 0, wheelieRate = 0, throttleSlow = 0, kickTimer = 0,
	}
end

-- How many cranks this start takes: `roll` is a random number in [0, 1).
function BikeDynamics.pickCranks(weights: { number }, roll: number): number
	local total = 0
	for _, w in weights do
		total += w
	end
	local at = roll * total
	for i, w in weights do
		at -= w
		if at < 0 then
			return i
		end
	end
	return #weights
end

function BikeDynamics.startEngine(s: State, cranks: number)
	if s.engine ~= "off" or s.crashed then
		return
	end
	s.engine = "cranking"
	s.crankTimer = 0
	s.cranksNeeded = math.max(1, math.floor(cranks))
	s.crank = 1
end

function BikeDynamics.stopEngine(s: State)
	s.engine = "off"
	s.crank, s.cranksNeeded, s.crankTimer, s.flareTimer = 0, 0, 0, 0
	s.limitTimer, s.blipTimer = 0, 0
end

-- engine state as a number for replication: 0 off, 1 cranking, 2 running
function BikeDynamics.engineCode(s: State): number
	return if s.engine == "running" then 2 elseif s.engine == "cranking" then 1 else 0
end

function BikeDynamics.crash(s: State, reason: string)
	if s.crashed then
		return
	end
	s.crashed = reason
	s.fallDir = if math.abs(s.lean) > 0.05 then math.sign(s.lean) else -1
	s.paddling = false
end

local function shift(s: State, spec: any, direction: number)
	local box = spec.gearbox
	if s.shiftTimer > 0 then
		return
	end
	local target = s.gear + direction
	if target < 0 or target > #box.ratios then
		return
	end
	if target == 0 and math.abs(s.speed) > 3 then
		return -- no neutral on the move
	end
	-- a downshift is never refused: the slipper clutch takes care of a gear that is too low for the speed
	if direction < 0 and target >= 1 and math.abs(s.speed) > 5 then
		s.blipTimer = BLIP_TIME
	end
	s.gear = target
	s.shiftTimer = box.shiftTime
	s.sinceShift = 0
end

local function autoShift(s: State, spec: any, input: Input)
	if s.gear == 0 then
		if input.throttle > 0.05 then
			shift(s, spec, 1)
		end
		return
	end
	if math.abs(s.speed) < 1 and s.gear > 1 then
		s.gear = 1
		return
	end
	if s.sinceShift < 0.35 then
		return
	end
	local eng = spec.engine
	local top = #spec.gearbox.ratios
	local rpm = BikeDynamics.wheelRpm(spec, s.gear, s.speed)
	if s.manualHold > 0 then
		-- you chose this gear: only shift to stop the engine hitting the limiter or stalling
		if rpm > eng.redlineRpm - 200 and input.throttle > 0.05 and s.gear < top then
			shift(s, spec, 1)
		elseif s.gear > 1 and rpm < 2200 then
			shift(s, spec, -1)
		end
		return
	end
	local upAt = lerp(6500, 11800, input.throttle)
	local downAt = lerp(5500, 6500, input.throttle) -- closed throttle: change down early for engine braking
	-- shut or closing the throttle holds the gear (engine braking) instead of changing up
	local closing = input.throttle < s.throttle - 0.002 -- s.throttle is last frame's
	local powering = (input.throttle > 0.15 and not closing) or rpm > eng.redlineRpm - 300
	if rpm > upAt and powering and s.gear < top and not s.rearSlip then
		shift(s, spec, 1)
	elseif s.gear > 1 and rpm < downAt
		and BikeDynamics.wheelRpm(spec, s.gear - 1, s.speed) < math.max(upAt * 0.9, 7500) then
		shift(s, spec, -1)
	end
end

local function substep(s: State, spec: any, input: Input, gf: number?, gr: number?, rateF: number, rateR: number,
	grip: number, h: number)
	local sus = spec.suspension
	local L = spec.wheelbase
	local half = L / 2
	local sagF, sagR = BikeDynamics.staticSag(spec)
	local crashed = s.crashed ~= nil

	-- Suspension ------------------------------------------------------------------------------------
	local sinP, cosP = math.sin(s.pitch), math.cos(s.pitch)
	local function wheel(ground: number?, groundRate: number, offset: number, sag: number, k: number, c: number,
		travel: number): (number, number)
		if ground == nil then
			return 0, 0
		end
		local point = s.y + sinP * offset
		local pointRate = s.vy + cosP * s.pitchRate * offset
		local comp = sag + (ground - point)
		if comp <= 0 then
			return 0, 0
		end
		local force = k * comp + c * (groundRate - pointRate)
		if comp > travel then
			force += sus.bumpStiffness * (comp - travel)
		end
		return clamp(force, 0, spec.mass * G * 6), comp
	end
	local Ff, compF = wheel(gf, rateF, half, sagF, sus.frontStiffness, sus.frontDamping, sus.frontTravel)
	local Fr, compR = wheel(gr, rateR, -half, sagR, sus.rearStiffness, sus.rearDamping, sus.rearTravel)
	s.compF = clamp(compF, 0, sus.frontTravel * 1.1)
	s.compR = clamp(compR, 0, sus.rearTravel * 1.1)
	s.loadF, s.loadR = Ff, Fr
	s.airborne = Ff <= 0 and Fr <= 0
	local roadPitch = if gf and gr then math.atan2(gf - gr, L) else 0

	local v = s.speed
	local vAbs = math.abs(v)

	-- Engine, clutch, gearbox ------------------------------------------------------------------------
	local eng = spec.engine
	local starter = eng.starter
	if crashed and s.engine ~= "off" then
		BikeDynamics.stopEngine(s) -- the tip-over sensor cuts the engine
	end
	if s.engine == "cranking" then
		s.crankTimer += h
		if s.crankTimer >= s.cranksNeeded * starter.crankPeriod then
			s.engine, s.crank, s.flareTimer = "running", 0, starter.flareTime
		else
			s.crank = math.floor(s.crankTimer / starter.crankPeriod) + 1
		end
	end
	s.flareTimer = math.max(0, s.flareTimer - h)
	local flare = starter.flareRpm * s.flareTimer / starter.flareTime
	local running = s.engine == "running"
	local throttle = if crashed or not running then 0 else input.throttle
	local drive = 0
	local effMass = spec.mass + 12 -- plus wheel inertia
	-- rev limiter: while the revs sit at the limit, ignition is cut and restored in a fast cycle
	s.limitTimer = math.max(0, s.limitTimer - h)
	local function limiterCut(revs: number): boolean
		if throttle > 0.3 and revs >= eng.limiterRpm - 60 and s.limitTimer <= 0 then
			s.limitTimer = LIMIT_PERIOD
			s.limitCount += 1
		end
		return s.limitTimer > LIMIT_PERIOD / 2
	end
	if s.engine == "cranking" then
		-- the starter drags the engine round, slowing on each compression
		local wobble = math.sin(s.crankTimer / starter.crankPeriod * 4 * math.pi)
		s.rpm = approach(s.rpm, starter.crankRpm * (1 + 0.3 * wobble), 6000 * h)
	elseif not running and not crashed then
		s.rpm = approach(s.rpm, 0, 3500 * h)
	elseif s.gear == 0 or crashed then
		local cut = not crashed and limiterCut(s.rpm)
		local target = if crashed then 0
			elseif cut then eng.limiterRpm - LIMIT_DROP - 100
			else math.max(eng.idleRpm + throttle * (eng.limiterRpm - eng.idleRpm), eng.idleRpm + flare)
		local rate = if cut then 17000 elseif s.limitTimer > 0 then 15000
			elseif target > s.rpm then 9000 else 6000
		s.rpm = approach(s.rpm, target, rate * h)
	else
		local ratio = BikeDynamics.ratio(spec, s.gear)
		local wheelRpm = BikeDynamics.wheelRpm(spec, s.gear, v)
		local engage = math.max(eng.idleRpm + throttle * (eng.launchRpm - eng.idleRpm), eng.idleRpm + flare)
		local slipping = wheelRpm < engage
		-- in too low a gear the slipper clutch lets the engine run slower than the wheel would drive it
		local targetRpm = if slipping then engage else math.min(wheelRpm, eng.limiterRpm + eng.overRevRpm)
		local cut = not slipping and limiterCut(wheelRpm)
		if cut then
			targetRpm = wheelRpm - LIMIT_DROP
		end
		if s.blipTimer > 0 then
			targetRpm = math.min(targetRpm + BLIP_RPM * math.sin(math.pi * (1 - s.blipTimer / BLIP_TIME)),
				eng.limiterRpm + eng.overRevRpm)
		end
		s.rpm += (targetRpm - s.rpm) * math.min(1, (if cut then 90 elseif slipping then 10 else 30) * h)
		local torque = 0
		if s.shiftTimer <= 0 then
			if slipping then
				torque = BikeDynamics.torqueAt(spec, s.rpm) * throttle
			else
				effMass += eng.inertia * (ratio / spec.rearWheelRadius) ^ 2
				-- engine braking: grows with revs, felt as soon as the throttle shuts
				local revs = clamp(s.rpm / eng.redlineRpm, 0, 1.1)
				local engineBrake = eng.brakingTorque * (eng.brakingFloor + (1 - eng.brakingFloor) * revs)
				-- it fades out over the first part of the twist grip, so light throttle still cruises
				local shut = clamp(1 - throttle / eng.brakingFadeThrottle, 0, 1)
				torque = BikeDynamics.torqueAt(spec, s.rpm) * throttle - engineBrake * shut
				if wheelRpm > eng.limiterRpm * 1.03 then
					torque = -eng.slipperTorque
				elseif cut or wheelRpm >= eng.limiterRpm then
					torque = math.min(torque, -engineBrake)
				end
			end
		end
		drive = torque * ratio * spec.gearbox.efficiency / spec.rearWheelRadius
		if v <= 0.05 and drive < 0 then
			drive = 0
		end
	end

	s.throttle = throttle
	s.limiting = s.limitTimer > 0
	if crashed or not running or s.limitTimer > LIMIT_PERIOD / 2 then
		s.load = 0
	elseif s.blipTimer > 0 then
		s.load = 0.75
	elseif s.shiftTimer > spec.gearbox.shiftTime - QUICKSHIFT_CUT then
		s.load = 0
	else
		s.load = throttle
	end

	-- Tyres: friction circle, traction control, ABS --------------------------------------------------
	local latAccel = vAbs * math.abs(s.yawRate)
	local totalLoad = math.max(Ff + Fr, 1)
	local function available(load: number): number
		local lateral = spec.mass * latAccel * load / totalLoad
		return math.sqrt(math.max((grip * load) ^ 2 - lateral ^ 2, (grip * load * 0.15) ^ 2))
	end

	s.rearSlip = false
	if drive > 0 then
		local limit = available(Fr)
		if s.assists then
			-- anti-wheelie as well as traction control
			local wheelie = spec.mass * G * half / spec.cgHeight * 0.85
			drive = math.min(drive, limit * 0.97, wheelie)
		elseif drive > limit then
			s.rearSlip = true
			drive = limit * 0.8
		end
	elseif drive < 0 then
		drive = -math.min(-drive, available(Fr) * 0.8)
	end

	local weight = spec.mass * G
	local frontDemand = if crashed then 0 else input.brake * spec.brakes.frontForce * weight
	local rearDemand = if crashed then 0
		else math.max(input.brake * spec.brakes.rearWithFront, input.rearBrake * spec.brakes.rearOnly) * weight
	if s.paddling then
		frontDemand, rearDemand = 0, 0
	end
	s.frontLock = false
	local frontBrake, rearBrake = 0, 0
	if frontDemand > 0 then
		local limit = available(Ff)
		if s.assists then
			-- ABS plus a stoppie limit so the rear wheel stays on the ground
			frontBrake = math.min(frontDemand, limit * 0.97, weight * half / spec.cgHeight * 0.84)
		elseif frontDemand > limit then
			s.frontLock = true
			frontBrake = limit * 0.75
		else
			frontBrake = frontDemand
		end
	end
	if rearDemand > 0 then
		local limit = available(Fr)
		rearBrake = if rearDemand > limit then limit * (if s.assists then 0.95 else 0.75) else rearDemand
	end

	-- Wheelie ----------------------------------------------------------------------------------------
	local w = spec.wheelie
	s.throttleSlow += (throttle - s.throttleSlow) * math.min(1, h / w.punchTime)
	s.kickTimer = math.max(0, s.kickTimer - h)
	local kmh = vAbs * 3.6
	if not crashed and s.kickTimer <= 0 and throttle - s.throttleSlow > w.punch and (s.gear == 1 or s.gear == 2)
		and s.rpm >= w.minRpm and kmh >= w.minKmh and kmh <= w.maxKmh and s.shiftTimer <= 0
		and math.abs(s.lean) < 0.3 and not s.airborne then
		s.kickTimer = w.kickTime
	end
	if crashed then
		s.wheelie, s.wheelieRate = approach(s.wheelie, 0, 3 * h), 0
	elseif s.wheelie > 0 or s.kickTimer > 0 then
		local arm = half + 0.07 * s.tuck -- centre of mass ahead of the rear tyre (ducking moves it forward)
		local up = spec.cgHeight
		local inertia = spec.mass * (arm * arm + up * up)
		local lift = math.max(drive, 0)
		if s.kickTimer > 0 then
			lift += w.kickForce * (if s.gear == 2 then w.secondGear else 1) * throttle
				* (if s.assists then w.assistKick else 1)
		end
		local sinW, cosW = math.sin(s.wheelie), math.cos(s.wheelie)
		-- drive lifts the front through the height of the mass; gravity brings it down
		local torque = lift * (up * cosW + arm * sinW) - spec.mass * G * (arm * cosW - up * sinW)
			- w.damping * s.wheelieRate * inertia - input.rearBrake * 2600 - input.brake * 900
		if s.assists then
			local limit = math.rad(w.assistDeg) * (0.75 + 0.25 * throttle)
			local over = s.wheelie - limit
			if over > 0 then
				-- power is trimmed to hold the wheel there
				torque = math.min(torque, 0) - (over * 70 + math.max(s.wheelieRate, 0) * 18) * inertia
			elseif over > -limit * 0.4 then
				-- and eased on the way up, so it does not shoot past
				torque -= math.max(s.wheelieRate, 0) * 7 * inertia
			end
		end
		s.wheelieRate += torque / inertia * h
		s.wheelie += s.wheelieRate * h
		if s.wheelie <= 0 then
			if s.wheelieRate < -0.8 then
				s.pitchRate += s.wheelieRate * 0.18 -- the front lands and the forks dive
			end
			s.wheelie, s.wheelieRate = 0, 0
		elseif s.wheelie > math.rad(w.loopDeg) then
			BikeDynamics.crash(s, "went over backwards")
		end
	end
	if s.wheelie > 0.04 then
		frontBrake = 0 -- no tyre on the road to brake with
	end

	-- Longitudinal motion ----------------------------------------------------------------------------
	local cdA = lerp(spec.aero.cdA, spec.aero.cdATuck, s.tuck)
	local drag = 0.5 * spec.aero.airDensity * cdA * v * v
	local roll = if s.airborne then 0 else spec.tyre.rollingResistance * weight
	local grade = if s.airborne then 0 else -G * math.sin(roadPitch)
	local resist = frontBrake + rearBrake + drag + roll
	local before = v
	if crashed then
		v = approach(v, 0, 7 * h)
	elseif s.paddling then
		v = approach(v, -1.0, 2 * h)
	elseif v > 0.02 then
		v += (drive / effMass + grade - resist / effMass) * h
		if v < 0 and drive <= 0 then
			v = 0
		end
	elseif v < -0.02 then
		v = approach(v, 0, 4 * h) -- rolling back after paddling
	else
		local net = drive - resist
		if net > 0 then
			v = (net / effMass + math.max(grade, 0)) * h + 0.021
		else
			v = 0
		end
	end
	s.speed = v
	s.accel = (v - before) / h

	-- Heave and pitch (load transfer, dive, squat) ---------------------------------------------------
	s.vy += ((Ff + Fr) / spec.mass - G) * h
	s.y += s.vy * h
	local tyreAccel = 0
	if not s.airborne and vAbs > 0.05 then
		tyreAccel = (drive - frontBrake - rearBrake) / effMass
	elseif not s.airborne then
		tyreAccel = math.max(drive - frontBrake - rearBrake, 0) / effMass
	end
	local pitchAccel = ((Ff - Fr) * half * cosP + spec.mass * tyreAccel * spec.cgHeight) / spec.pitchInertia
	s.pitchRate += pitchAccel * h
	if s.airborne then
		s.pitchRate *= 1 - math.min(1, 0.8 * h)
	end
	s.pitch += s.pitchRate * h
	local limit = math.rad(40)
	if s.pitch > roadPitch + limit or s.pitch < roadPitch - limit then
		if not crashed then
			BikeDynamics.crash(s, if s.pitch > roadPitch then "looped the wheelie" else "went over the front")
		end
		s.pitch = clamp(s.pitch, roadPitch - limit, roadPitch + limit)
		s.pitchRate = 0
	end

	-- Lean, steering, yaw ----------------------------------------------------------------------------
	local lean = spec.lean
	local lock = math.rad(spec.steering.lockDeg)
	local cosRake = math.cos(math.rad(spec.rakeDeg))
	local steerInput = if crashed then 0 else input.steer
	local minRadius = L / math.tan(lock * cosRake)

	if crashed then
		local previous = s.lean
		s.lean = approach(s.lean, s.fallDir * math.rad(80), 2.8 * h)
		s.leanRate = (s.lean - previous) / h
		s.yawRate = approach(s.yawRate, 0, 2 * h)
		s.yaw += s.yawRate * h
		s.steer = approach(s.steer, s.fallDir * lock * 0.5, 2 * h)
	else
		local maxLean = math.min(math.rad(lean.maxDeg), math.atan(grip * 0.95))
		-- at low speed a rider doesn't throw the bike into the tightest possible circle
		local speedLimit = math.atan(math.max(v, 0) ^ 2 / (G * minRadius * 2))
		local target = steerInput * math.min(maxLean, speedLimit)
		if s.airborne then
			target = s.lean
		end
		local t = smooth((vAbs - 8) / 45)
		local omega = lerp(lean.responseLow, lean.responseHigh, t)
		local rateLimit = lerp(lean.rateLow, lean.rateHigh, t)
		s.leanRate += (omega * omega * (target - s.lean) - 2 * omega * s.leanRate) * h
		s.leanRate = clamp(s.leanRate, -rateLimit, rateLimit)
		s.lean += s.leanRate * h

		-- below walking pace the bike turns with the bars; at speed it turns because it leans
		local w = smooth((v - 2) / 5)
		local kinematic = -v * math.tan(math.atan(math.tan(steerInput * lock) * cosRake)) / L
		local leaning = -G * math.tan(s.lean) / math.max(v, 2.5)
		if not s.airborne then
			s.yawRate = lerp(kinematic, leaning, w)
		end
		-- little to steer with while the front wheel is in the air
		s.yaw += s.yawRate * h * (1 - clamp(s.wheelie / 0.2, 0, 0.8))

		local matched = math.atan(L * -s.yawRate / (math.max(v, 2.5) * cosRake))
		local barTarget = lerp(steerInput * lock, matched - spec.steering.counterSteer * s.leanRate, w)
		s.steer = approach(s.steer, clamp(barTarget, -lock, lock), 3 * h)

		-- loss of grip
		if not s.airborne and v > 6 then
			if math.abs(math.tan(s.lean)) > grip * 1.15 then
				BikeDynamics.crash(s, "lost grip (lowside)")
			end
		end
		if s.frontLock and v > 3 then
			s.lockTimer += h
			if s.lockTimer > 0.4 or math.abs(s.lean) > math.rad(12) then
				BikeDynamics.crash(s, "front wheel locked")
			end
		else
			s.lockTimer = 0
		end
		if s.rearSlip and math.abs(s.lean) > math.rad(28) then
			s.slipTimer += h
			if s.slipTimer > 0.45 then
				BikeDynamics.crash(s, "rear tyre spun out (highside)")
			end
		else
			s.slipTimer = 0
		end
	end

	-- Position and wheels ----------------------------------------------------------------------------
	s.x += -math.sin(s.yaw) * s.speed * h
	s.z += -math.cos(s.yaw) * s.speed * h
	local frontSpeed = if s.frontLock then 0 else s.speed
	local rearSpin = if s.rearSlip then 12 else 0
	s.wheelAngleF = (s.wheelAngleF + frontSpeed / spec.frontWheelRadius * h) % (2 * math.pi)
	s.wheelAngleR = (s.wheelAngleR + (s.speed / spec.rearWheelRadius + rearSpin) * h) % (2 * math.pi)

	s.shiftTimer = math.max(0, s.shiftTimer - h)
	s.blipTimer = math.max(0, s.blipTimer - h)
	s.manualHold = math.max(0, s.manualHold - h)
	s.sinceShift += h
end

-- Advances the simulation by dt seconds. `ground` is sampled once per call and interpolated across
-- the substeps, so suspension sees a continuous surface.
function BikeDynamics.step(s: State, spec: any, input: Input, ground: Ground, dt: number)
	if dt <= 0 then
		return
	end
	if not s.crashed then
		if input.shiftUp then
			shift(s, spec, 1)
		end
		if input.shiftDown then
			shift(s, spec, -1)
		end
		if input.shiftUp or input.shiftDown then
			s.manualHold = MANUAL_HOLD
		end
		if s.auto then
			autoShift(s, spec, input)
		end
		if input.paddle and math.abs(s.speed) < 0.15 and input.throttle <= 0 then
			s.paddling = true
		end
		if s.paddling and (input.brake <= 0 or input.throttle > 0) then
			s.paddling = false
		end
	end

	-- ducking only makes sense on the move
	local tucked = if input.tuck and not s.crashed and math.abs(s.speed) > 3 then 1 else 0
	s.tuck = approach(s.tuck, tucked, spec.aero.tuckRate * dt)

	local prevF, prevR = s.groundF, s.groundR
	local newF, newR = ground.frontY, ground.rearY
	local rateF = if prevF and newF then clamp((newF - prevF) / dt, -4, 4) else 0
	local rateR = if prevR and newR then clamp((newR - prevR) / dt, -4, 4) else 0

	local n = math.max(1, math.ceil(dt / SUBSTEP - 1e-6))
	local h = dt / n
	for i = 1, n do
		local k = i / n
		local gf = if prevF and newF then lerp(prevF, newF, k) else newF
		local gr = if prevR and newR then lerp(prevR, newR, k) else newR
		substep(s, spec, input, gf, gr, rateF, rateR, ground.grip, h)
	end
	s.groundF, s.groundR = newF, newR
end

return BikeDynamics
