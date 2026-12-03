extends Node
## Static game data: materials, tools, upgrades, discoveries, objectives.

# Frozen materials. Stacked bottom -> top: thick ice, thin ice, packed snow, powder snow.
# tier = minimum tool tier that can remove it. value = crystals per cubic metre.
const MATERIALS := [
	{ "id": "powder", "name": "Powder Snow", "tier": 1, "hard": 1.0, "value": 10.0, "color": Color(0.9, 0.93, 0.97, 1.0) },
	{ "id": "packed", "name": "Packed Snow", "tier": 2, "hard": 1.6, "value": 22.0, "color": Color(0.66, 0.74, 0.86, 1.0) },
	{ "id": "thin", "name": "Thin Ice", "tier": 3, "hard": 2.4, "value": 50.0, "color": Color(0.62, 0.86, 0.98, 0.72) },
	{ "id": "thick", "name": "Thick Ice", "tier": 4, "hard": 3.6, "value": 120.0, "color": Color(0.30, 0.58, 0.90, 0.80) },
]
const LAYERS := 4

# Tools. tier: hardest material it can remove. rate: m3/s at level 1 on hardness 1.
# mode: "scrape" (top layer), "crack" (hard ice breaks into slabs), "melt" (continuous at range),
# "drill" (cuts every layer at once).
const TOOLS := [
	{ "id": "scraper", "name": "Ice Scraper", "cost": 0, "tier": 1, "rate": 0.10, "radius": 0.6, "reach": 0.9, "mode": "scrape",
		"desc": "A plastic windshield scraper. Clears powder snow, slowly." },
	{ "id": "shovel", "name": "Snow Shovel", "cost": 40, "tier": 2, "rate": 0.26, "radius": 0.85, "reach": 1.1, "mode": "scrape",
		"desc": "Moves powder and packed snow. A real upgrade." },
	{ "id": "hammer", "name": "Ice Hammer", "cost": 300, "tier": 3, "rate": 0.40, "radius": 1.0, "reach": 1.1, "mode": "crack",
		"desc": "Cracks thin ice into slabs. Also handles snow." },
	{ "id": "pick", "name": "Ice Pick", "cost": 1600, "tier": 4, "rate": 0.55, "radius": 0.8, "reach": 1.0, "mode": "crack",
		"desc": "Breaks even thick ice. Small but brutal." },
	{ "id": "heatgun", "name": "Heat Gun", "cost": 4500, "tier": 4, "rate": 0.85, "radius": 1.3, "reach": 2.4, "mode": "melt",
		"desc": "Melts every kind of ice from a distance." },
	{ "id": "drill", "name": "Power Drill", "cost": 14000, "tier": 4, "rate": 2.2, "radius": 0.9, "reach": 1.0, "mode": "drill",
		"desc": "Bores through every layer at once." },
]
const TOOL_MAX_LEVEL := 12

# Global upgrades. kind "level" = repeatable with growing cost; kind "special" = one-time game changer.
const UPGRADES := [
	{ "id": "backpack", "name": "Bigger Backpack", "kind": "level", "base": 30, "growth": 1.55, "max": 25, "desc": "+40% backpack capacity" },
	{ "id": "speed", "name": "Insulated Boots", "kind": "level", "base": 60, "growth": 1.7, "max": 10, "desc": "+8% walking speed" },
	{ "id": "value", "name": "Crystal Refining", "kind": "level", "base": 120, "growth": 1.75, "max": 30, "desc": "+15% crystal value" },
	{ "id": "yield", "name": "Collection Efficiency", "kind": "level", "base": 90, "growth": 1.7, "max": 20, "desc": "+10% crystals from every scoop" },
	{ "id": "power", "name": "Tool Power", "kind": "level", "base": 150, "growth": 1.8, "max": 20, "desc": "+20% removal speed for every tool" },
	{ "id": "luck", "name": "Treasure Sense", "kind": "level", "base": 200, "growth": 1.8, "max": 15, "desc": "More gems pop out of the ice, and buried treasure twinkles from further away" },
	{ "id": "uplink", "name": "Crystal Uplink", "kind": "special", "cost": 2500, "desc": "A full backpack beams itself to the Converter (80% value). No more walking back." },
	{ "id": "chain", "name": "Chain Reaction", "kind": "special", "cost": 6000, "desc": "Breaking ice sends cracks into the ice around it." },
	{ "id": "aura", "name": "Heat Aura", "kind": "special", "cost": 9000, "desc": "Your suit melts ice around you as you walk." },
	{ "id": "deep", "name": "Deep Strike", "kind": "special", "cost": 20000, "desc": "Every tool removes two layers at once." },
]

