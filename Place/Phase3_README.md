# Phase 3: NPC customers

Installed in the cloud place **Jollibee** (place id 78627704159148) and saved to Roblox as **version 21**.
To see it, open Jollibee from Roblox (not Place1.rbxl or SAMPLE1), then press Play. The first customer walks in about 15 seconds after the day starts.

## How it plays
- A customer spawns inside the main entrance, walks to a free screen on the ordering kiosk, orders for 4 seconds, then walks to a random free round table and sits.
- Their order appears in the panel on the left: the table number, Cash or Online, the status, the personality, each item as delivered/required, and a patience bar. The table also shows "TABLE n" and a countdown.
- Cook the food as in Phase 1, pick it up from the Order Pass, carry it to the table and press the table prompt. You serve one item at a time.
- When everything is served the customer eats for 6 seconds and leaves.
  - **Online:** the money is added straight away.
  - **Cash:** a green cash pile appears on the table. Press the prompt with empty hands to collect it. The table can't be used again until the cash is collected.
- If patience runs out, the order fails and the customer storms out. That counts once as unhappy. **3 unhappy customers fail the shift.**
- The top bar shows the day (1 to 6), the time left (12 minutes), the break, customers (for example 5/7), unhappy count and money earned.

## Mapping onto what already existed
| Spec | In the game |
|---|---|
| Burger | Boxed Jobi Burger (Phase 1) |
| Fried Chicken | Boxed Crispy Chicken |
| Fries | Fries carton |
| Coke | Jobi Cola |
| Kiosk | Existing OrderingKiosk (3 standing spots) |
| Pickup area | Existing Order Pass |
| Tables | The 7 round tables (Table 1 to 7) |
| Day, break, fail | New ShiftService. Nothing like it existed before, so it is the single clock and game-over system |
| Four missed stock packages | Checked at the end of each day through the Phase 2 objective counter |

## Orders
There are two generators, both producing the same order record:
- **Predefined meals:** Burger Meal (burger, fries, cola), Chicken Meal (chicken, fries, cola), Snack (fries, cola).
- **Random combinations:** 1 to 3 products, up to 4 items in total.

Each order holds the order id, customer, table, required and delivered counts, status, payment method, total and patience.
- **Statuses:** Pending, Preparing, Ready for Delivery (the food is on the pass or in someone's hands), Partially Delivered, Completed, Failed.
- **Prices:** Burger $6, Chicken $7, Fries $3, Cola $2.

## Personalities
| Personality | Patience | Chance |
|---|---|---|
| Patient | 3:30 | 1 in 4 |
| Normal | 2:30 | 2 in 4 |
| Impatient | 1:35 | 1 in 4 |

Patience only starts once the customer is seated. It pauses during the break.

## Tests run in Studio (all passed)
- Customers spawn, walk to the kiosk, then sit at their table, about 12 seconds from the door to the chair. 7 customers seated at once, and an 8th was refused.
- Both generators work: meal and random orders appeared with the same fields.
- A wrong item was rejected ("This table didn't order Cola.") and the player kept it.
- Multi-item order: burger 1/2, then 2/2. A 3rd burger was rejected and kept. Chicken 2/2 completed the order.
- Cash: $26 appeared on the table, was collected once (a second press did nothing), the money went to $26, and the table was freed.
- Patience running out: 3 customers left angry, unhappy went to 3/3 and the shift failed. It restarted the same day after 15 seconds with the counter reset.
- Break at 6:00 for 60 seconds with no spawning. The day ended and Day 2 started 10 seconds later. Customers sent home at day end don't count as unhappy.
- Phase 2 deliveries still spawn. No script errors in the output.

**Fixed during testing:** a customer could stand still for up to 8 seconds after brushing a chair. They now give up on a blocked step quickly and keep walking.

## Files
**New**
- `src/ReplicatedStorage/Food/CustomerConfig.luau`: every number above, in one place
- `src/ServerScriptService/Food/ShiftService.luau`: days, break, unhappy limit, earnings, fail and restart
- `src/ServerScriptService/Food/OrderService.luau`: order generation, tracking, delivery checks, payment
- `src/ServerScriptService/Food/CustomerService.luau`: NPCs, walking, seats, patience, table prompts, cash
- `src/StarterPlayerScripts/Food/CustomerClient.client.luau`: top bar, order panel, banners, prompt text

**Changed**
- `src/ServerScriptService/Food/FoodServer.server.luau`: also starts CustomerService and ShiftService

**Reused unchanged:** FoodService (held item, feedback), StationService (Order Pass), FoodVisuals (food models on the table), DeliveryService (the stock objective).

## Still to do
- **Jabijabi is not built yet.** Nothing in this phase disables it. It should use ShiftService for its timing and fail condition.
- Customers appear just inside the entrance instead of walking in through the door.
- The 12 booth tables are not used yet; only the 7 round tables are.
- Placeholder art: customers use plain coloured default bodies with Roblox's default animations, and cash is a green block.
- Not tested on mobile.
- A local backup file (Jollibee_backup.rbxl) has to be made in Studio with File > Save to File As. Saving from my side goes to Roblox only.

## Studio testing hooks (Studio only, not in live servers)
- `ServerStorage.CustomerDebug:Invoke("Spawn")` spawns a customer now.
- `("Patience", n)` sets the patience of every customer to n seconds.
- `("Advance", s)` skips the clock forward s seconds.
- `("Give", "BoxedJobiBurger")` puts an item in your hands.
- `("Count")` returns how many customers are in the restaurant.
