# Restaurant (Place1)

A Roblox Studio restaurant built from `RestaurantLayout/Topview.png` and `RestaurantLayout/RestaurantPrompt.txt`. It uses only Studio parts. No meshes and no Blender.

## Files

| File | Studio location | Purpose |
|---|---|---|
| `src/ServerStorage/RestaurantBuilder.luau` | `ServerStorage.RestaurantBuilder` (ModuleScript) | Builds the whole restaurant procedurally |
| `src/ServerScriptService/Restaurant/DoorController.server.luau` | `ServerScriptService.Restaurant.DoorController` (Script) | Opens and closes every door tagged `RestaurantDoor` |

The restaurant is already built and saved in `Place1.rbxl`. You only need the builder again if you change it.

## Rebuilding

Paste this into the Studio command bar while in Edit mode:

```lua
require(game.ServerStorage.RestaurantBuilder).Build()
```

The builder deletes the old `Workspace.Restaurant` and builds a fresh one. It reports something like `Restaurant built: 875 parts, 120 x 80 studs`.

To see inside from above while editing, hide the roof and ceiling. Turn them back on before you save:

```lua
require(game.ServerStorage.RestaurantBuilder).SetCeilingVisible(false)
require(game.ServerStorage.RestaurantBuilder).SetCeilingVisible(true)
```

## Scale

- The plan's 447 × 298 px outline becomes **120 × 80 studs**, centred on the origin (`SCALE = 120/447`).
- Plan up is −Z and plan right is +X. The entrance faces −X.
- Floor top is y = 1. Walls are 14 studs high.
- Doors are 8.5 studs high and the entrance is 9.5. A character is about 5 studs tall.

## Hierarchy

```
Workspace.Restaurant
├─ Structure
│  ├─ ExteriorWalls   (with glass storefront openings, exterior band)
│  ├─ InteriorWalls
│  ├─ Floors          (one part per room, material per room)
│  ├─ Ceilings
│  ├─ Roof            (deck, parapets, HVAC units)
│  ├─ Doors           (MainEntrance, BackExit, KitchenDoor, WalkInCooler, Freezer, EmployeeOffice, Restroom)
│  ├─ Windows         (Glass + WindowFrame parts)
│  └─ Columns
├─ CustomerArea
│  ├─ DiningTables, Chairs, BoothSeating, CashierCounter
│  ├─ ServiceCounter  (long display counter, drink station, order kiosk)
│  └─ Dividers
├─ Kitchen
│  ├─ PreparationStations, CookingStations, WashingArea, Storage
├─ EmployeeArea       (office desk and chair, janitor closet, mop sink)
├─ Restrooms          (toilet, sink, grab bar)
├─ Lighting           (29 neon ceiling panels with SurfaceLights)
└─ Exterior           (front sidewalk and ramp, back landing and ramp)
Workspace.SpawnLocation (on the front sidewalk, facing the entrance)
```

## Rooms

| Room | Plan position | Notes |
|---|---|---|
| Dining area | West half | Glass storefront on three sides. Two banquette rows of six tables on the west wall. Round tables with chairs. Low dividers. |
| Entrance | West wall, centre | Glass double doors with a column on each side |
| Cashier and kiosk | Centre of dining | U-shaped cashier counter opening west. The order kiosk and drink station sit beside it. |
| Service counter | Between dining and kitchen | Long counter with display cases, running almost the full depth |
| Kitchen | East half | Fryers, griddle, range, holding station, prep counters, three-compartment sink, dish table, fridges and an exhaust hood |
| Dry storage | Kitchen, north-west alcove | Shelving |
| Walk-in cooler / freezer | Kitchen, east | Two insulated rooms, each with its own door |
| Janitor closet | North-east corner | Shelves and a mop sink |
| Employee office | South of the kitchen | Desk and chair, with a door from the kitchen |
| Restroom | South-east | Toilet, sink and grab bar |
| Corridor | South strip | Kitchen door and restroom door. The back exit is on the east wall. |

## Collision

- **Collide:** walls, columns, floors, ceilings, roof, glass, window frames, counters, tables, booths, kitchen equipment and shelving.
- **No collide:** baseboards, trims, handles, light panels, exhaust hood, signs and other small decoration, so the player doesn't snag on them.
- **Doors:** a closed door collides. `DoorController` turns collision off as soon as a door starts to open, and back on after it finishes closing. Each door has an `IsOpen` attribute and a `Locked` attribute. Set `Locked = true` on a door model to make its prompt say "Locked".

## Doors

Walk up to a door and press **E**, or tap the prompt on mobile. The door swings 0.6 s on its hinge. Each leaf stores its hinge point (`HingeLocal`) and swing angle (`OpenAngle`) as attributes.

## Tests run

- Layout: every wall, door and furniture footprint was exported and checked against the plan coordinates.
- Doors: all 7 doors open from their prompt with collision off, and close with collision back on.
- Pathfinding from the spawn with doors open: dining, cashier, behind the counter, all kitchen zones, dry storage, cooler, freezer, office, restroom, closet, corridor and the back landing are all reachable.
- With the entrance and back exit closed, there is no path from outside into the dining room.
- Raycasts confirm the exterior walls block on every side, and the kitchen floor is solid.
- No errors in the output log.

## Testing it yourself

1. Press Play. You spawn on the sidewalk in front of the entrance.
2. Walk into the closed glass doors: you should be blocked. Press E to open them and walk in.
3. Go through the dining room, round the cashier, then south to the corridor. Open the kitchen door.
4. Try the cooler, freezer and office doors in the kitchen, then the restroom door and the back exit in the corridor.
5. Walk into the walls and the storefront glass: you should not pass through or fall through the floor.
