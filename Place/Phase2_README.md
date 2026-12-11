# JOLLIBEE: THE FINAL SHIFT — Phase 2: Stockroom, Deliveries, Navigation

Status: installed in the "Jollibee" place and saved to Roblox (version 16). Builds on Phase 1 (see `FoodSystem_README.md`).

---

## 1. Workflow (what the player does)

1. **A delivery arrives.** The first one comes 20 s after the server starts, and the rest come every 45–90 s at random. A door buzzer sounds in the stockroom and an orange light flashes over the receiving area. Every player sees "A delivery just arrived in the stockroom."
2. **Walk to the stockroom.** It is behind the kitchen. You can get there through the corridor (Stockroom Door, the old back exit) or through the janitor closet (Closet Stockroom Door).
3. **Pick up the box** in the yellow RECEIVING area (E / tap). It is carried low in front of the camera. You can carry one box at a time, and only with empty hands.
4. **Put it on the UNPACKING table** (E at the table).
5. **Open it** (F / gamepad Y / second prompt button on mobile). The flaps fold out, coloured cartons show what is inside, and the billboard lists the contents. Opening does **not** add stock.
6. **Pick the opened box up again and walk along the shelves.** Each supply has its own labelled slot. Press E at the right slot and that supply goes into stock ("+4 Burger Buns (now 7 buns)"). Other slots say "Wrong shelf", and a slot you have already stocked from this box will not take it again.
7. **When the box is empty it is "Processed".** Flatten it at the CARDBOARD recycler (E). You can also set a half-done box back on the table and finish it later.
8. **Phase 1 cooking uses that stock.** Taking from a supply bin, frying, breading, pouring cola and packaging each use one unit. When something runs out, the bin turns red ("Empty") or the station says "Out of X. Restock it from the stockroom." Your hands are not cleared when that happens.

The top-right counter "Deliveries to put away: N" shows the number of unprocessed boxes.

## 2. Box data (`ReplicatedStorage/Food/DeliveryConfig.luau`)

| Box type | Weight | Contents |
|---|---|---|
| Burger Supplies | 3 | 4 Burger Buns, 4 Beef Patties, 4 Cheese Slices |
| Produce & Sauce | 2 | 4 Lettuce, 3 Burger Sauce |
| Chicken Supplies | 3 | 4 Raw Chicken, 3 Breading Mix, 2 Cooking Oil |
| Rice & Fries | 2 | 3 Rice, 4 Frozen Potato Strips |
| Drink Supplies | 2 | 3 Cola Syrup, 6 Cups |
| Packaging | 2 | 5 Burger Boxes, 5 Food Containers, 5 Fries Cartons |

The settings are in the same file:

| Setting | Value |
|---|---|
| `FirstArrivalDelay` | 20 |
| `MinInterval` | 45 |
| `MaxInterval` | 90 |
| `RetryDelay` | 5 |
| `MaxActiveBoxes` | 5 |
| `InteractCooldown` | 0.25 |
| Buzzer audio and volume | `Audio.Arrival` |

**Box states** are kept as attributes on each box model (tag `DeliveryBox`):

| Attribute | Meaning |
|---|---|
| `State` | `Unopened` → `Opened` → `Processed` |
| `Location` | `Receiving` / `Unpacking` / `Carried` |
| `Contents` | What the box arrived with |
| `Remaining` | What is still in it |

The three states also look different:
- **Unopened:** red tape, closed flaps.
- **Opened:** flaps out, coloured cartons inside.
- **Processed:** darker, empty.

## 3. Shelf mapping (`ReplicatedStorage/Food/InventoryConfig.luau`)

| Shelf unit | Slots (supply id) |
|---|---|
| Dry Goods | BurgerBun, BurgerSauce, Breading, UncookedRice |
| Cold Storage | RawPatty, CheeseSlice, Lettuce, RawChicken, FrozenFries |
| Oil & Syrup | CookingOil, ColaSyrup |
| Packaging | EmptyCup, BurgerWrapper, FoodContainer, FriesBag |

Each slot shows a label, a live count and cardboard cartons (one per 2 units).

The shift starts with 3 of everything, except:

| Supply | Starting stock |
|---|---|
| Cups | 4 |
| Oil | 2 |
| Syrup | 2 |

## 4. Integration contract (single source of truth)

- **`InventoryService`** (server) owns every count. It mirrors them as attributes on `ReplicatedStorage.Food.Inventory`, which clients only read.
  - `Get(id)`
  - `Add(id, n)`
  - `TryConsume(id, n)` returns false when there is not enough.
  - `Set(id, n)`
  - `Reset()`
  - `Changed` (id, n)
