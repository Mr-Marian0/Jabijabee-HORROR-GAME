# Update 1.1: new cooking, carrying and throwing

Spec: `UPDATES/NewMechanics1.1.txt`. Installed in the cloud place **JobiJobee** (placeId 137321512891099), saved as **version 7**. JobiJobee is now the place to open. It extends the Phase 1 to 3 systems instead of adding new copies of them.

Your own kitchen layout in JobiJobee was kept. `FoodStationBuilder.ApplyUpdate11InPlace()` converted the stations where you placed them; `Build()` would rebuild the default layout instead, so don't run it unless you want that.

## What changed in the kitchen
| Food | How it's made now |
|---|---|
| Burger | Cook a patty on the **Grill** (4 patty slots). On one of the **3 Burger Plates**, add bun + cooked patty + cheese + sauce. The plate then holds a Jobi Burger. |
| Fried chicken / Fries | Put raw chicken or frozen fries in any of **Fryers A, B, C, D** (4 baskets each). |
| Cola | Press any of the **3 Cola Machines** (1 drink each, so 3 at once). It fills a cola, and no cup is needed. |

- **Removed:** packaging, the breading station, the trash bin, the rice cooker, the cup stack and lettuce. Food is served as it comes off the fryer, plate or machine.
- **Layout:** your supply bins, grill and the 3 cola dispensers you placed stay where they were. Your 3 fryer baskets became Fryers A to C, and a 4th (Fryer D) was added next to them. The 3 Burger Plates are on a new counter on the prep line, opposite the fryers.
- **Removed from the kitchen:** the trash bin and the cup stack. There is no Order Pass in your layout, so food goes straight to the tables.

## Carrying
- You can carry up to **2 of the same item**, for example 2 patties, 2 burgers or 2 colas. You can't mix items (no 1 patty + 1 bun).
- A delivery box is always carried on its own.
- The bottom of the screen shows what you hold, for example "Holding: 2x Jobi Burger", and what Space will do.

## Throwing (Space, gamepad R1, THROW button on touch)
- **Throw one item:** if you hold 2, one stays in your hands.
- **Physics:** a thrown item is a real physics object. It bounces hard off walls and floors and can't pass through them.
- **Thrown into a fryer or onto the grill:** it starts cooking if there is a free slot and the station accepts it (patties go on the grill; chicken and fries go in a fryer).
- **Thrown onto a burger plate:** a bun, cooked patty, cheese or sauce is added if the plate still needs it.
- **Thrown onto a customer's table:** it is served if the order still needs it, exactly like pressing the table prompt.
- **Thrown anywhere else:** it disappears after **5 seconds**. This replaces the trash bin.
- **Cola can't be thrown.** Carry it to the table. You can still carry 2.

## Delivery boxes
- **Contents:** a box shows what's inside from the moment it arrives. There's no unpacking table any more, and while you carry a box its contents appear in your "Holding" line.
- **Space:** puts the box down on the floor in front of you. Boxes are never thrown.
- **Dropped box:** if nobody picks it up within **20 seconds**, it goes back to the spot where it arrived. Its label counts down.
- **Empty box:** once everything is on the shelves, the box disappears by itself. There's no cardboard recycler any more.

## Stockroom
- **Shelves:** Dry Goods (buns, sauce), Cold Storage (patties, cheese, chicken, fries), Oil & Syrup (cooking oil, cola syrup). The packaging shelf, the unpacking table and the recycler are gone.
- **Deliveries:**

| Box | Contents |
|---|---|
| Burger Supplies | 4 buns, 4 sauce, 4 patties, 4 cheese |
| Chicken Supplies | 5 chicken, 1 oil |
| Fries Supplies | 5 fries, 1 oil |
| Drink Supplies | 3 cola syrup |

- **Oil and syrup:** one oil jug fries 4 items, and one syrup box fills 3 colas. A fryer or the cola machine stops when that supply is at 0.

## Customers
- Orders now ask for the unboxed food: Jobi Burger, Fried Chicken, French Fries, Jobi Cola.
- Tables accept food handed over by prompt (one item per press) or thrown onto them.

## Files
**New**
- `src/ServerScriptService/Food/ThrowService.luau`: throwing, the thrown-food physics, catch zones, the 5-second clean-up