# Snowplow and heaters
const PLOW_COST := 2500
const PLOW_UPGRADES := [
	{ "id": "plow_width", "name": "Wider Blade", "base": 600, "growth": 1.7, "max": 8, "desc": "+0.4 m blade width" },
	{ "id": "plow_engine", "name": "Engine Tune", "base": 500, "growth": 1.7, "max": 8, "desc": "+12% driving speed" },
	{ "id": "plow_power", "name": "Blade Power", "base": 900, "growth": 2.0, "max": 8, "desc": "Clears faster. Level 3 cuts thin ice, level 6 thick ice" },
	{ "id": "plow_cargo", "name": "Cargo Hopper", "base": 400, "growth": 1.6, "max": 15, "desc": "+50% cargo capacity" },
]
const HEATER_BASE_COST := 900
const HEATER_COST_GROWTH := 1.9
const HEATER_MAX := 6
const HEATER_UPGRADES := [
	{ "id": "heat_radius", "name": "Heat Radius", "base": 700, "growth": 1.75, "max": 10, "desc": "+0.6 m melting radius for all heaters" },
	{ "id": "heat_rate", "name": "Burner Output", "base": 800, "growth": 1.75, "max": 12, "desc": "+30% melting speed" },
	{ "id": "heat_tank", "name": "Steam Tank", "base": 400, "growth": 1.6, "max": 10, "desc": "+60% crystal tank size" },
	{ "id": "pipeline", "name": "Pipeline", "kind": "special", "cost": 5000, "desc": "Heaters send crystals straight to the Converter." },
]

# Discoveries. reward: money; bonus: permanent effect id; rare: fancier reveal.
const DISCOVERIES := {
	"mailbox": { "name": "Red Mailbox", "reward": 25, "desc": "Still full of holiday cards.", "rare": false },
	"gnome": { "name": "Garden Gnome", "reward": 40, "desc": "He has seen things.", "rare": false },
	"bicycle": { "name": "Red Bicycle", "reward": 60, "desc": "A kid's bike with streamers.", "rare": false },
	"hydrant": { "name": "Fire Hydrant", "reward": 50, "desc": "Frozen solid, of course.", "rare": false },
	"doghouse": { "name": "Doghouse", "reward": 120, "desc": "Nobody home. Good.", "rare": false },
	"grill": { "name": "Patio Grill", "reward": 150, "desc": "Last cookout of the summer.", "rare": false },
	"sedan": { "name": "Family Sedan", "reward": 450, "desc": "Keys still in the ignition.", "rare": false },
	"pickup": { "name": "Old Pickup", "reward": 600, "desc": "Rusty, trusty.", "rare": false },
	"icecream": { "name": "Ice Cream Truck", "reward": 900, "desc": "The irony is not lost on anyone.", "rare": false },
	"slide": { "name": "Playground Slide", "reward": 300, "desc": "Even more slippery than usual.", "rare": false },
	"swings": { "name": "Swing Set", "reward": 260, "desc": "The chains are icicles.", "rare": false },
	"fountain": { "name": "Stone Fountain", "reward": 700, "desc": "It will flow again.", "rare": false },
	"hottub": { "name": "Hot Tub", "reward": 500, "desc": "Not so hot anymore.", "rare": false },
	"statue": { "name": "Founder's Statue", "reward": 1200, "desc": "The town founder, mid-wave.", "rare": false },
	"ring": { "name": "Gold Ring", "reward": 800, "desc": "Engraved: 'Forever'.", "rare": true, "bonus": "value10" },
	"watch": { "name": "Pocket Watch", "reward": 650, "desc": "Stopped at 11:59.", "rare": true, "bonus": "speed10" },
	"coinjar": { "name": "Coin Jar", "reward": 1500, "desc": "Someone's vacation fund.", "rare": false },
	"necklace": { "name": "Diamond Necklace", "reward": 2500, "desc": "It catches every bit of light.", "rare": true, "bonus": "value10" },
	"radio": { "name": "Vintage Radio", "reward": 700, "desc": "It still plays. Barely.", "rare": true, "bonus": "yield10" },
	"chest": { "name": "Treasure Chest", "reward": 5000, "desc": "Who buries a chest in the suburbs?", "rare": true },
	"fossil": { "name": "Trilobite Fossil", "reward": 3000, "desc": "Older than the ice. Much older.", "rare": true, "bonus": "luck" },
	"shard": { "name": "Strange Ice Shard", "reward": 8000, "desc": "It is warm to the touch.", "rare": true, "bonus": "value25" },
	"trophy": { "name": "Golden Trophy", "reward": 1800, "desc": "Neighbourhood bake-off champion.", "rare": true },
	"snowmobile": { "name": "Snowmobile", "reward": 1100, "desc": "Finally, the right vehicle for the job.", "rare": false },
	# Region 2: Industrial District
	"forklift": { "name": "Forklift", "reward": 9000, "desc": "Rated for three tonnes of ice.", "rare": false },
	"container": { "name": "Shipping Container", "reward": 12000, "desc": "Full of... more snow globes.", "rare": false },
	"crane": { "name": "Tower Crane", "reward": 30000, "desc": "Frozen mid-lift.", "rare": false },
	"excavator": { "name": "Excavator", "reward": 26000, "desc": "Someone tried digging out. Didn't work.", "rare": false },
	"generator": { "name": "Diesel Generator", "reward": 18000, "desc": "It powers up the whole district.", "rare": true, "bonus": "yield10" },
	"safe": { "name": "Factory Safe", "reward": 45000, "desc": "Payroll, frozen since the winter came.", "rare": true },
	"robot": { "name": "Assembly Robot", "reward": 35000, "desc": "Its arm points north.", "rare": true, "bonus": "power20" },
	"truck": { "name": "Semi Truck", "reward": 22000, "desc": "Eighteen wheels of ice.", "rare": false },
	"barrels": { "name": "Fuel Barrels", "reward": 8000, "desc": "Thankfully still sealed.", "rare": false },
	"core": { "name": "Thermal Core", "reward": 90000, "desc": "Humming with ancient heat. The winter has a source.", "rare": true, "bonus": "value25" },
}

