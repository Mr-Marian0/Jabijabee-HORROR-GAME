# Player controller: JOLLIBEE: THE FINAL SHIFT

This is a first-person player controller for PC, mobile and gamepad, built from `PlayerPrompt1.txt`, plus running, stamina, screen shake and panting.
It's already installed in `Place1.rbxl`. The `src/` folder mirrors the Studio scripts one to one, so you can read or diff them outside Studio.

## Explorer hierarchy

```
ReplicatedStorage
├─ Player (Folder)
│  └─ Configuration (ModuleScript)           ← every tunable value
└─ Inputs (Folder)
   └─ PlayerControls (InputContext, Priority 2000, Sink)
      ├─ Move  (InputAction, Direction2D)  WASD · Arrow keys · Thumbstick1
      ├─ Look  (InputAction, Direction2D)  Thumbstick2
      ├─ Run   (InputAction, Bool)         LeftShift · RightShift · ButtonL3 (mobile: RUN button)
      └─ Jump  (InputAction, Bool)         Space · ButtonA · TouchBinding (UI button at runtime)

StarterPlayer
└─ StarterPlayerScripts
   └─ Player (Folder)
      └─ PlayerClient (LocalScript)          ← bootstrap, one RenderStep binding
         ├─ InputController (ModuleScript)
         ├─ CameraController (ModuleScript)
         ├─ CharacterController (ModuleScript)
         ├─ MobileJoystick (ModuleScript)
         ├─ MovementState (ModuleScript)     ← Idle / Walking / Running + stamina
         ├─ StaminaBar (ModuleScript)        ← green / yellow / red bar
         ├─ CameraEffects (ModuleScript)     ← head bob, breathing sway, run FOV
         └─ BreathingAudio (ModuleScript)    ← panting at 30% / 20%
```

| Studio path | Source file |
|---|---|
| ReplicatedStorage.Player.Configuration | `src/ReplicatedStorage/Player/Configuration.luau` |
| …PlayerClient (LocalScript) | `src/StarterPlayerScripts/Player/PlayerClient/init.client.luau` |
| …PlayerClient.InputController | `src/StarterPlayerScripts/Player/PlayerClient/InputController.luau` |
| …PlayerClient.CameraController | `src/StarterPlayerScripts/Player/PlayerClient/CameraController.luau` |
| …PlayerClient.CharacterController | `src/StarterPlayerScripts/Player/PlayerClient/CharacterController.luau` |
| …PlayerClient.MobileJoystick | `src/StarterPlayerScripts/Player/PlayerClient/MobileJoystick.luau` |
| …PlayerClient.MovementState | `src/StarterPlayerScripts/Player/PlayerClient/MovementState.luau` |
| …PlayerClient.StaminaBar | `src/StarterPlayerScripts/Player/PlayerClient/StaminaBar.luau` |
| …PlayerClient.CameraEffects | `src/StarterPlayerScripts/Player/PlayerClient/CameraEffects.luau` |
| …PlayerClient.BreathingAudio | `src/StarterPlayerScripts/Player/PlayerClient/BreathingAudio.luau` |

You don't need a server script. The client owns its character's physics, and the server-side defaults come from StarterPlayer.

## Studio configuration (already applied)

StarterPlayer:
- `DevComputerMovementMode = Scriptable` and `DevTouchMovementMode = Scriptable` turn off Roblox's default WASD controls and default thumbstick, so they don't fight ours.
- `CameraMode = LockFirstPerson`
- `EnableMouseLockOption = false`
- `CharacterWalkSpeed = 10`
- `CharacterUseJumpPower = false`
- `CharacterJumpHeight = 0`
- `AutoJumpEnabled = false`

The `PlayerControls` InputContext has `Priority 2000` and `Sink = true`, so its keys never reach the default player scripts.

## How it works

**PlayerClient** creates the modules once and runs everything from a single `BindToRenderStep` at `Camera + 1`. Because it runs after Roblox's default camera, our camera write always wins. It sits in StarterPlayerScripts, so it survives respawns. On `CharacterAdded` it rebuilds only the CharacterController and re-targets the camera. On `CharacterRemoving` it cleans them up. If the script is destroyed, everything is torn down.