**Changed**
- `src/ReplicatedStorage/Food/FoodConfig.luau`: items, menu, stations (slots), carry and throw settings
- `src/ReplicatedStorage/Food/InventoryConfig.luau`: new supply list, shelves, oil and syrup use
- `src/ReplicatedStorage/Food/DeliveryConfig.luau`: new box types, drop return time, no open, unpack or recycle rules
- `src/ReplicatedStorage/Food/CustomerConfig.luau`: products map to the unboxed food
- `src/ServerScriptService/Food/FoodService.luau`: carrying 2 of the same item
- `src/ServerScriptService/Food/StationService.luau`: slot cookers, cola machine, plates, catching thrown food
- `src/ServerScriptService/Food/DeliveryService.luau`: open boxes, dropping, 20-second return, auto-clear
- `src/ServerScriptService/Food/CustomerService.luau`: shared delivery for the prompt and throws, table catch zones
- `src/ServerScriptService/Food/FoodServer.server.luau`: starts ThrowService
- `src/ServerStorage/FoodStationBuilder.luau`: `ApplyUpdate11InPlace()` (used on JobiJobee) and the default layout in `Build()`
- `src/ServerStorage/StockroomBuilder.luau`: `ApplyUpdate11()` removes the unpacking area and rebuilds the shelves
- `src/StarterPlayerScripts/Food/FoodClient.client.luau`: Throw input, held count, slot status
- `src/StarterPlayerScripts/Food/DeliveryClient.client.luau`: box contents and countdown

## Tested in Studio (playtest, JobiJobee)
- **Carrying:** 2 patties, and a 3rd is refused ("hands full"). Mixing items is refused.
- **Grill:** loading by hand (one per press), a thrown patty landing on the grill, collecting 2 cooked patties.
- **Fryers:** a thrown chicken cooking in Fryer A, fries by hand in Fryer C. Oil is used once per 4 loads.
- **Burger plate:** a thrown patty and cheese, sauce by hand, then a thrown bun gives a Jobi Burger. A duplicate patty is refused.
- **Misses:** a throw at a wall bounced back and disappeared after 5 seconds.
- **Cola:** 3 machines filled, 2 colas carried. Throwing cola is refused. Served at a table by hand (1/2, then 2/2).
- **Tables:** 2 burgers thrown at a table were served (1/2, then 2/2).
- **Delivery box:** contents shown on pickup. Space puts it down, the 20-second countdown runs, and it went back to its arrival spot. Shelving the last item made the box disappear ("Box empty and cleared away").
- **Errors:** none from the game. The only error was from a debug command I used wrongly.

## Fix (version 8): Space and throw power
- **Space didn't throw:** the player controller's input context (priority 2000) also bound Space to Jump and swallowed the key. The food controls now sit above it (priority 2500) and don't swallow input. Jumping stays off.
- **Power follows the aim:** looking down gives a soft toss, looking level a medium throw, looking up a hard, long lob. Measured in Studio: aiming down 30° landed about 5 studs ahead, level about 12 studs, up 35° about 27 studs. Tune `FoodConfig.Throw` (MinSpeed 25, MaxSpeed 70, AimLow -35°, AimHigh 40°, ArcBias 10°).

## Throwing upgrade (version 10)
- **Hold Space to aim, release to throw.** While Space is held, a dotted arc shows the flight path up to the first thing it hits, with a ring where it lands. Bounces aren't drawn. Gamepad R1 and the touch THROW button work the same way. The arc and the real throw use the same maths (`FoodConfig.SolveThrow`), so the item lands on the ring: in my test, a box landed 0.2 studs from it.
- **No more pause on release:** the server used to take over the item's physics just after the throw. The thrower's own game now flies it, so it leaves the hand at once. The server still decides catches.
- **Everything can be thrown,** including cola and delivery boxes. Boxes are heavy, so they fly slower (60% speed) and barely bounce. A thrown box settles where it lands and goes back to receiving after 20 seconds, like before.
- **Pick thrown items back up** with **F** (gamepad Y) until they disappear after 5 seconds. Boxes still use E. F has its own key so that a nearby table's E prompt can't hide it.
- **Taller view:** the camera is now 2.6 studs above the body centre (it was 1.5), about 5.7 studs off the floor. Change `EyeHeight` in `ReplicatedStorage.Player.Configuration`.

