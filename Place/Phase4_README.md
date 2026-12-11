# Phase 4: Jabijabi (JobiJobee, saved as version 13)

## Files

**New**
- `ReplicatedStorage/Enemy/JabijabiConfig` (module): every setting in one place.
  - Appearance frequency: FirstAppearDelay, AppearDelay, HitRespawnDelay, DayDelayScale.
  - Movement: ApproachSpeed 9 plus DaySpeedBonus per day, ResumeDelay 2, AttackRange 3.6.
  - Sight: ViewRange 140, ViewAngle 32°.
  - Also: spawn points, footstep volume by distance, audio ids, punch count.
- `ServerScriptService/Enemy/JabijabiService` (module): the AI state machine, his model, pathfinding, audio and the attack.
- `ServerScriptService/Enemy/JabijabiServer` (script): starts the service.
- `StarterPlayerScripts/Enemy/JabijabiClient` (local script): the visibility check, the presence icon, the jumpscare camera and the red screen.

**Changed (small hooks)**
- `ServerScriptService/Restaurant/DoorController`: a new `RequestOpen` attribute lets gameplay code open a door. Jabijabi uses it on doors in his way.
- `ServerScriptService/Food/ThrowService`: thrown food that reaches his hit box drives him off. Throwing is refused while the player is being attacked.
- `ServerScriptService/Food/DeliveryService`: a thrown box that hits him drives him off.
- `StarterPlayerScripts/Food/FoodClient`: no aiming while being attacked.

## States

- **Hidden**: not in the world; a random timer runs.
  - Hidden → **Appearing**: he steps out at a random spot in the front yard, never within 14 studs of a player and never inside anything solid. The appear cue plays.
- Appearing → **Watching** if a player is looking at him, otherwise → **Waiting**.
- Waiting: if nobody looks at him for 2 s, he goes to **Approaching** (resume cue).
- Approaching → Watching the instant he is seen (stop cue). He freezes and the footsteps stop.
- Approaching → **Attacking** when he reaches the player: jumpscare, red screen, the camera drops to the floor and looks up at him, 6 punches, then the existing game over (`ShiftService.Fail("Jabijabi got you.")`).
- Any visible state → Hidden:
  - when food or a box hits him (next visit in 10–22 s);
  - when the shift leaves Active (break, day over, game over).
- An attack that the break interrupts is cancelled and the player is let go.
- After a failed day restarts, the player is unfrozen, the camera and prompts come back, and a new timer starts.

## Systems reused

- ShiftService is the only clock and fail system. He runs only while the phase is Active.
- The game over goes through `ShiftService.Fail` and the existing "SHIFT FAILED" banner and restart.
- Food catch zones (his hit box is tagged `FoodCatchZone`).
- `FoodService.Feedback` for the "Jabijabi vanished... for now." message.
- The door system.
- The Audio API pattern (AudioPlayer, Wire, AudioEmitter) used by the stations.
- PathfindingService. Door leaves get a PathfindingModifier so he plans through doors and opens them as he arrives.

## Tests in Play (all passed, no console errors)

1. **Appearing**: he appears in the front yard, the eye icon shows, and "Don't let him approach!" shows the first time.
2. **Watching**: while he is watched he stays still the whole time (4 s+ test).
3. **Resume**: after looking away, he went to Waiting in 0.2 s and started moving 2.1 s later.
4. **Stopping**: looking back stopped him at once (stop cue, footsteps off).
5. **Walls**: the player was deep inside the restaurant with walls between them. The raycast reported a wall and he kept coming.
6. **Pathing**: he walked in through the main entrance, the kitchen door and the restroom door, opening each one.
7. **Footsteps**: they play only while he walks. Volume follows distance: full at 0, 85% at 8 studs, 45% at 25, 15% at 45, silent at 70.
8. **Attack**:
   - the camera ended 2.4 studs below the head, looking up (look Y 0.91)
   - red screen on, prompts off, player anchored
   - phase changed to Failed with "Jabijabi got you." (fired once)
   - after the restart everything was restored
9. **Throwing**: thrown chicken made him vanish (next visit 16 s), and so did a thrown delivery box. The box then settled normally.
10. **Break**:
   - at the break he despawned
   - forcing him in during the break was undone on the next tick
   - after the break a new timer started

## Notes

