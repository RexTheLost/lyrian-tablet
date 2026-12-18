class_name TokenMini
extends Node3D
## A 3D miniature standing on a token's base (instead of the flat standee): any glTF model, sized to
## the token, with its animations matched to five roles - idle, walk, attack, hit, down. A role the
## model doesn't have is faked with a small tween (a bob, a lunge, a shake, a fall).
##
## The table calls set_moving(), face(), attack(), hit() and set_down(); everything else is here.

const ROLE_WORDS := {
	"idle": ["idle", "stand", "flying_idle", "static"],
	"walk": ["walk", "run", "gallop", "fast_flying", "fly", "swim", "crawl", "sprint", "jump"],
	"attack": ["attack", "punch", "weapon", "slash", "bite", "headbutt", "kick", "shoot", "sword", "melee", "pun", "swo"],
	"hit": ["hitreact", "hit_react", "hitrecieve", "hitreceive", "hit", "damage", "recieve"],
	"down": ["death", "die", "dead", "defeat", "dea"],
}

var model: Node3D
var anim: AnimationPlayer
var clips := {}            # role -> animation name
var height := 1.0          # how tall it stands (squares), for the HP bar
var moving := false
var down := false
var _alt := false          # the next plain attack is the second one ("attack_b"), if the mini has it
var _alt_n := 0            # 2hsword: which plain attack is next (attack, attack_b, attack_c)
var _busy := false         # an attack / hit is playing
var _next := {}            # the off-hand attack waiting for the first swing to end {roles, fallback}
var _showing_defense := false
var _hit_after_defense := false
var last_clip := ""       # the clip the last action played ("" = a faked move); the flying objects time their start by it
var _held_clip := ""        # the clip that was playing when a held item was hidden
var _held_hidden: Array = []   # [mesh instance, its full mesh] while a held item is left out while their thrown copy flies (shown again when the move ends)
var fresh := true          # just made: a down state shows at once (no fall replayed)
var _fake: Tween
var bow_gear: Node3D       # the bow's string and arrow (ui/table/bow_gear.gd), or null


## Puts `src` (an instanced glTF scene) on the base: feet at `base_y`, as tall as `cells` squares
## allow (wide creatures are fitted to the base instead). `overrides` maps role -> animation name.
## `fit` (mini sizing 2026-12-15, Claude Opus; rules/mini_height.gd): {} = as before. Otherwise
## {"mode": "person", "person": x, "body_height": h}: the bare body (held items left out) stands x times a
## human's height, h being its own height in human units (1.0 standard, 1.083 a centaur); or {"mode": "size",
## "person": x}: the whole figure stands x times a human's height. Either way it never spills out of its
## `cells` x `cells` footprint (the same 1.05 limit as before).
func setup(src: Node3D, cells: int, base_y := 0.08, overrides := {}, fit := {}) -> void:
	model = src
	add_child(model)
	var box := _bounds(model)
	var want_h := 0.95 * cells
	var span := maxf(box.size.x, box.size.z)
	var k := minf(want_h / maxf(box.size.y, 0.01), (1.05 * cells) / maxf(span, 0.01))
	var floor_y := box.position.y
	if not fit.is_empty():
		k = fit_scale(model, box, cells, fit)
		floor_y = feet_y(model, box)     # the feet on the base, not the tip of a sword hanging below them
	model.scale = Vector3.ONE * k
	model.position = Vector3(-(box.position.x + box.size.x * 0.5) * k, base_y - floor_y * k, -(box.position.z + box.size.z * 0.5) * k)
	height = base_y + (box.end.y - floor_y) * k
	anim = _find_player(model)
	if anim:
		_map_clips(overrides)
		anim.animation_finished.connect(_on_finished)
		bow_gear = load("res://ui/table/bow_gear.gd").attach(self)      # fix round 2 (2026-12-14): a bow's string and arrow (our own node)
	_play_base()


const HUMAN_CELLS := 0.95       # a human's height in squares (rules/mini_height.gd)