**InputController** turns every device into two values:
- a move vector, `Vector2` (X is right, Y is forward). It's built from the `Move` InputAction plus the mobile joystick, then normalised so diagonals are never faster.
- a look delta in degrees. It comes from `GetMouseDelta()` while the mouse is locked, the touch drag in the look zone, or the gamepad right stick (scaled by dt).

Every frame it also keeps the mouse locked and hidden on PC. It releases the mouse when the Roblox menu is open, on touch, or when another system calls `SetMouseLocked(false)`. It shows the mobile UI only when `UserInputService.PreferredInput == Touch`.

**CameraController** is a Scriptable camera:
- Yaw turns a full 360°. Pitch is clamped by `MaxLookUp` and `MaxLookDown`.
- Rotation smoothing is exponential and scaled by dt, so it's frame-rate independent.
- The eye sits at the HumanoidRootPart plus `EyeHeight`. Vertical smoothing handles stairs, and the lag is clamped so the eye never trails behind.
- A raycast from the root keeps the eye out of low ceilings.
- `Humanoid.CameraOffset` is respected, so you can add head bob or lean later without touching this module.

**CharacterController** is created per character:
- `AutoRotate` is off. An `AlignOrientation` turns the body to the camera yaw, so strafing never spins the body and nothing writes the root CFrame directly.
- Movement smooths the camera-relative move vector toward its target with `Acceleration` and `Deceleration`, then calls `Humanoid:Move()` with an analog magnitude.
- The jump state is disabled unless `JumpEnabled` is on. Ground checks use `FloorMaterial`.
- Your own body is hidden with `LocalTransparencyModifier` only. The parts still exist and are visible to the server, other players and future systems.

**MobileJoystick** builds the touch UI at runtime as a `MobileControls` ScreenGui with `ResetOnSpawn = false`.
- **JoystickZone** covers the lower-left 45% × 65% of the screen. It holds a floating stick with a base and a knob. The knob is clamped to the base radius, has a dead zone and returns to centre on release.
- **LookZone** covers the right 55% of the screen. Drag there to look around.
- Each zone tracks its own touch, so you can move and look at the same time.
- The joystick's size scales with the screen's shorter side, clamped between 110 and 210 px.
- Opacity defaults to 60%.
- A **RUN** button sits at the bottom right. It toggles running by default (set `MobileRunToggle = false` for hold-to-run). It switches itself off when you stop moving or run out of stamina.

**MovementState** is the state machine:
- **Idle** when there's no move input.
- **Walking** is the default (`WalkSpeed` 10).
- **Running** means Run is held, you're moving forward and you have stamina (`RunSpeed` 16).
- Speed blends between walking and running rather than snapping.
- Running drains stamina at 16/s, which is about 6 seconds from full.
- When you stop running, regen starts after 1.2 s at 10/s, 1.5× faster when standing still.
- At 0 you become **Exhausted**: you can't run again until stamina is back to 30%, and you walk at 80% speed.
- The state is written to LocalPlayer attributes `MovementState`, `Stamina` and `Exhausted`, so later systems (footsteps, a monster that hears you running) can read it.

**StaminaBar** is a thin bar at the bottom centre:
- Green above 60%, yellow from 30% to 60%, red at 30% and below. Colours blend smoothly between levels.
- It pulses while you're exhausted.
- It fades out after 2 s at full stamina when you're not running.

**CameraEffects** handles the screen shake:
- The head bob is driven by your real ground speed: a vertical dip each footstep, side sway and a slight roll every stride.
- Walk and run have separate profiles, and the run profile is about twice as strong and faster.
- An idle breathing sway grows as stamina drops.
- FOV widens by 6° while sprinting.
- The shake goes through `CameraController:SetEffects()`.

**BreathingAudio** uses the Audio API (`AudioPlayer` → `Wire` → `AudioDeviceOutput`). This is local 2D sound, so only you hear it.
- At 30% light panting fades in.
- At 20% it crossfades to heavy panting.
- It fades out once stamina recovers past 50%, so it doesn't flicker around the threshold.
- The sounds are free Creator Store audio, set in `PantLightSound` and `PantHeavySound`. Swap in your own IDs any time.

## Tuning

Edit `ReplicatedStorage.Player.Configuration`. Most values are read every frame, so you can also change them live during a playtest from the command bar:

```lua
require(game.ReplicatedStorage.Player.Configuration).MouseSensitivity = 0.25
```

