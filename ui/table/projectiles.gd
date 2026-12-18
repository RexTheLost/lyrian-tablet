extends RefCounted
## PRIVATE PROTOTYPE (equip on mini, priority 4, 2026-12-11; not the author's code). Flying objects on the
## table when an attack or spell resolves: arrows, crossbow bolts, bullets (with a muzzle flash), thrown
## weapons (the weapon's own hand part flies), thrown flasks (an arc, then a splash in the flask's colour)
## and spell bolts (a glowing ball per element; area spells burst at the aim).
##
## ONLY A PICTURE. Nothing here reads or writes the rules' state: the table works out the shot from the
## attack (shot_for_attack / shot_for_ability, pure functions of the weapon and the ability), then
## launch() puts a short-lived node under the map that frees itself (well under a second of flight).
## With minis off the table never calls launch(); the attack resolves exactly the same either way.
##
## Shapes: the pack's fx/ files (arrow, bolt, bullet, spell_core, splash_ring: origin at the tip, flying
## along +Z) and its hand-part stills for thrown weapons and flasks; plain Godot meshes when a pack
## does not have them. Particles are CPUParticles3D (cheap, and they work on every renderer).

const FLIGHT := {"arrow": 0.34, "bolt": 0.28, "bullet": 0.16, "thrown": 0.42, "flask": 0.5, "spell": 0.4, "stone": 0.3}
const ARC := {"arrow": 0.05, "bolt": 0.02, "bullet": 0.0, "thrown": 0.06, "flask": 0.13, "spell": 0.03, "stone": 0.06}
const LINGER := 0.45          # the splash / burst after landing
const MAX_LIFE := 1.0         # flight + linger, never more (the tests hold it to this)

