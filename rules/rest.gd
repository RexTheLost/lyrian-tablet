class_name Rest
extends RefCounted
## Rest and food (rulebook "Food and Rest", the kits' rest actions) and buying / selling at an NPC
## vendor. Pure rules: the GM tools apply the results to the tokens and sheets.
##   Rest: HP back = Toughness x 1 (floor), x 2 (camp, basic rooms), x 3 (luxury). A Camping Kit makes
##   it a camp. Each character takes one rest action. Eating: a ration or a cooked meal gives 2 mana
##   (a gourmet meal with a stock also its food buff), Trail Mix 1; 40 food units (or a ration) a day
##   keeps starvation away. A day without: a level of starvation (-1 to every stat, -5 burden limit).

const ACCOMMODATION := {"floor": 1, "camp": 2, "luxury": 3}
const ACTIONS := {
	"none": "No rest action",
	"medical": "Medical Kit: heal yourself or an ally for their Toughness + 5",
	"camping": "Camping Kit: a comfortable camp for the party (x2 Toughness)",
	"cook": "Culinary Kit: cook for the party (40 food units each, 2 mana; stocks make it gourmet)",
	"surgery": "Surgery Kit: negate one injury (Medicine DC 15, needs 5 Medicine)",
	"artificer": "Artificer's Kit: patch an artifice or make a shell (Magical Fuel)",
	"patching": "Equipment Patching Kit: patch broken equipment",
	"sweet_dreams": "Sweet Dreams: an ally heals 5 + Toughness after their rest",
	"trail_mix": "Trail Mix: 5 servings (20 food units each, 1 mana)",
	"make_shell": "Artificer's Kit / Shell Converter: make a Small Shell (Magical Fuel)",
}
## PRIVATE BUILD (inventory): a shell made at rest costs "its cost in Magical Fuel" (item texts). The
## texts give no number: GUESS = its 50 Clim price as 50 units. One place to change it.
const SHELL_FUEL := 50
## What a stock flavour (a culinary mod on a crafted stock) gives as a food buff.
const STOCKS := {"Mushroom Stock": {"focus": 1}, "Meaty Stock": {"power": 1}, "Fish Stock": {"toughness": 1},
	"Vegetable Stock": {"agility": 1}, "Spicy Stock": {"crafting": 1}, "Herbal Stock": {"gathering": 1}}


static func needs_item(action: String) -> String:
	return {"medical": "medical-kit", "camping": "camping-kit", "cook": "culinary-kit", "surgery": "surgery-kit",
		"artificer": "artificer-s-kit", "patching": "equipment-patching-kit"}.get(action, "")


static func has_item(sheet: Dictionary, id: String) -> bool:
	if id == "":
		return true
	var its: Dictionary = sheet.get("items", {}) if typeof(sheet.get("items")) == TYPE_DICTIONARY else {}
	for k in its:
		if str(k) == id or str(k).begins_with(id) or ("advanced-" + id) == str(k):
			if int(its[k]) > 0:
				return true
	return false


## HP a character gets back from the rest.
static func rest_hp(toughness: int, accommodation: String, tireless: bool, hibernate: bool, night: bool) -> int:
	var m := int(ACCOMMODATION.get(accommodation, 1))
	if tireless:
		m = maxi(m, 2)        # Tireless Undead: always counts as rested
	return toughness * m + (toughness if hibernate and night else 0)


## The food buff of a gourmet meal: the crafted stock's flavours (Stir Layered Flavors: two).
static func stock_buff(sheet: Dictionary) -> Dictionary:
	var mods := []
	for cr in sheet.get("crafted", []):
		if str(cr.get("item", "")) == "gourmet-cooking-stock":
			mods.append_array(cr.get("mods", []))
	return stock_buff_mods(mods)


## PRIVATE BUILD (inventory): the buff from the mods of the stock copies actually used.
static func stock_buff_mods(mods: Array) -> Dictionary:
	var out := {}
	for m in mods:
		for k in STOCKS:
			if str(m).begins_with(k):
				for s in STOCKS[k]:
					out[s] = 1
	return out


## Starvation after a day: {starvation, hungry_days}. Ruminant Metabolism: the first day is free.
static func day_end(ate: bool, starvation: int, hungry_days: int, ruminant: bool) -> Dictionary:
	if ate:
		return {"starvation": 0, "hungry_days": 0}
	var hd := hungry_days + 1
	if ruminant and hd <= 1:
		return {"starvation": starvation, "hungry_days": hd}
	return {"starvation": starvation + 1, "hungry_days": hd}


# ---------------------------------------------------------------- the vendor

## Price of n of an item: its official cost; 5+ of the same: -10% (Bulk Orders); Overcharge and
## Discount: -5% when buying.
static func buy_price(cost: int, n: int, bulk: bool, discount: bool) -> int:
	var p := float(cost * n)
	if bulk and n >= 5:
		p *= 0.9
	if discount:
		p *= 0.95
	return int(round(p))


## Selling to a vendor: half the cost (+10% with Overcharge and Discount).
## ASSUMPTION: the rulebook gives no item resale price; half is the usual vendor rule.
static func sell_price(cost: int, n: int, discount: bool) -> int:
	var p := float(cost * n) * 0.5
	if discount:
		p *= 1.1
	return int(round(p))