| Key | Default | Notes |
|---|---|---|
| WalkSpeed | 10 | studs/s |
| JumpEnabled / JumpHeight | false / 4.5 | turning it on also adds a mobile jump button (on next join) |
| Acceleration / Deceleration | 8 / 10 | higher is snappier |
| MouseSensitivity | 0.18 | degrees per pixel |
| MobileSensitivity | 0.3 | degrees per pixel dragged |
| GamepadSensitivity | 160 | degrees per second |
| MaxLookUp / MaxLookDown | 80 / 80 | degrees |
| RotationResponsiveness | 30 | 0 means raw, no smoothing |
| FieldOfView / EyeHeight | 70 / 1.5 | |
| JoystickOpacity / JoystickSize / JoystickDeadZone | 0.6 / 0.24 / 0.12 | |
| RunSpeed / SpeedChangeRate | 16 / 6 | |
| StaminaMax / StaminaDrainRate / StaminaRegenRate | 100 / 16 / 10 | per second |
| StaminaRegenDelay / ExhaustedRecoverAt | 1.2 s / 30% | |
| StaminaYellowAt / StaminaRedAt | 60 / 30 | bar colour thresholds (%) |
| PantLightAt / PantHeavyAt / PantStopAbove | 30 / 20 / 50 | panting thresholds (%) |
| PantLightSound / PantHeavySound | rbxassetid://90644181134771 / …124172163128077 | |
| HeadBobEnabled, Walk*/Run* Bob values | true | studs / degrees |
| RunFieldOfViewBoost | 6 | degrees |

## Testing

**PC:** press Play (F5).
- W, A, S and D move you. Diagonals reach the same 10 studs/s top speed as straight lines.
- Movement ramps up and stops smoothly rather than instantly.
- The mouse is locked and hidden, and moving it looks around. You can't look past 80° up or down.
- Space does nothing while JumpEnabled is false.
- Press Esc: the cursor is released while the menu is open.
- Hold W+Shift and you run at 16 studs/s with a stronger head bob and a wider FOV. The stamina bar appears and drains green → yellow → red.
- At 30% you hear light panting, and at 20% heavy panting. At 0 the bar pulses red, you can't run until it's back to 30%, and you walk slower.
- Stop running and stamina refills (faster when standing still). The panting fades out after 50%, and the bar hides once it's full.
- Shift + S does not sprint backwards.
- To test a respawn, run `game.Players:GetPlayers()[1].Character.Humanoid.Health = 0` from the Server command bar. After you respawn, the controls and camera should still work and your body should still be hidden.

**Mobile:** open Test → Device (the Device Emulator), pick a phone, then Play.
- The joystick appears at the lower left. Drag it in every direction. The knob should return to centre when you release it.
- Drag on the right half of the screen to look around.
- Use one finger on each side at the same time (emulator multi-touch, or a real device through the Roblox app). The two inputs must not interfere with each other.
- Try several screen sizes and rotate between portrait and landscape. The joystick should rescale.
- Tap RUN, then push the joystick forward to sprint. Let go of the joystick and RUN switches off.

**Gamepad:** use the Controller Emulator. The left stick moves you and the right stick looks around.

## Verified in Studio (automated playtest)

- No errors in the Output window.
- The camera is Scriptable at root + 1.5 studs, the head is hidden locally, AutoRotate is off, and the AlignOrientation is present.
- Holding W ramps the speed 4 → 8 → 9.5 → 10 studs/s. Holding W+D stays at 10 (no diagonal boost). Releasing decelerates to 0 in about 0.3 s.
- After respawning, the character is set up again, S moves backward at 10 studs/s, and Space doesn't jump.
- The mobile UI lays out correctly at the lower left (checked with a screenshot).
- Running and stamina: Walking at 10 studs/s, then with Shift held, Running at about 16 studs/s and FOV 70 → 76. Stamina drained 100 → 0 in about 6 s. Light panting started at 27% and heavy panting at 18%. At 0 the state switched to Exhausted, you couldn't run until 30%, and panting faded out above 50%.
- The stamina bar and the mobile RUN button lay out correctly (checked with a screenshot).
- **Not covered:** mouse look, touch drag and the gamepad stick. The MCP's synthetic mouse moves don't produce a locked-mouse delta, so check these by hand.