## Splash colours of the throwables, by what is inside.
const SPLASH := {
	"fire": Color(1.0, 0.45, 0.1), "ice": Color(0.65, 0.88, 1.0), "smoke": Color(0.55, 0.55, 0.58),
	"web": Color(0.95, 0.95, 0.92), "glue": Color(0.95, 0.9, 0.6), "acid": Color(0.45, 0.95, 0.25),
	"ink": Color(0.18, 0.08, 0.3), "flash": Color(1.0, 1.0, 0.8), "net": Color(0.72, 0.6, 0.4),
	"grapeshot": Color(0.4, 0.4, 0.42), "water": Color(0.3, 0.6, 1.0), "blast": Color(0.95, 0.6, 0.25),
	# throws round (2026-12-11): the other thrown things
	"stone": Color(0.55, 0.52, 0.48), "ghost": Color(0.75, 0.85, 1.0), "potion": Color(1.0, 0.45, 0.65), "banana": Color(1.0, 0.88, 0.3),
	"pie": Color(1.0, 0.95, 0.85), "oil": Color(0.45, 0.32, 0.12), "pepper": Color(0.85, 0.15, 0.1), "glass": Color(0.8, 0.9, 0.85),
}
## Flask item -> what splashes. The Elemental Mixture takes the element chosen when it is thrown.
const FLASKS := {
	"flame-oil-flask": "fire", "ice-flask": "ice", "smoke-flask": "smoke", "web-flask": "web",
	"sticky-glue-flask": "glue", "corrosive-flask": "acid", "inky-oil-flask": "ink", "flashbang-flask": "flash",
	"netting-flask": "net", "grapeshot-flask": "grapeshot", "water-balloon": "water", "breaching-flask": "blast",
	"elemental-mixture-flask": "",
	"portable-wall": "stone",                  # (throws round) a handful of rock-like objects
}
## Items that fly only when used on someone else (Ghost Elixir is drunk, or thrown at an incorporeal creature).
const THROWN_WHEN_ON_OTHERS := {"ghost-elixir": "ghost"}
## Abilities that throw something (throws round, 2026-12-11; THROWS-AUDIT.md Part A): what flies, and the technique.
##   tech: "lob" = overhand lob beyond 10 ft, underhand within; "under" = always underhand; "weapon" = the held weapon's own throw.
const THROW_ABILITIES := {
	"bottle-toss": {"splash": "glass", "tech": "lob"}, "pie-toss": {"splash": "pie", "tech": "lob"},
	"banana-peel": {"splash": "banana", "tech": "under"}, "en-dama": {"splash": "smoke", "tech": "under"},
	"flash-bomb": {"splash": "flash", "tech": "lob"}, "oil-slick": {"splash": "oil", "tech": "lob"},
	"pepper-spray": {"splash": "pepper", "tech": "under"}, "throw-potion": {"splash": "potion", "tech": "lob"},
	"doctor-jekyll": {"splash": "potion", "tech": "lob", "on_others": true},
	"kage-shuriken-no-jutsu": {"tech": "weapon"}, "kibaku-fuda-shuriken": {"tech": "weapon"}, "silentium": {"tech": "weapon"},
	"stab---throw": {"tech": "weapon"},
}
## How far the underhand toss is used (THROWS-AUDIT.md T4u): 10 ft or less.
const UNDERHAND_FT := 10
## Hand parts whose point is on the still's +Y (pommel) side: our spear and the javelin (its head is on the pommel side of the fist).
const POINT_PLUS_Y := ["spear"]
## Thrown parts that fly point first (a knife from a locked wrist, a javelin); the rest turn end over end.
const POINT_FIRST := ["dagger", "spear", "sword", "sword_light", "rapier", "katana", "sword_long", "wand", "staff", "whip"]
## Spell colours by element (DamageTypes main types and the common subtypes).
const ELEMENT := {
	"fire": Color(1.0, 0.42, 0.08), "frost": Color(0.6, 0.88, 1.0), "ice": Color(0.6, 0.88, 1.0),
	"lightning": Color(1.0, 0.95, 0.45), "earth": Color(0.62, 0.45, 0.22), "acid": Color(0.45, 0.95, 0.25),
	"water": Color(0.25, 0.55, 1.0), "wind": Color(0.7, 1.0, 0.8), "holy": Color(1.0, 0.92, 0.55),
	"light": Color(1.0, 0.95, 0.7), "dark": Color(0.45, 0.15, 0.6), "necrotic": Color(0.35, 0.5, 0.25),
	"arcane": Color(0.78, 0.4, 1.0), "astra": Color(0.35, 0.75, 1.0), "poison": Color(0.5, 0.85, 0.2),
	"physical": Color(0.9, 0.9, 0.95),
}
## Guns that fire a bullet (and flash at the muzzle); the rest of the ranged weapons below.
const GUNS := ["pistol", "musket", "sniper", "shotgun", "cannon", "refractor", "stun-gun"]

const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")

static var _shapes := {}      # "dir|file" -> PackedScene (made once, instanced per shot)


# ---------------------------------------------------------------- what flies (pure: the rules are not touched)

## The shot for a basic attack (or an opportunity attack): {} for melee.
## kind = the table's attack kind ("light", "heavy", "thrown_light", "rock", "opp_light"...); w = the weapon.
static func shot_for_attack(kind: String, w: Dictionary) -> Dictionary:
	var base := kind.trim_prefix("opp_")
	var id := str(w.get("item_id", ""))
	var nm := str(w.get("name", "")).to_lower()
	if base == "rock":
		return {"kind": "stone"}
	var thrown := base.begins_with("thrown") or (bool(w.get("ranged", false)) and (w.has("switch_slot") or str(w.get("group", "")) == "Set of Missiles"))
	if thrown:
		return {"kind": "thrown", "item": id}
	if not bool(w.get("ranged", false)):
		return {}
	return _ranged(id, nm, str(w.get("dtype", "")))


