--!strict
-- Helmet asset, fit and wearing-animation settings. Positions are in head space (studs, +Y up, -Z forward)
-- for a reference head 1.2 studs wide; everything scales with the wearer's actual head size.

local HelmetConfig = {
	-- ReplicatedStorage.Assets.Helmet: Model containing the "HelmetShell" MeshPart. Its WorldPivot is the
	-- head centre inside the helmet, LookVector forward.
	shellAssetName = "Helmet",
	accessoryName = "RedlineHelmet",

	-- Fit: the template's inner cavity (studs, at template scale) must enclose the wearer's Head part.
	-- Scale = largest ratio of head size to cavity size over the three axes, so any head shape fits.
	interiorCavity = Vector3.new(1.17, 1.45, 1.47),
	-- Template distance from the helmet's head centre (pivot) down to the neck opening.
	neckDrop = 0.82,
	-- Seat adjustment in head space after fitting (studs at template scale): -Y pulls the chin bar lower.
	seatOffset = Vector3.new(0, -0.04, 0.02),

	equipDuration = 1.6, -- seconds
	unequipDuration = 1.3,
	cooldown = 0.3,

	-- Helmet path while being put on (t = 0 held at the chest, t = 1 worn). Reversed to take it off.
	-- pos: head-space offset of the helmet's head centre; pitch: degrees (positive tilts the front up).
	keyframes = {
		{ t = 0.00, pos = Vector3.new(0.25, -2.05, -1.05), pitch = -25 },
		{ t = 0.30, pos = Vector3.new(0.05, -0.55, -1.15), pitch = 5 },
		{ t = 0.58, pos = Vector3.new(0, 1.15, -0.55), pitch = 38 },
		{ t = 0.82, pos = Vector3.new(0, 0.42, -0.05), pitch = 12 },
		{ t = 1.00, pos = Vector3.new(0, 0, 0), pitch = 0 },
	},

	-- Hands grip the sides of the helmet (helmet space, reference scale).
	gripLeft = Vector3.new(-0.78, -0.25, -0.1),
	gripRight = Vector3.new(0.78, -0.25, -0.1),
	-- IK hand weight over t (both directions): ramp in, hold, release as the helmet seats.
	handWeight = { inEnd = 0.12, outStart = 0.86 },
	fadeInEnd = 0.12, -- helmet fades in from the hands at the start of equip (out at the end of unequip)

	-- In first person the interior replaces the shell once the helmet is this close to its worn position.
	interiorSwapDistance = 0.55,
}

return table.freeze(HelmetConfig)
