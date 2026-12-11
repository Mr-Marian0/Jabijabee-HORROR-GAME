# Phase 1: Food system

This is the cooking system for the five-item menu. You pick up an ingredient, carry it to a station, start it, wait while it cooks, collect it, then assemble or package it. Food is never put straight into an inventory.

It is installed and saved in the cloud place **Jollibee** (version 11). The files here are the same sources.

## How it works

- **The server decides everything.** Every station is a Model tagged `FoodStation`. Its state lives in attributes that only the server writes: `State`, `Contents`, `Output`, `CookStart`, `CookDuration`, `Servings`, `Stock` and `Enabled`.
- **Prompts are the only input.** Players use each station through a ProximityPrompt, the same system the doors use. No RemoteEvent goes from the client to the server.
- **Every action is checked on the server.** When a prompt fires, the server checks:
  - the player is in range (prompt range + 4 studs);
  - a 0.25 s cooldown has passed;
  - the player is alive.

  It then runs `FoodConfig.Evaluate(station, heldItem)` and performs only the action that returns.
- **The client and server use the same rules.** The client runs the same `Evaluate` to set the prompt text ("Add Raw Beef Patty", "Collect French Fries", "Wrong item"). So what the prompt says always matches what the server will allow.
- **One item at a time.** You carry one item. The server keeps it in the player attribute `HeldItem`. The model sits in `Workspace.CarriedFood`, welded in front of you at the lower right. It is not inside the character, because the first-person controller hides the body.
- **Station states:**
  - **Available** (green): empty and ready to use.
  - **Loading** (yellow): the assembly board has some ingredients.
  - **Cooking** (orange): shows a countdown bar.
  - **Ready** (blue): plays a ding and the food is visible.
  - **Unavailable** (red): `Enabled = false` or out of stock.

  The coloured light and the billboard above each station show the state.
- **Single-slot stations take one job at a time.** These are the grill, each fryer basket, the rice cooker and the dispenser. Each stage blocks a different mistake:
  - **Cooking:** you can't load another item or collect early. You get "… is still cooking."
  - **Ready:** you must have empty hands to collect.
  - **Wrong item:** you get "X doesn't go in the Y."
- **Horror-friendly.** Food never burns, expires or loses quality. Only breading (1 s) and packaging (0.8 s) use a short hold; everything else is a single press.

## Menu and recipes

All of this lives in `ReplicatedStorage.Food.FoodConfig`: items, menu, stations, timings and audio.

| Item | Steps | Station / time | Packaging |
|---|---|---|---|
| Jobi Burger | Raw Beef Patty → Grill (8 s) → Cooked Patty. Assembly Board: bun, cooked patty, cheese, lettuce, sauce (any order) | Grill, Assembly | Boxed Jobi Burger |
| Crispy Chicken | Raw Chicken → Breading (hold 1 s) → Fryer Basket (10 s) | Fryer | Boxed Crispy Chicken |
| Steamed Rice | Rice Portion → Rice Cooker (12 s, lid closes) → 4 servings to collect | Rice Cooker | Rice Cup |
| French Fries | Frozen Potato Strips → Fryer Basket (7 s) | Fryer (either basket) | Fries Carton |
| Jobi Cola | Empty Cup → Cola Dispenser (3 s, cola stream) | Dispenser | none (served in the cup) |

- Chicken with rice is defined as a combo (`FoodConfig.Combos.ChickenWithRice`) for future orders. It is not a menu item.
- The **Order Pass** holds up to 6 packaged items or drinks. Unpackaged food is refused.
- The **Trash** throws away whatever you hold.

To change cooking times, edit `FoodConfig.Timing`.

## Hierarchy

```
ReplicatedStorage/Food/
  FoodConfig      (ModuleScript)  items, menu, stations, timings, audio, Evaluate()
  FoodVisuals     (ModuleScript)  builds the simple part models for each item
  Remotes/FoodFeedback (RemoteEvent, created at runtime; server → client messages)
ServerScriptService/Food/
  FoodServer      (Script)        starts the system
  FoodService     (ModuleScript)  held items, carried model, feedback, events
  StationService  (ModuleScript)  station logic and validation
ServerStorage/
  FoodStationBuilder (ModuleScript) builds the stations into the kitchen
StarterPlayer/StarterPlayerScripts/Food/
  FoodClient      (LocalScript)   prompt text, station billboards, "Holding:" HUD, messages
Workspace/Restaurant/Kitchen/
  FoodSupplies/         8 ingredient bins
  PreparationStations/  Breading Station, Assembly Board
  PackagingArea/        Packaging, Order Pass, Trash
  CookingStations/      Grill, Fryer Basket A/B, Rice Cooker
  BeverageStation/      Cola Dispenser, Cups
```