static func _ranged(id: String, nm: String, dtype := "") -> Dictionary:
	var key := id if id != "" else nm
	if key.contains("crossbow"):
		return {"kind": "bolt", "item": id}
	if key.contains("bow"):
		return {"kind": "arrow", "item": id}
	for g in GUNS:
		if key.contains(g):
			return {"kind": "bullet", "item": id, "flash": true, "big": key.contains("cannon")}
	if key.contains("sling"):
		return {"kind": "stone", "item": id}
	if key.contains("wand") or key.contains("staff"):
		return {"kind": "spell", "element": dtype if dtype != "" else "arcane"}
	return {"kind": "arrow", "item": id}       # any other ranged weapon: a plain missile


## The shot for an ability. spell: a Spell; is_attack: an attack ability (it uses the weapon);
## area: it was aimed at an area; dtype: its damage type (the element chosen, for a flask too);
## item: the item id when an item is used (flasks); kind: the attack kind its weapon uses.
static func shot_for_ability(spell: bool, is_attack: bool, area: bool, dtype: String, w: Dictionary, item := "", on_others := true, ability_id := "") -> Dictionary:
	if item != "" and THROWN_WHEN_ON_OTHERS.has(item):
		return {"kind": "flask", "item": item, "splash": THROWN_WHEN_ON_OTHERS[item], "area": area} if (on_others or area) else {}
	if item == "" and THROW_ABILITIES.has(ability_id):
		var ta: Dictionary = THROW_ABILITIES[ability_id]
		if str(ta.tech) == "weapon":
			var ws := shot_for_attack("thrown_light", w)
			if area:
				ws.area = true
			return ws
		if not on_others and not area:
			return {}
		return {"kind": "flask", "item": "", "splash": str(ta.splash), "area": area, "ability": ability_id}
	if item != "":
		if not FLASKS.has(item):
			return {}                              # potions, elixirs, poisons: nothing flies
		var sp := str(FLASKS[item])
		if sp == "":
			sp = _splash_for_element(dtype)
		return {"kind": "flask", "item": item, "splash": sp, "area": area}
	if not on_others and not area:
		return {}
	if spell:
		var el := DamageTypes.main_of(dtype) if dtype != "" else "arcane"
		var sub := dtype.to_lower().get_slice("(", 1).trim_suffix(")") if dtype.contains("(") else ""
		if ELEMENT.has(sub):
			el = sub
		return {"kind": "spell", "element": el if el != "" else "arcane", "area": area}
	if is_attack:
		var s := shot_for_attack("light", w)
		if not s.is_empty() and area:
			s.area = true
		return s
	return {}


static func _splash_for_element(dtype: String) -> String:
	var el := DamageTypes.main_of(dtype) if dtype != "" else ""
	match el:
		"fire":
			return "fire"
		"frost":
			return "ice"
		"water":
			return "water"
		"earth":
			return "acid"
		"lightning":
			return "flash"
		"dark":
			return "ink"
	return "blast"


static func color_of(shot: Dictionary) -> Color:
	match str(shot.get("kind", "")):
		"flask":
			return SPLASH.get(str(shot.get("splash", "")), SPLASH.blast)
		"spell":
			return ELEMENT.get(str(shot.get("element", "")), ELEMENT.arcane)
		"bullet":
			return Color(1.0, 0.8, 0.4)
	return Color(0.9, 0.9, 0.9)


## The hand part a thrown shot shows ("" for flasks and stones).
static func part_of(shot: Dictionary) -> String:
	var id := str(shot.get("item", ""))
	return str(MiniEquip.ITEM_PART.get(id, "dagger")) if str(shot.get("kind", "")) == "thrown" else ""


## How it flies (THROWS-AUDIT.md Part B): "point" = point first, along the path (arrows, bolts, bullets, knives, javelins);
## "spin" = end over end (axes, hammers, pickaxes, sickles, two-handed weapons); "tumble" = a flask turning slowly; "straight" = a stone.
static func flight_style(shot: Dictionary) -> String:
	match str(shot.get("kind", "")):
		"thrown":
			return "point" if part_of(shot) in POINT_FIRST else "spin"
		"flask":
			return "tumble"
		"stone", "spell":
			return "straight"
	return "point"