- **Resume delay:** the spec says to wait exactly 2 s, but its test list says 5 s. It is set to 2 (`ResumeDelay` in the config).
- **No tutorial:** the game has no tutorial yet, so none was created. The first time the icon appears it shows "Don't let him approach!". When a tutorial is added, explain the icon there and keep that line.
- **Spawning:** he only spawns in the open front yard.
- **Placeholder audio:** all Creator Store sounds, not checked by ear. Swap them in `JabijabiConfig.Audio`.
  - Footsteps: 79743467589682
  - Appear: 9047014561
  - Stop and vanish: 9047014546
  - Resume: 9047014318
  - Jumpscare: 109961399514238
  - Punch: 109316755832781
- **Model:** a placeholder (scaled R15 with a red mascot head, glowing eyes and a grin). Replace it in `buildModel`, and keep the HitBox part and the "Jabijabi" tag.
- **Studio test hook:** `ServerStorage.JabijabiDebug:Invoke("Appear" | "Hide" | "State" | "Pos" | "Seen", bool)`.

## Visual and feel updates (version 15)

- **Throwing**
  - Throws and the aiming arc start at the held food, bottom right of the screen (`FoodConfig.HandCFrame`, `Throw.HandRight` / `HandDown` / `HandForward`).
  - The first arc dot sits on the food. The arc has 90 dots.
  - Throws are stronger: MinSpeed 25 -> 35 and MaxSpeed 70 -> 100.
  - Estimated range (not measured in a playtest):
    - level aim: about 18 studs (was about 12.5)
    - aiming up: about 54 studs (was about 27)
- **Held food**
  - A new client script, `StarterPlayerScripts/Food/FoodViewClient`, draws the held food at the bottom right.
  - Your own server-side copy is hidden for you; other players still see it.
  - Delivery boxes keep the two-handed carry.
- **Station counter**
  - Four 3D icons sit at the bottom left: Burger, Chicken, Fries, Cola.
  - Each shows how many are in the cooking stations, cooking or ready.
  - Burger counts patties on the grill plus finished burgers on the assembly station.
- **Jabijabi**
  - The music stingers for appear, stop and resume are removed.
  - His running footsteps play on him, sped up x1.35.
  - A heartbeat plays while he is out and gets louder and faster as he gets closer (`Audio.Heartbeat`, asset 6202853067).
  - When he reaches you, a shock hit plays (`Audio.Shock`, asset 105601004782345), then the scream and the punches.
- **Speed and timing**
  - ResumeDelay is 0: he runs about 0.2 s after you look away (measured).
  - ApproachSpeed 9 -> 15 studs/s, with the R15 run animation.
  - DaySpeedBonus is 0.4 per day.
- **Tested in Play**
  - Held chicken showed at screen position (793, 586) in a 1068x684 view, which is the bottom right.
  - The arc showed while Space was held.
  - Two raw chickens in Fryer A made the counter read Chicken = 2.
  - The heartbeat went from volume 0.72 at 30 studs to 1.3 at 5 studs.
  - No console errors.
  - The 3D icons could not be checked by screenshot, because Studio captures render the 3D view black.

## Visual updates, round 2 (version 17)

- **Held food**
  - It sits further into the bottom-right corner: `Throw.HandRight` 1.3, `HandDown` 1.0, drawn at 60% size.
  - A second item sits behind and below the first.
  - The throw and the arc start 1 stud past the food (`Throw.StartAhead`).
  - Playtest: none of the 12 arc dots were hidden behind the food.
- **Put back**
  - Finished food can go back where it came from, ready to collect again:
    - fried chicken or fries into a free fryer slot
    - a cooked patty onto the grill
    - cola into the machine
    - a Jobi Burger onto an empty plate
  - The prompt says "Put back ...". Throwing the food back onto the station also works.
  - Playtest: chicken, burger and cola were each put back and the counters updated. The burger was then picked up again.
- **Jabijabi audio**
  - The shock, scream and punch sounds now load when the player joins. Before, each was a fresh sound that loaded on first play, which caused the delay.
  - The clips start loud at 0 s (measured), so no trimming is needed. `StartAt` is there if a replacement clip needs it.
  - Playtest: the shock started on the same frame the attack began.
  - Louder footsteps: Volume 3 (was 1.5). They now fade over 100 studs: 95% at 12, 75% at 30, 40% at 60.
  - Louder heartbeat: 0.45 far, 2.6 near (was 0.12 and 1.3).
