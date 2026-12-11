-- JabijabiConfig (ModuleScript)
-- Location: ReplicatedStorage > Enemy > JabijabiConfig
--
-- Phase 4: every Jabijabi setting in one place. Server (JabijabiService) and
-- client (JabijabiClient) both read it, so difficulty can be tuned here
-- without touching the AI. Times are seconds, distances studs.
--
-- Tweak at runtime from the command bar, e.g. (Edit mode, then Play):
--   require(game.ReplicatedStorage.Enemy.JabijabiConfig).ApproachSpeed = 12

local JabijabiConfig = {}

--------------------------------------------------------------------------
-- Appearance frequency (random ranges: { min, max })
--------------------------------------------------------------------------
JabijabiConfig.FirstAppearDelay = { 35, 75 } -- after a day starts or a break ends
JabijabiConfig.AppearDelay = { 25, 60 } -- after he leaves / the next visit
JabijabiConfig.HitRespawnDelay = { 10, 22 } -- after food or a box hits him
JabijabiConfig.AppearTime = 1.6 -- the "Appearing" moment before he can move
-- Each later day comes sooner and walks faster.
JabijabiConfig.DayDelayScale = 0.9 -- delays x this per day after Day 1
JabijabiConfig.DaySpeedBonus = 0.4 -- + this studs/s per day after Day 1

--------------------------------------------------------------------------
-- Movement
--------------------------------------------------------------------------
JabijabiConfig.ApproachSpeed = 15 -- studs/s, a run (player walks 10, runs 16)
JabijabiConfig.ResumeDelay = 0 -- seconds unseen before he moves again (0 = the instant you look away)
JabijabiConfig.RepathInterval = 0.6 -- recompute the path this often while approaching
JabijabiConfig.AgentRadius = 1.6 -- pathfinding: keeps him off table edges and walls
JabijabiConfig.AgentHeight = 6.5
JabijabiConfig.DoorOpenDistance = 7 -- he opens a closed door this close to it
JabijabiConfig.Tick = 0.1 -- AI update interval (10 times a second, not every frame)

--------------------------------------------------------------------------
-- Attack
--------------------------------------------------------------------------
JabijabiConfig.AttackRange = 3.6 -- reaching this close (with a clear line) = attack
JabijabiConfig.PunchCount = 6
JabijabiConfig.PunchInterval = 0.4
JabijabiConfig.AttackHold = 0.6 -- extra time after the last punch before game over
JabijabiConfig.FailReason = "Jabijabi got you."

--------------------------------------------------------------------------
-- Visibility (checked on the client, reported to the server)
--------------------------------------------------------------------------
JabijabiConfig.ViewRange = 140 -- farther than this never counts as "looking at him"
JabijabiConfig.ViewAngle = 32 -- degrees from the screen centre that count as looking
JabijabiConfig.CheckRate = 0.1 -- seconds between client visibility checks
JabijabiConfig.SeenTimeout = 1.5 -- server forgets a "seen" report older than this
JabijabiConfig.SeeThroughTransparency = 0.3 -- parts at least this transparent don't block sight (glass)

--------------------------------------------------------------------------
-- Spawning outside (front forecourt, world space). Only the open yard in
-- front of the main entrance: the perimeter walls keep him from reaching
-- any shortcut. A spot is skipped if the player is within MinSpawnDistance.
--------------------------------------------------------------------------
JabijabiConfig.SpawnPoints = {
	Vector3.new(-75, 1, -33),
	Vector3.new(-74, 1, -21),
	Vector3.new(-75, 1, -9),
	Vector3.new(-75, 1, 9),
	Vector3.new(-74, 1, 21),
	Vector3.new(-75, 1, 33),
	Vector3.new(-68, 1, -30),
	Vector3.new(-68, 1, 30),
}
JabijabiConfig.MinSpawnDistance = 14

--------------------------------------------------------------------------
-- Audio (placeholder Creator Store sounds, unverified by ear; see
-- Place/Phase4_README.md). Footsteps fade with distance through the
-- emitter's attenuation curve: loud close by, silent beyond FootstepRange.
--------------------------------------------------------------------------
JabijabiConfig.Audio = {
	-- Heavy running footsteps on him (3D, fade with distance), sped up to
	-- match his run. No music stingers while he approaches: the footsteps
	-- and the heartbeat are the warning.
	Footsteps = { Asset = "rbxassetid://79743467589682", Volume = 3, Speed = 1.35 },
	Vanish = { Asset = "rbxassetid://9047014546", Volume = 0.6 },
	-- Heartbeat (2D, on the player's side): plays while he is out, louder
	-- and faster the closer he is.
	Heartbeat = { Asset = "rbxassetid://6202853067", FarVolume = 0.45, NearVolume = 2.6, FarSpeed = 0.85, NearSpeed = 1.9, FarDistance = 90, NearDistance = 6 },
	-- When he reaches you: a hard shock hit, the scream, then the punches.
	-- StartAt skips silence at the start of a clip so it hits instantly.
	-- These three are loaded when the player joins (no delay on first play).
	Shock = { Asset = "rbxassetid://105601004782345", Volume = 2.5, StartAt = 0 },
	Jumpscare = { Asset = "rbxassetid://109961399514238", Volume = 2, StartAt = 0 },
	Punch = { Asset = "rbxassetid://109316755832781", Volume = 1.5, StartAt = 0 },
	FootstepRange = 100, -- footsteps silent beyond this
	FootstepCurve = { [0] = 1, [12] = 0.95, [30] = 0.75, [60] = 0.4 }, -- distance -> volume
	CueRange = 160, -- the vanish cue carries this far
}

return JabijabiConfig