## Which hand lets it go, from the clip the mini plays ("R", "L" or "both"). His bow clip holds the bow
## in the LEFT hand (the arrow leaves from the bow); a clip ending in _L is the mirror.
static func hand_for(shot: Dictionary, clip: String) -> String:
	# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): a shield-guard copy ("..._L_G", see MiniAssembler._arm_keep) is still the left hand's
	var mirrored := clip.trim_suffix("_G").ends_with("_L")
	var k := str(shot.get("kind", ""))
	if k == "arrow":
		return "R" if mirrored else "L"
	if k == "spell" and (clip.contains("Cast_Area") or clip.contains("Cast_Bolt_2H") or clip.contains("Cast_Self") or clip.contains("Cast_Channel")):
		return "both"
	return "L" if mirrored else "R"


## How far in front of the hand it starts (the barrel's end, the bow, the fingers), in body units.
static func muzzle_of(shot: Dictionary) -> float:
	var id := str(shot.get("item", ""))
	match str(shot.get("kind", "")):
		"bullet":
			return 0.55 if (id.contains("musket") or id.contains("sniper") or id.contains("shotgun--two") or id.contains("lens") or id.contains("cannon")) else 0.2
		"bolt":
			return 0.3
		"spell":
			return 0.06
	return 0.03


## Seconds into the clip when the thing leaves the hand (the release keys of our own moves).
static func release_of(clip: String) -> float:
	# ranged holds (2026-12-13): Bow_Draw, Rifle_Shot and Pistol_Shot let go on their own release keys
	for pair in [["Bow_Draw", 0.875], ["Rifle_Shot", 0.5], ["Pistol_Shot", 0.4583], ["Bow_Shot", 0.86], ["Shot_2H", 0.46], ["Gun_Shot", 0.43], ["Throw_Under", 0.38], ["Attack_Sling", 0.67], ["Throw", 0.46], ["Cast_Bolt_2H", 0.51],
			["Cast_Bolt", 0.51], ["Cast_Area", 0.87], ["Cast_Self", 0.8], ["Cast_Channel", 0.58], ["Cast_Rear", 0.5]]:
		if clip.contains(str(pair[0])):
			return float(pair[1])
	return 0.12 if clip == "" else 0.35


# ---------------------------------------------------------------- the picture

## A point on a mini's hand (world space), or Vector3.INF when the mini has no such bone.
static func hand_point(mini: Node3D, side: String) -> Vector3:
	var sk := _skeleton(mini)
	if sk == null:
		return Vector3.INF
	if side == "both":
		var a := hand_point(mini, "R")
		var b := hand_point(mini, "L")
		return Vector3.INF if a == Vector3.INF or b == Vector3.INF else (a + b) * 0.5
	var want := side.to_lower()
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i).to_lower()
		if n.contains("wrist") and (n.ends_with("." + want) or n.ends_with("_" + want)):
			return sk.global_transform * sk.get_bone_global_pose(i).origin
	return Vector3.INF


static func _skeleton(n: Node) -> Skeleton3D:
	if n == null:
		return null
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _skeleton(c)
		if s:
			return s
	return null