## The scale for a `fit` plan (see setup). Kept apart so the tests can check it without a table.
static func fit_scale(top: Node3D, box: AABB, cells: int, fit: Dictionary) -> float:
	var person := float(fit.get("person", 1.0))
	var span := maxf(box.size.x, box.size.z)
	var k: float
	if str(fit.get("mode", "")) == "person":
		var tall := body_top(top, box) - feet_y(top, box)
		k = HUMAN_CELLS * person * float(fit.get("body_height", 1.0)) / maxf(tall, 0.01)
	else:
		k = HUMAN_CELLS * person / maxf(box.size.y, 0.01)
	return minf(k, (1.05 * cells) / maxf(span, 0.01))


## The bottom of the figure itself (held items left out); its box's bottom when there is nothing else.
static func feet_y(top: Node3D, box: AABB) -> float:
	var bare := _bounds(top, true)
	return bare.position.y if bare.size != Vector3.ZERO else box.position.y


## The top of the figure itself in the model's space: held items (the baked minis keep them in surfaces of
## their own, material "built_mini_held_*") are left out, and a hat or a raised staff above the head can
## not count for more than 15 % over the head bone (when there is one). A model with neither: its box.
static func body_top(top: Node3D, box: AABB) -> float:
	var bare := _bounds(top, true)
	var t := bare.end.y if bare.size != Vector3.ZERO else box.end.y
	var head := _head_bone_y(top)
	var feet := bare.position.y if bare.size != Vector3.ZERO else box.position.y
	if not is_nan(head) and head > feet + 0.01:
		t = minf(t, feet + (head - feet) * 1.15)
	return t


static func _head_bone_y(top: Node3D) -> float:
	for n in top.find_children("*", "Skeleton3D", true, false):
		var sk := n as Skeleton3D
		var i := sk.find_bone("Head")
		if i < 0:
			continue
		var xf := Transform3D()
		var cur: Node = sk
		while cur != null and cur != top:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		return (xf * sk.get_bone_global_rest(i).origin).y
	return NAN


static func _find_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var p := _find_player(c)
		if p:
			return p
	return null


## The model's size (meshes and skinned meshes, in the model's own space, at its rest pose).
## `bare` (mini sizing 2026-12-15): leave out the held items' surfaces (material "built_mini_held_*"); a
## model with nothing else gives an empty box then.
static func _bounds(top: Node3D, bare := false) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			var sb := _skinned_bounds(mi, top, bare)
			if sb.size != Vector3.ZERO:
				box = sb if first else box.merge(sb)
				first = false
				continue
			if mi.skin != null and mi.skeleton != NodePath() and bare:
				continue                     # skinned, but only held items in it
			var xf := Transform3D()
			var cur: Node = mi
			while cur != null and cur != top:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			var mb := _mesh_box(mi.mesh, bare)
			if mb.size == Vector3.ZERO and bare:
				continue
			var b := xf * mb
			box = b if first else box.merge(b)
			first = false
	if first:
		box = AABB() if bare else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	return box


static func _held_surface(m: Mesh, si: int) -> bool:
	var mat := m.surface_get_material(si)
	return mat != null and str(mat.resource_name).begins_with("built_mini_held")


## A mesh's box; with `bare`, without its held-item surfaces (zero size if that leaves nothing).
static func _mesh_box(m: Mesh, bare: bool) -> AABB:
	if not bare:
		return m.get_aabb()
	var held := false
	for si in m.get_surface_count():
		held = held or _held_surface(m, si)
	if not held:
		return m.get_aabb()
	var box := AABB()
	var first := true
	for si in m.get_surface_count():
		if _held_surface(m, si):
			continue
		var verts: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for v in verts:
			if first:
				box = AABB(v, Vector3.ZERO)
				first = false
			else:
				box = box.expand(v)
	return box