- **Phase 1 uses it** through `FoodConfig.GetStock / SupplyUsed / MissingSupply` and `StationService`:

| Action | Uses |
|---|---|
| Supply bin | its own Item |
| Breading | Breading |
| Fryer | CookingOil |
| Dispenser | ColaSyrup |
| Packaging | BurgerWrapper / FoodContainer / FriesBag, depending on the item |

  - Ids are the same as the Phase 1 item ids (BurgerBun, RawPatty, …, EmptyCup).
  - The old per-bin `Stock` attributes were removed. `StationService.SetStock` still works and forwards to `InventoryService.Set`.
- **`DeliveryService`** (server) API:
  - `SpawnDelivery(typeId?)`
  - `SetArrivalsEnabled(bool)`
  - `GetUnprocessedCount()`
  - `GetObjectiveCount()`
  - `Changed`
- **Counts for UI and future systems** are on `ReplicatedStorage.Food.DeliveryStatus`:
  - `Delivered`
  - `Unprocessed`
  - `Overdue`
  - `ObjectiveCount`
  - `ObjectiveThreshold`
  - `ObjectiveRule`
  - `ObjectiveReached`
- **Server validation:** every box, table, shelf and recycler action is checked on the server:
  - prompt trigger
  - alive
  - distance
  - cooldown
  - the same `DeliveryConfig.Evaluate*` rule the client uses for prompt text

  The client never sends counts or items.
- **No double deposits:** a line is removed from the box's `Remaining` *before* stock is added, so a supply can only be shelved once per box.
- **If the carrier dies, respawns or leaves,** the box goes back to a free receiving spot (or the table) and their hands are cleared.

## 5. Hierarchy

```
ReplicatedStorage/Food
  InventoryConfig (new)   DeliveryConfig (new)   FoodConfig (changed)   FoodVisuals
  Inventory (Configuration, runtime)   DeliveryStatus (Configuration, runtime)
ServerScriptService/Food
  FoodServer (changed: starts StationService + DeliveryService)
  FoodService (changed)   StationService (changed)   InventoryService (new)   DeliveryService (new)
StarterPlayer/StarterPlayerScripts/Food
  FoodClient (changed: refreshes on stock changes)   DeliveryClient (new)
ServerStorage
  RestaurantBuilder (changed)   FoodStationBuilder (changed)   StockroomBuilder (new)
Workspace/Restaurant
  Stockroom/ Structure, Shelves/<Unit>/Shelf_<Id>, ReceivingArea/ReceivingZone,
             UnpackingArea/UnpackTable + BoxRecycler, Deliveries (runtime boxes)
  Structure/FireExits/ DiningFireExit, StockroomFireExit
  Structure/Doors/ StockroomDoor (was BackExit), ClosetStockroomDoor (new)
  Exterior/ExteriorBoundary
```

Tags:
- StockShelfSlot
- ReceivingArea
- UnpackTable
- BoxRecycler
- DeliveryBox
- FireExit
- Phase2Built

## 6. Full source

All files are in `Place/src/` with the same layout as above. They are already in Studio, and their byte sizes were checked against the local files.

## 7. Setup and rebuild

Everything is installed. If you need to rebuild, run this in the Studio command bar in Edit mode:
```lua
require(game.ServerStorage.RestaurantBuilder).Build()
```
That rebuilds the restaurant, the Phase 1 stations and the stockroom, routes, fire exits and perimeter. If you edited a builder and Studio keeps the old one, restart Studio. Studio caches `require`, so a command-bar rebuild can run the old code.

Studio-only test hook (it does nothing in a live game):
```lua
game.ServerStorage.DeliveryDebug:Invoke("BurgerSupplies")
```

## 8. Controls

| | PC | Mobile | Gamepad |
|---|---|---|---|
| Pick up / put down / stock shelf / flatten | E | Tap the prompt | X |
| Open box (on the table) | F | Tap the second prompt | Y |

All of these use standard ProximityPrompts, so they work on every device.

## 9. Navigation changes (floor plan kept; these are the only changes)

1. **Staff gap at the counter.** The service counter now stops 5 studs short of the north wall, so there is a gap behind the counter from the dining room into the crew lane. The supply bins moved slightly south to fit.
   - **Loop A:** dining → counter gap → kitchen → kitchen door → corridor → dining.