## Starts one flying object under `parent` from `from` to `to` (world space). `size` = the shooter's
## mini scale (1 cell tall = about 1). Returns the node (it frees itself after MAX_LIFE at most).
static func launch(parent: Node3D, from: Vector3, to: Vector3, shot: Dictionary, pack_dir := "", size := 1.0, ground_y := NAN) -> Node3D:
	var k := str(shot.get("kind", ""))
	if not FLIGHT.has(k) or parent == null:
		return null
	var root := Node3D.new()
	root.name = "Shot_" + k
	root.set_meta("shot", shot)
	parent.add_child(root)
	root.global_position = from
	var col := color_of(shot)
	var body := _body_for(k, shot, pack_dir, size, col)
	root.add_child(body)
	var dist := from.distance_to(to)
	var t_fly: float = minf(0.55, FLIGHT[k] * clampf(0.6 + dist / 8.0, 0.7, 1.4))
	var arc: float = ARC[k] * dist
	if k == "bullet":
		_flash(parent, from, to, size, bool(shot.get("big", false)))
	if k == "spell":
		body.add_child(_trail(col, size))
	var style := flight_style(shot)
	var spin := style in ["spin", "tumble"]
	var turns := 1.5 if style == "spin" else 0.8
	var tw := root.create_tween()
	tw.tween_method(func(p: float):
		var pos := from.lerp(to, p) + Vector3.UP * arc * 4.0 * p * (1.0 - p)
		var nxt := from.lerp(to, minf(p + 0.02, 1.0)) + Vector3.UP * arc * 4.0 * minf(p + 0.02, 1.0) * (1.0 - minf(p + 0.02, 1.0))
		root.global_position = pos
		var d := nxt - pos
		if d.length() > 0.0001 and not spin:
			root.global_basis = Basis.looking_at(-d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.99 else Vector3.FORWARD)
		elif spin:
			var flat := Vector3(to.x - from.x, 0, to.z - from.z)
			if flat.length() > 0.001:
				# end over end in the throwing plane (axes, hammers, two-handed weapons; a flask tumbles slower)
				root.global_basis = Basis.looking_at(-flat.normalized(), Vector3.UP).rotated(Vector3.UP.cross(flat.normalized()).normalized(), -p * TAU * turns)
		, 0.0, 1.0, t_fly)
	var landed := func():
		body.visible = false
		if k == "flask" or k == "spell":
			_burst(parent, to, col, size, k == "flask" or bool(shot.get("area", false)), str(shot.get("splash", "")), ground_y)
	tw.tween_callback(landed)
	tw.tween_interval(0.05)
	tw.tween_callback(root.queue_free)
	root.set_meta("life", t_fly + 0.05)
	return root


static func _body_for(k: String, shot: Dictionary, pack_dir: String, size: float, col: Color) -> Node3D:
	var n: Node3D = null
	match k:
		"arrow", "bolt":
			var sh := _shape(pack_dir, "fx/%s.glb" % k, {"metal": Color(0.62, 0.64, 0.68), "wood": Color(0.5, 0.36, 0.2), "cloth3": Color(0.92, 0.9, 0.85), "leather": Color(0.35, 0.22, 0.12)})
			if sh == null:
				sh = _rod(0.30 if k == "arrow" else 0.17, 0.006, Color(0.5, 0.36, 0.2))
			n = Node3D.new()
			sh.scale = Vector3(1.8, 1.8, 1.6)                # (a real arrow is a hair at table size: shown thicker)
			n.add_child(sh)
			var wake := _rod(0.35, 0.006, Color(1, 1, 1, 0.45), true)      # a faint streak behind it
			wake.position.z -= 0.3 if k == "arrow" else 0.16
			n.add_child(wake)
		"bullet":
			n = Node3D.new()
			var b := _shape(pack_dir, "fx/bullet.glb", {"metal": Color(0.75, 0.7, 0.55)})
			n.add_child(b if b else _ball(0.008, Color(0.75, 0.7, 0.55), false))
			var streak := _rod(0.22, 0.007, Color(1.0, 0.85, 0.5), true)   # a short tracer so the eye can follow it
			n.add_child(streak)
			if bool(shot.get("big", false)):
				n.scale = Vector3.ONE * 3.0
		"stone":
			n = _ball(0.018, Color(0.5, 0.48, 0.45), false)
		"spell":
			n = Node3D.new()
			var core := _shape(pack_dir, "fx/spell_core.glb", {"glow": col}, true)
			if core:
				core.scale = Vector3.ONE * 6.0
				n.add_child(core)
			else:
				n.add_child(_ball(0.09, col, true))
			var halo := _ball(0.15, Color(col, 0.3), true)
			n.add_child(halo)
		"thrown":
			var still := _item_still(pack_dir, str(shot.get("item", "")), "dagger")
			if still == null:
				still = _rod(0.2, 0.01, Color(0.66, 0.68, 0.72))
			elif flight_style(shot) == "point":
				# the still's grip is at its origin, the pommel along +Y: turn it so the point leads along +Z (the flight)
				still.rotation.x = PI / 2 if part_of(shot) in POINT_PLUS_Y else -PI / 2
			else:
				still.rotation.x = -PI / 2          # an axe or hammer leaves the hand head-first, then turns end over end
			n = Node3D.new()
			n.add_child(still)
		"flask":
			n = _item_still(pack_dir, "", "flask", {"gem": col})
			if n == null:
				n = _ball(0.03, col, false)
	n.scale *= size
	return n