## A skinned mesh's real size at rest: a sample of its vertices moved by their main bone through
## the skin's bind poses (the plain mesh box can be at a very different scale). Zero if not skinned.
static func _skinned_bounds(mi: MeshInstance3D, top: Node3D, bare := false) -> AABB:
	if mi.skin == null or mi.skeleton == NodePath():
		return AABB()
	var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if sk == null:
		return AABB()
	var sxf := Transform3D()
	var cur: Node = sk
	while cur != null and cur != top:
		if cur is Node3D:
			sxf = (cur as Node3D).transform * sxf
		cur = cur.get_parent()
	var mats := []
	for j in mi.skin.get_bind_count():
		var bi := mi.skin.get_bind_bone(j)
		if bi < 0:
			bi = sk.find_bone(mi.skin.get_bind_name(j))
		mats.append(sxf * (sk.get_bone_global_rest(bi) if bi >= 0 else Transform3D()) * mi.skin.get_bind_pose(j))
	var box := AABB()
	var first := true
	for si in mi.mesh.get_surface_count():
		if bare and _held_surface(mi.mesh, si):
			continue
		var arr := mi.mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones = arr[Mesh.ARRAY_BONES]
		var weights = arr[Mesh.ARRAY_WEIGHTS]
		if verts.is_empty() or bones == null or weights == null or (bones as PackedInt32Array).is_empty():
			continue
		var per := (bones as PackedInt32Array).size() / verts.size()
		var step := maxi(1, verts.size() / 400)
		for i in range(0, verts.size(), step):
			var bestw := -1.0
			var bj := 0
			for k in per:
				var w: float = weights[i * per + k]
				if w > bestw:
					bestw = w
					bj = bones[i * per + k]
			var p: Vector3 = (mats[bj] if bj < mats.size() else sxf) * verts[i]
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box