2. **Back exit becomes the Stockroom Door.** The old back exit now opens into the new stockroom instead of outside. The back landing and ramp were removed.
3. **New Closet Stockroom Door.** It is in the janitor closet's east wall. The closet shelf is shorter and moved south to keep the doorway clear.
   - **Loop B:** kitchen → closet → stockroom → corridor → kitchen door → kitchen.
4. **Inside the stockroom,** the four shelf units stand as islands that you can walk around on both ends (Loop C).

Checked with PathfindingService:

| Check | Result |
|---|---|
| Dining → kitchen with the kitchen door shut (counter gap) | Path found |
| Kitchen → stockroom with the stockroom door shut (closet route) | Path found |
| Kitchen → stockroom with the closet door shut (corridor route) | Path found |
| Spawn → dining | Path found |
| Inside → any outdoor yard | No path (no route outside, no traps) |

**Fire exits (visual only):**
- **Dining:** north wall, x −12.5..−8.5.
- **Stockroom:** east wall.
- Both are closed red steel doors with a push bar, a lit FIRE EXIT sign and an "EMERGENCY EXIT ONLY" sign. The door leaf fills the frame, so there are no gaps. They are collidable and have no prompt and no teleport.
- Attribute `VisualOnly = true` and tag `FireExit` are there for later phases.

**Exterior:**
- A brick perimeter wall, 20 studs high, with an invisible cap to 90.
- Forecourt walls, so the front sidewalk is the only outdoor space and it has no route to the back.
- A dark asphalt yard, six dim sodium lamp posts and 22 dark building silhouettes 150–230 studs out (no collision).

## 10. Test checklist (Studio playtest, 1 player)

| Test | Result |
|---|---|
| Random arrival with buzzer, light and message | Pass |
| Limit: the 5th box is refused while all 4 receiving spots are full; it retries every 5 s | Pass |
| No overlap between boxes and the world at spawn; spots are checked for players and parts | Pass |
| Pick up one box; a second box can't be taken while carrying | Pass |
| Shelf refuses an unopened box ("Open box first") | Pass |
| Place on table, then open; Open is only offered on the table | Pass |
| Correct shelf adds stock and updates label, count and cartons | Pass |
| Wrong shelf refused | Pass |
| Same supply twice refused | Pass |
| Box becomes Processed only after every line is shelved, then recycles | Pass |
| A half-done box can go back on the table | Pass |
| Phase 1 uses stock (cups 4→0) | Pass |
| Empty bin goes red and says "out of stock"; restocking turns it back on | Pass |
| Breading with 0 Breading Mix: "Out of Breading Mix", chicken stays in hand | Pass |
| Carrier dies: box returns to receiving, hands cleared | Pass |
| HUD counter matches the unprocessed count | Pass |
| Routes and sealed exterior (pathfinding, see section 9) | Pass |
| Console: 0 errors, 0 warnings (server and client) | Pass |

**Found and fixed during the test:**
- Receiving and table spots were built in the wrong place (attachments were positioned before being parented).
- The table's own prompt hid a box sitting in the middle slot. The table prompt now shows only while you carry a box.

**Not tested:**
- **Visual check by screenshot.** The Studio viewport rendered black for the capture tool this session, so I could not screenshot the stockroom, the carried box or the fire exits. The HUD did render. Please walk through it once in Studio.
- **A real mobile or touch device, and 2+ players at once.**

## 11. Assets to replace (all placeholders)

| What | Now |
|---|---|
| Delivery buzzer | `rbxassetid://18577297115` ("Door Buzzer SFX", free Creator Store) |
| Delivery boxes | Part-built cardboard box (tape, flaps, label) |
| Shelf stock | Plain coloured cartons |
| Shelf units, unpacking table, recycler cage | Part-built |
| Fire exit doors and signs | Part-built, SurfaceGui text |
| Exterior silhouettes | Plain dark blocks |
| Delivery shutter (roll-up door) | Part-built, closed |

## 12. The four-package rule (needs your decision)

The spec says the shift is lost when "four packages" remain unfinished. Phase 2 does **not** end the game. It only counts.

**Proposed reading:** a box counts while it has arrived but is not fully shelved yet (`CountRule = "Unprocessed"`). Reaching 4 sets `DeliveryStatus.ObjectiveReached = true` for the future shift system.

There are two other readings. You can switch to either with one line in `DeliveryConfig.Objective`:

| Rule | What it counts |
|---|---|
| `"Overdue"` | Unprocessed boxes older than `OverdueAfter` (180 s) |
| `"TotalDelivered"` | Every box that arrived this shift |

`Threshold` (4) is configurable too.