## The hand part's still for a thrown item (the weapon itself flies), recoloured where asked.
static func _item_still(pack_dir: String, item_id: String, fallback_part: String, tint := {}) -> Node3D:
	var part := fallback_part
	if item_id != "":
		var p := str(MiniEquip.ITEM_PART.get(item_id, ""))
		if p != "":
			part = p
	var f := "item/%s.glb" % part
	var cols := {"metal": Color(0.66, 0.68, 0.72), "leather": Color(0.42, 0.27, 0.16), "wood": Color(0.49, 0.35, 0.21), "gem": Color(0.25, 0.56, 0.82), "bone": Color(0.56, 0.54, 0.5)}
	for key in tint:
		cols[key] = tint[key]
	return _shape(pack_dir, f, cols)


## A pack shape (cached), its colour areas (materials "rg_<area>") painted. Null when the pack lacks it.
static func _shape(pack_dir: String, file: String, cols: Dictionary, glow := false) -> Node3D:
	if pack_dir == "":
		return null
	var key := pack_dir + "|" + file
	if not _shapes.has(key):
		var p := pack_dir.path_join(file)
		var made: PackedScene = null
		if FileAccess.file_exists(p):
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_file(p, st) == OK:
				var top := doc.generate_scene(st) as Node3D
				if top:
					for c in top.find_children("*", "", true, false):
						c.owner = top
					made = PackedScene.new()
					if made.pack(top) != OK:
						made = null
					top.free()
		_shapes[key] = made
	var tpl: PackedScene = _shapes[key]
	if tpl == null:
		return null
	var n := tpl.instantiate() as Node3D
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var painted := m.mesh.duplicate() as Mesh      # (materials on the mesh copy, not as overrides)
		for s in painted.get_surface_count():
			var nm := ""
			var src := painted.surface_get_material(s)
			if src:
				nm = src.resource_name.trim_prefix("rg_")
			var mat := StandardMaterial3D.new()
			mat.albedo_color = cols.get(nm, Color(0.7, 0.7, 0.7))
			mat.roughness = 0.6
			if glow or nm == "glow":
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.emission_enabled = true
				mat.emission = mat.albedo_color
			painted.surface_set_material(s, mat)
		m.mesh = painted
	return n


static func _mat(col: Color, glow: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if glow:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.emission_enabled = true
		mat.emission = Color(col, 1.0)
	if col.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


static func _ball(r: float, col: Color, glow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = _mat(col, glow)
	return mi


## A thin rod lying along -Z from the origin (the tip at the origin, like the pack's fx shapes).
static func _rod(length: float, r: float, col: Color, glow := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r * (0.3 if glow else 1.0)
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = cm
	mi.rotation.x = -PI / 2
	mi.position.z = -length * 0.5
	mi.material_override = _mat(col, glow)
	return mi


static func _particles(col: Color, amount: int, life: float, speed: float, r: float, one_shot := true) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.direction = Vector3.UP
	p.spread = 180.0 if one_shot else 25.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -1.5, 0) if one_shot else Vector3.ZERO
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.0
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 6
	sm.rings = 3
	p.mesh = sm
	p.material_override = _mat(col, true)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col, 1.0))
	ramp.set_color(1, Color(col, 0.0))
	p.color_ramp = ramp
	p.emitting = true
	return p