## The skeleton's size from its bones' rest positions (skinned meshes can report a mesh box at a
## very different scale than they draw at). Empty when there's no skeleton.
static func _bone_bounds(top: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is Skeleton3D:
			var sk := n as Skeleton3D
			var xf := Transform3D()
			var cur: Node = sk
			while cur != null and cur != top:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			for i in sk.get_bone_count():
				var p := xf * sk.get_bone_global_rest(i).origin
				if first:
					box = AABB(p, Vector3.ZERO)
					first = false
				else:
					box = box.expand(p)
	return box


## Each role gets the first animation whose name contains one of its words (in order).
func _map_clips(overrides: Dictionary) -> void:
	var names := anim.get_animation_list()
	for role in ROLE_WORDS:
		if str(overrides.get(role, "")) == "-":
			continue           # the player chose "simple motion" for this role
		if overrides.has(role) and names.has(StringName(str(overrides[role]))):
			clips[role] = str(overrides[role])
			continue
		for w in ROLE_WORDS[role]:
			for n in names:
				var short := str(n).to_lower().get_slice("|", str(n).get_slice_count("|") - 1)
				if short.contains(w) and not (role == "idle" and short.contains("hit")) and not clips.values().has(str(n)):
					clips[role] = str(n)
					break
			if clips.has(role):
				break
	if not clips.has("idle") and clips.has("walk"):
		clips.idle = clips.walk          # flyers: hovering is their idle
	for role in ["idle", "walk"]:
		if clips.has(role):
			var a := anim.get_animation(clips[role])
			if a:
				a.loop_mode = Animation.LOOP_LINEAR
	for role in ["attack", "hit", "down"]:
		if clips.has(role):
			var a2 := anim.get_animation(clips[role])
			if a2:
				a2.loop_mode = Animation.LOOP_NONE
	# extra action roles a mini may bring (cast, heavy, block, attack_bow...): played by act()
	for role in overrides:
		if not ROLE_WORDS.has(role) and names.has(StringName(str(overrides[role]))):
			clips[role] = str(overrides[role])
			anim.get_animation(clips[role]).loop_mode = Animation.LOOP_NONE


func roles() -> Array:
	return clips.keys()


func _play_base() -> void:
	if down:
		return
	var role := "walk" if moving else "idle"
	if anim and clips.has(role):
		if anim.current_animation != clips[role]:
			anim.play(clips[role], 0.15)
	elif anim and clips.has("idle"):
		if anim.current_animation != clips.idle:
			anim.play(clips.idle, 0.15)
	_bob(moving and not clips.has("walk"))


func set_moving(on: bool) -> void:
	if on == moving:
		return
	moving = on
	if not _busy:
		_play_base()


## Turns to face a direction on the map (x, z).
func face(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() > 0.01:
		rotation.y = atan2(dir.x, dir.z)


func attack() -> void:
	_one_shot("attack")


## Plays the first of these action roles the mini has a clip for; otherwise the fallback role
## (the plain attack, clip or lunge), or nothing when the fallback is "".
## The off-hand attack ("attack_offhand") follows at once on the first one, often with the same clip: it
## waits for the swing that is playing instead of cutting it off and starting it over.
func act(roles: Array, fallback := "attack") -> void:
	if roles.has("attack_offhand") and _busy and not down:
		_next = {"roles": roles, "fallback": fallback}
		return
	_next = {}
	for r in roles:
		if clips.has(str(r)):
			_one_shot(str(r))
			return
	if fallback != "":
		if fallback == "attack" and clips.has("attack_b"):
			# repeated plain attacks take turns: attack, attack_b, (attack_c,) attack... (2hsword 2026-12-17: a third, if the mini has it)
			var seq := ["attack", "attack_b"] + (["attack_c"] if clips.has("attack_c") else [])
			fallback = str(seq[_alt_n % seq.size()])
			_alt_n += 1
		_one_shot(fallback)


func hit() -> void:
	# The table can update HP in the same frame that it starts a partly successful defense.
	if _showing_defense:
		_hit_after_defense = true
		return
	_one_shot("hit")


func set_down(on: bool) -> void:
	if on == down:
		return
	down = on
	_next = {}
	_busy = false
	_showing_defense = false
	_hit_after_defense = false
	if on:
		if anim and clips.has("down"):
			anim.play(clips.down, 0.0 if fresh else 0.1)
			if fresh:
				anim.seek(anim.current_animation_length, true)
		elif fresh:
			model.rotation.x = -1.45
		else:
			_tween_fake(func(tw: Tween): tw.tween_property(model, "rotation:x", -1.45, 0.35))
	else:
		if model:
			model.rotation.x = 0.0
		_play_base()


func _one_shot(role: String) -> void:
	if down:
		return
	_showing_defense = false
	_hit_after_defense = false
	if anim and clips.has(role):
		_busy = true
		_showing_defense = role in ["block", "dodge"]
		last_clip = str(clips[role])
		if anim.current_animation == clips[role]:
			anim.seek(0.0, true)   # play() alone continues the first swing when both hands share a clip
		anim.play(clips[role], 0.08)
		if draw_hides(last_clip, 0.0):
			hide_held(draw_side(last_clip), DRAW_SHOWS_AT)     # no scabbard: the blade shows once it has cleared the hip
		return
	# no such clip: a lunge forward, or a shake
	last_clip = ""
	if role == "attack":
		_tween_fake(func(tw: Tween):
			tw.tween_property(model, "position:z", model.position.z + 0.25, 0.1)
			tw.tween_property(model, "position:z", model.position.z, 0.15))
	else:
		var x0 := model.position.x
		_tween_fake(func(tw: Tween):
			for i in 3:
				tw.tween_property(model, "position:x", x0 + 0.06, 0.04)
				tw.tween_property(model, "position:x", x0 - 0.06, 0.04)
			tw.tween_property(model, "position:x", x0, 0.04))


## Throws round (2026-12-11): a token made again in the middle of a move (using a flask changes the sheet, and the table
## remakes its tokens) carries on with that move from the same moment, so the flask still leaves a hand that is throwing it.
func carry_on(clip: String, at: float, was_last: String) -> void:
	if anim == null or down or not anim.has_animation(clip):
		return
	anim.play(clip, 0.0)
	anim.seek(at, true)
	_busy = true
	last_clip = was_last


func _on_finished(_name: StringName) -> void:
	# throws round (2026-12-11): a clip that was cut off by the next one (a draw cut short by the throw) still reports its end
	# while it blends out. That stale signal used to end the NEW clip early (back to Idle) and bring a thrown Set of Missiles
	# back 0.13 s after the release. Only the clip that is playing may end the action.
	if anim and anim.is_playing() and StringName(anim.current_animation) != _name:
		return
	if not _held_hidden.is_empty() and str(_name) == _held_clip:
		show_held()                 # the move that threw it is over: the next one (or the same weapon, not used up) is back in the hand
	if down:
		return
	if not _next.is_empty() and not _hit_after_defense:
		var n := _next
		_busy = false
		act(n.roles, n.fallback)
		return
	var follow_hit := _hit_after_defense
	_showing_defense = false
	_hit_after_defense = false
	_busy = false
	if follow_hit and clips.has("hit"):
		_one_shot("hit")
		return
	_play_base()
	if follow_hit:
		_one_shot("hit")    # a mini without a hit clip uses its ordinary shake


func _tween_fake(build: Callable) -> void:
	if _fake and _fake.is_valid():
		_fake.kill()
	_fake = create_tween()
	build.call(_fake)


## A walking bounce for models without a walk clip.
var _bob_on := false
var _bob_t := 0.0
var _bob_y := 0.0


func _bob(on: bool) -> void:
	if on and not _bob_on and model:
		_bob_y = model.position.y
	if not on and _bob_on and model:
		model.position.y = _bob_y
	_bob_on = on


func _process(delta: float) -> void:
	if _bob_on and model:
		_bob_t += delta * 12.0
		model.position.y = _bob_y + absf(sin(_bob_t)) * 0.08


## A thrown weapon leaves the hand: the baked mini keeps each held item in a surface of its own (material
## "built_mini_held_r" / "_l"), so from the release until the move ends the mini shows a copy of its mesh
## without that surface. It comes back only if this mini still shows it then (the sheet still has it in that
## hand: a Set of Missiles, a second copy, a weapon the rules do not use up). A mini remade in between (the
## sheet changed) is a new model, so a dropped weapon does not come back. Returns how many surfaces it hid.
## Sword fix 2026-12-13: the minis carry no scabbard, so a draw (Draw_Weapon, Draw_Weapon_2H and their _L mirrors) leaves the drawing
## hand's item out until the blade has cleared the hip: it shows from DRAW_SHOWS_AT on, already rising point-first. Before that the
## hand only reaches to the hip, and the blade is never seen hanging down across the legs.
const DRAW_SHOWS_AT := 0.17


static func draw_hides(clip: String, t: float) -> bool:
	var c := clip.get_slice("|", clip.get_slice_count("|") - 1)
	return c.begins_with("Draw_Weapon") and t < DRAW_SHOWS_AT


static func draw_side(clip: String) -> String:
	# PRIVATE BUILD 2026-12-17 (weapon handling; Claude Opus): a shield-guard copy ("..._L_G", see MiniAssembler._arm_keep) is still the left hand's
	return "L" if clip.trim_suffix("_G").ends_with("_L") else "R"


func hide_held(side: String, back_after := 0.6) -> int:
	if model == null or not (side in ["R", "L"]):
		return 0
	var want := "built_mini_held_" + side.to_lower()
	var n := 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var m := mi.mesh as ArrayMesh
		if m == null or _held_hidden.any(func(h): return h[0] == mi):
			continue
		var drop := []
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s)
			if mat and str(mat.resource_name).begins_with(want):
				drop.append(s)
		if drop.is_empty():
			continue
		var cut := ArrayMesh.new()
		for s in m.get_surface_count():
			if s in drop:
				continue
			cut.add_surface_from_arrays(m.surface_get_primitive_type(s), m.surface_get_arrays(s), [], {}, m.surface_get_format(s) & ~Mesh.ARRAY_FORMAT_VERTEX)
			cut.surface_set_material(cut.get_surface_count() - 1, m.surface_get_material(s))
		_held_hidden.append([mi, m])
		mi.mesh = cut
		n += drop.size()
	if n > 0:
		_held_clip = str(anim.current_animation) if anim and anim.is_playing() else ""
		if not (_held_clip.contains("Throw") or _held_clip.contains("Sling")):
			# no throw is playing (a faked move, or the mini was hit at the moment it let go): back after the flight
			_held_clip = ""
			get_tree().create_timer(back_after).timeout.connect(func():
				if _held_clip == "":
					show_held())
		# else: back when that throw ends (_on_finished). The round-8 timer is gone: its cause was a stale end signal.
	return n


## Is the item in that hand ("R" / "L") showing? (false: hidden while its copy flies, or no item there)
func held_showing(side: String) -> bool:
	var want := "built_mini_held_" + side.to_lower()
	if model == null:
		return false
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var m := (node as MeshInstance3D).mesh
		if m:
			for s in m.get_surface_count():
				var mat := m.surface_get_material(s)
				if mat and str(mat.resource_name).begins_with(want):
					return true
	return false


func show_held() -> void:
	for h in _held_hidden:
		if is_instance_valid(h[0]):
			(h[0] as MeshInstance3D).mesh = h[1]
	_held_hidden.clear()
	_held_clip = ""
