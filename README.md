# Backcountry

A realistic wilderness survival game for [Luanti](https://www.luanti.org/) 5.9+,
playable alone or as a group. No Minetest Game or other mods are needed.

Your body is the game. Calories, water, rest and body temperature all move
with what you do and where you stand, and the world is procedurally generated
across climates from tundra to desert, so "where" matters a great deal.

## Install and play

Put this folder in Luanti's `games` directory (on macOS:
`~/Library/Application Support/minetest/games/backcountry`), pick
**Backcountry** in the main menu, and create a new world. The Valleys map
generator (the default here) gives rivers and real altitude; v7, v5 and
Carpathian also work.

Leave **Enable Damage** on. Hunger, cold and injury use the game's own
condition meter and work either way, but drowning and fire burns come from the
engine and only apply with damage enabled.

For a group, host the world from Luanti's "Host Server" option and have the
others join. Everyone starts in the same place.

## What is simulated

- **Energy** – resting, walking, sprinting, swimming and every block dug or
  placed cost calories. Shivering costs more. A heavy pack costs more still.
- **Water** – steady loss, faster with work and sweat. Untreated water can
  give you dysentery; still water more often than running; boiled never.
- **Rest** – only sleep restores it. When everyone in the group is asleep the
  night passes in moments.
- **Body temperature** – air temperature (biome, season, time of day,
  altitude, weather front, depth underground) adjusted for wind, wetness,
  clothing, sun, exertion, fire and shelter. Hypothermia and heat stroke both
  kill.
- **Shelter by physics** – ground temperature follows the local climate and
  elevation. Earth-sheltered rooms stay steadier through hot days and cold
  nights. Insulated walls slow heat loss, and heavy walls take longer to warm
  and cool. A campfire gradually heats the whole closed room. Open the door
  to vent it, or sit close to the flames for extra warmth.
- **Weather and seasons** – fronts of cloud, rain, snow and storm; a year of
  40 days (configurable) that starts on the first day of summer.
- **Fire** – friction fire with a bow drill and tinder, with a chance that
  depends on tinder, rain, wind, cold hands and practice. Fuel, embers,
  cooking and boiling. Steady rain douses an exposed campfire and its embers
  in fifteen game minutes, a downpour in half that. A roof keeps the fire going.
- **Food** – foraging, fishing (bait, time of day, weather, overfishing),
  fish traps, snares, hunting with thrown rocks, spears and bows. Animals
  notice movement, noise and scent on the wind. Deer and rabbits are most active
  at dawn and dusk, feeding in clearings in warmer months and pulling into
  sheltered timber for winter; moose browse wet woods and riverbanks alone and
  bison graze open grassland in small herds, standing their ground if crowded;
  bears are busiest in autumn and scarce in winter, while wolves grow bolder in
  winter cold. Crouch and hold still to listen for nearby game, inspect tracks
  to read their direction, and follow blood to a wounded animal.
  Hunted ground takes time to recover, about four game hours for small game,
  half a day for deer, and a full day for moose or bison. Raw meat keeps about
  two days on average in mild
  weather, longer when cooked or kept cold. Dried meat keeps indefinitely.
- **Camp cookery** – make meals to share. Each cooking slot shows its progress,
  and a drying rack shows what is hanging on each line. An empty pot left
  outdoors can catch rain.
- **Food caches** – a woven basket and three rocks make a six-slot stone
  cache for camp or the trail. An unattended outdoor basket can lose a
  portion to scavengers. Tooth marks tell you what they took. A cache
  protects its contents while food spoils at the local temperature.
- **Fieldcraft** – inspect signs left by passing wildlife, tend a berry patch,
  and mark trails between places worth visiting again.
- **Timber** – fell a standing tree with a hatchet, then chop the grounded
  trunk into logs. Leaves lose their support when the last connection to
  a trunk is cut.
- **Farming** – till a bed with a digging stick, plant wild onion bulbs or
  cattail roots, and keep them watered. Riverbanks irrigate nearby beds,
  rain waters exposed crops, and each harvest leaves enough to replant.
- **Injury and illness** – bleeding, wounds, infection, sprains, food
  poisoning, dysentery, poisoning, each with its own treatment.
- **Carrying** – everything has weight.

## Help built into the game

Open the inventory for the journal:

- **Condition** – every vital with its current rate, a breakdown of exactly
  what is adding to or taking from how warm you feel, what kind of shelter you
  are in, and plain advice for each problem.
  It also reads the lie of the land for water: which way the nearest open
  water is and roughly how far, confirmed against the real terrain, and it
  tells you unasked once you are thirsty.
  You can also turn on a bearing to your camp cairn or your most recent lost pack.
- **Field Guide** – the basics of water, fire, shelter, food, hunting,
  medicine and weather.
- **Crafting** – the recipes you know. More appear as you handle new
  materials. Anything you have made once by hand can be laid out in the craft
  grid from here (double-click it, or press the button) when you carry the
  materials; those recipes show in green. Make a thing five times and it is
  second nature: if another recipe needs it and you only carry the raw
  materials, it is made on the way. Ask for a bow with no cordage and enough
  grass, and the cordage is twisted first.
  Filter by **Have materials** to see what you can make now, or pin one
  recipe to see what you still need while gathering. **Return materials**
  puts the contents of the craft grid back in your pack when they fit.
- **Notes** – a suggested order of goals (the next one is always on screen),
  and discoveries.

The guide deliberately does not tell you everything. Which mushrooms are safe
changes with every world. Several plants, a couple of fire-making tricks, and
a few things about animals are left to find out; the journal records them when
you do. Tips and the on-screen goal can be switched off in the Notes tab.

## Controls

Standard Luanti controls, plus: right-click water with an empty hand to
drink; hold Aux1 (E) while moving forward to sprint; sneak to stalk game, and
sneak + use a mushroom to taste rather than eat it. Use a held garment to
swap it with the one you are wearing. `/bc` gives operators
commands for testing (`/bc info`, `/bc weather storm`, `/bc day 25`, ...).

For a first bow and six arrows, gather **3 sticks and 6 green grass**. Open
**I → Pack**. Put three grass in separate craft squares and take the cordage.
Repeat, then put two sticks and two cordage in four squares to make the bow.
One stick alone makes six arrows. Wield the bow and left-click to shoot from
your pack. Pick up arrows where they land or recover them while butchering.

For a first hunt, bring **two rocks for a sharp stone**. Follow fresh prints
or crouch and listen at the edge of the woods. A third rock can bring down a
nearby grouse. Right-click the carcass with the sharp stone to take the meat.
A grouse gives one portion, a rabbit two and a deer ten. Each portion cooked
over a campfire gives 500 kcal.

## Settings

`bc_year_length` (days per year, default 40), `bc_hints` (tips on/off),
`bc_wildlife` (animal density multiplier), `bc_fahrenheit` (switch the
default from Celsius to Fahrenheit), `bc_energy_use` (how fast calories burn; below 1 makes food last
longer), `bc_fuel_life` (how long fuel burns; above 1 makes a fire last
longer). Each player can also switch between Celsius and Fahrenheit with the
button in the journal's Notes tab.

## Where a world starts

A new world's starting point is liveable country with confirmed open water
within about 90 m (usually much closer). The search works outward from the
origin and settles within a second or so of the world starting. Worlds made
before this check existed have their starting point moved the next time they
load; that only affects where new arrivals and the dead wake up.

## Layout

```
mods/bc_sim/   the survival rules as pure Lua with no engine calls
mods/bc/       world, items, fire, shelter, wildlife, HUD and journal
tests/         sim_spec.lua (unit tests), engine_probe/ and showcase/ (world mods)
tools/         asset generators and the engine test runner
```

## Tests

```
luajit tests/sim_spec.lua                     # survival rules, no engine needed
python3 tools/run_engine_tests.py             # loads the game in the real engine, checks world and systems
python3 tools/run_engine_tests.py --client    # also joins with a real client and exercises every player path
python3 tools/run_engine_tests.py --client --headless   # same player checks without opening a window
python3 tools/run_engine_tests.py --show 70   # stages a camp scene to look at
```

The engine tests run in a throwaway world with their own config; your worlds
and settings are not touched.

## Assets

`tools/make_assets.py` builds the original textures and models. Field tools,
cookery and wildlife signs have their own generators in `tools/`. Ambient
sounds are synthesized by `tools/make_sounds.py`. Footsteps, impacts and other foley are
from [Kenney](https://kenney.nl) asset packs (CC0). See CREDITS.md.

## License

Code is MIT; textures, models and sounds are CC0-1.0. See LICENSE, which also
carries the credits and the AI disclosure.