## The glowing trail behind a spell bolt.
static func _trail(col: Color, size: float) -> CPUParticles3D:
	var p := _particles(col, 24, 0.25, 0.06, 0.035 * size, false)
	p.local_coords = false
	p.spread = 180.0
	return p


## The muzzle flash: a bright ball and a light for a moment, at the barrel end.
static func _flash(parent: Node3D, from: Vector3, to: Vector3, size: float, big: bool) -> void:
	var n := Node3D.new()
	n.name = "MuzzleFlash"
	parent.add_child(n)
	var dir := (to - from).normalized() if from.distance_to(to) > 0.001 else Vector3.FORWARD
	n.global_position = from + dir * 0.02 * size
	var k := 3.2 if big else 2.0
	var core := _ball(0.035 * size * k, Color(1.0, 0.9, 0.55), true)
	n.add_child(core)
	var cone := _ball(0.06 * size * k, Color(1.0, 0.55, 0.15, 0.55), true)
	cone.scale = Vector3(0.7, 0.7, 1.6)
	n.add_child(cone)
	n.global_basis = Basis.looking_at(-dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.45)
	light.light_energy = 1.2
	light.omni_range = 0.5 * size * k
	n.add_child(light)
	var puff := _particles(Color(0.75, 0.72, 0.68, 0.7), 10, 0.35, 0.25 * size, 0.018 * size * k)
	n.add_child(puff)
	var tw := n.create_tween()
	tw.tween_property(core, "scale", Vector3.ONE * 0.2, 0.09)
	tw.parallel().tween_property(light, "light_energy", 0.0, 0.09)
	tw.parallel().tween_property(cone, "scale", Vector3(0.1, 0.1, 0.4), 0.09)
	tw.tween_interval(0.3)
	tw.tween_callback(n.queue_free)


## The splash (a flask) or burst (a spell; bigger when it hits an area) where it lands.
static func _burst(parent: Node3D, at: Vector3, col: Color, size: float, wide: bool, splash: String, ground_y := NAN) -> void:
	var n := Node3D.new()
	n.name = "Burst"
	parent.add_child(n)
	n.global_position = at
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.8
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = _mat(Color(col, 0.85), true)
	ring.scale = Vector3(0.05, 0.02, 0.05)
	ring.position.y = 0.06 if is_nan(ground_y) else (ground_y + 0.06 - at.y)      # the splash spreads on the ground
	n.add_child(ring)
	var reach := (1.2 if wide else 0.35) * size
	var amount := 40 if wide else 18
	var parts := _particles(col, amount, 0.4, (2.4 if wide else 1.2) * size, (0.04 if wide else 0.025) * size)
	parts.position.y = 0.12
	if splash in ["smoke", "ink"]:
		parts.gravity = Vector3(0, 0.4, 0)
		parts.scale_amount_max = 2.0
	elif splash in ["web", "net", "glue"]:
		parts.initial_velocity_max *= 0.6
	n.add_child(parts)
	if wide or splash == "flash" or splash == "fire":
		var light := OmniLight3D.new()
		light.light_color = col
		light.light_energy = 1.6
		light.omni_range = reach * 2.0
		light.position.y = 0.3
		n.add_child(light)
		n.create_tween().tween_property(light, "light_energy", 0.0, 0.35)
	var tw := n.create_tween()
	tw.tween_property(ring, "scale", Vector3(reach, 0.02, reach), 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(ring, "transparency", 1.0, 0.4)
	tw.tween_callback(n.queue_free)