### Layout

- **Prep line.** The prep line runs along the back of the service counter (x ≈ 5.6–8.6), facing the cooking line. From north to south:
  - the 8 ingredient bins;
  - Breading;
  - the Assembly Board;
  - Packaging;
  - the Order Pass;
  - the Trash;
  - the Rice Cooker;
  - the Cola Dispenser and Cups.
- **Cooking line.** The grill and the two fryer baskets sit on the existing griddle and fryers, across the crew lane.

## Setup (already done in Jollibee)

1. Put the files above into Studio at the locations shown.
2. In Edit mode, run `require(game.ServerStorage.FoodStationBuilder).Build()` from the command bar. It reports "Food stations built: 19 stations".
3. Save.

Rebuilding the restaurant with `RestaurantBuilder.Build()` deletes `Workspace.Restaurant`. That removes the food stations too, so run step 2 again afterwards.

## Controls

| | PC | Gamepad | Mobile |
|---|---|---|---|
| Use station | Look at it within 5 studs, press **E** (hold for breading/packaging) | **X** button | Tap the prompt button |

The prompt shows the station name and the exact action. The bottom of the screen shows "Holding: …" and short messages, for example "Still needed: Cooked Patty".

## Test checklist (all run in a playtest)

- [x] Every ingredient can be taken from its bin (8 bins plus cups).
- [x] Each of the five items was made end to end and placed on the pass.
- [x] Station states are visible: light colour, billboard text and countdown bar.
- [x] Food can't be collected early ("Grill is still cooking.").
- [x] A busy fryer basket refuses a second item.
- [x] The wrong item is refused with a message, for example a burger bun in the grill, or raw chicken in the fryer before breading.
- [x] You can't take a second item with full hands, and you can't collect while holding something.
- [x] Duplicate burger ingredients are refused.
- [x] Unpackaged food is refused at the pass, and a full pass (6) refuses more.
- [x] Rice gives 4 servings, then the cooker returns to Available.
- [x] **Server validation:** the client faked `HeldItem = BoxedJobiBurger` and pressed the pass. The server ignored it and treated the player as empty-handed.
- [x] The controller still works (WalkSpeed 10, Scriptable camera), 7 doors are still tagged, and there were no errors or warnings in the output.

## Placeholder assets (replace before release)

All audio is free Creator Store sound. Volumes are kept low (0.25–0.35, fading out by 40 studs) so they never cover horror cues.

| Use | Asset id | Notes |
|---|---|---|
| Grill sizzle loop | 9114542867 | placeholder |
| Fryer bubbling loop | 9114542880 | placeholder |
| Cola pour loop | 338816827 | placeholder |
| Ready ding | 9126073318 | placeholder |

- **Food models.** All food models are simple coloured parts built in `FoodVisuals`. Swap in meshes there, and nothing else has to change.
- **Station effects.** The fryer bubbles and steam, and the grill smoke, are default ParticleEmitters with no texture.

## Assumptions

- Cooking oil comes pre-filled and is not used up. The fryer's `OilLevel` attribute is a hook for later.
- Breading and cola syrup are unlimited:
  - Breading has `Stock = -1` on the station.
  - Cola syrup is part of the dispenser. Cups have a `SyrupStock` attribute as a hook.
- All supplies are unlimited (`Stock = -1`) until inventory exists.
- Carried food is dropped on respawn.

## Connecting future systems

- **Orders and customers.** Each menu entry in `FoodConfig.Menu` gives ingredients, steps and packaging. To read the pass, call `StationService.GetPassItems(passModel)`. To hand an item to a customer, call `StationService.RemoveFromPass(passModel, itemId)`. `FoodService.PassChanged` fires whenever the pass changes.
- **Satisfaction and score.** Listen to `FoodService.ItemPrepared` (player, item, station) and `FoodService.ItemPackaged` (player, item).
- **Inventory and restocking.** Call `StationService.SetStock(binModel, n)`. At 0 the bin becomes Unavailable and says "Out of stock".
- **Horror events.** Set a station's `Enabled` attribute to false, for example in a power cut. It turns red, shows "Out of order" and refuses use until you set it back to true.
