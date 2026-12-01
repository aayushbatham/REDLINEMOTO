--!strict
-- On-foot movement. Speeds are studs per second (1 stud = 0.28 m).

local MovementConfig = {
	walkSpeed = 11, -- about 11 km/h
	sprintSpeed = 24, -- about 24 km/h
	acceleration = 32, -- studs/s^2 between the two
	sprintFov = 9, -- degrees the view widens at a full sprint
	thirdPersonShake = 0.55, -- share of the head motion the third-person camera shows
	tireTime = 5, -- s of sprinting until you are breathing hard
	recoverTime = 8, -- s to get your breath back
}

return table.freeze(MovementConfig)