const BONUS_TEXT := {
	"value10": "+10% crystal value", "value25": "+25% crystal value", "speed10": "+10% move speed",
	"yield10": "+10% crystals collected", "luck": "More treasure pops", "power20": "+20% tool power",
}

# Optional objectives, shown one at a time. kind/target are checked by Game.
const OBJECTIVES := [
	{ "text": "Scrape some snow with your Ice Scraper", "kind": "collected", "target": 15, "reward": 10 },
	{ "text": "Sell crystals at the Converter", "kind": "sold", "target": 1, "reward": 15 },
	{ "text": "Buy the Snow Shovel", "kind": "tool", "target": "shovel", "reward": 20 },
	{ "text": "Uncover your first discovery", "kind": "discoveries", "target": 1, "reward": 50 },
	{ "text": "Upgrade your backpack", "kind": "upgrade", "target": "backpack", "reward": 40 },
	{ "text": "Thaw 10% of the Frozen Suburb", "kind": "region", "target": 0.10, "reward": 150 },
	{ "text": "Buy the Ice Hammer", "kind": "tool", "target": "hammer", "reward": 150 },
	{ "text": "Place a Heater", "kind": "heaters", "target": 1, "reward": 300 },
	{ "text": "Buy the Snowplow", "kind": "plow", "target": 1, "reward": 400 },
	{ "text": "Uncover 10 discoveries", "kind": "discoveries", "target": 10, "reward": 1000 },
	{ "text": "Thaw 50% of the Frozen Suburb", "kind": "region", "target": 0.50, "reward": 2500 },
	{ "text": "Buy the Heat Gun", "kind": "tool", "target": "heatgun", "reward": 2000 },
	{ "text": "Thaw the whole Frozen Suburb", "kind": "region", "target": 1.0, "reward": 10000 },
	{ "text": "Uncover 25 discoveries", "kind": "discoveries", "target": 25, "reward": 15000 },
	{ "text": "Thaw 50% of the Industrial District", "kind": "region2", "target": 0.50, "reward": 60000 },
	{ "text": "Thaw the Industrial District", "kind": "region2", "target": 1.0, "reward": 250000 },
]

func tool_index(id: String) -> int:
	for i in TOOLS.size():
		if TOOLS[i].id == id:
			return i
	return -1

func find_upgrade(list: Array, id: String) -> Dictionary:
	for u in list:
		if u.id == id:
			return u
	return {}
