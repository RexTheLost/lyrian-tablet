class_name SwarmMini
extends TokenMini
## A swarm instead of one figure: many small agents (nanite bots, tiny fairies, glitter round a
## fairy, small slimes, or lumps of one jelly blob) that orbit the token, stream after it when it
## moves, dart forward when it attacks, scatter when hit and settle on the ground when it's down.
## Cheap CPU motion + one MultiMesh, so it runs on Quest and phones. Count, colour and material are
## the token's own (t.swarm = {kind, count, color, material}).

const KINDS := {"nanite": "Nanite swarm", "fairy_cloud": "Fairy cloud", "fairy_core": "Fairy and glitter",
	"slime_crowd": "Small slimes", "slime_jelly": "Slime jelly"}
const DEFAULT_COUNT := {"nanite": 160, "fairy_cloud": 50, "fairy_core": 140, "slime_crowd": 20, "slime_jelly": 40}
const DEFAULT_COLOR := {"nanite": "aeb8c4", "fairy_cloud": "ffb6e6", "fairy_core": "ffe07a", "slime_crowd": "5fd35f", "slime_jelly": "57c8e8"}
const MAX_COUNT := 400
## name -> [metallic, roughness, emission]
const MATERIALS := {"metal": [0.45, 0.4, 0.0], "chrome": [0.7, 0.15, 0.05], "gold": [0.7, 0.3, 0.15], "glow": [0.0, 0.6, 1.6],
	"crystal": [0.3, 0.05, 0.5], "goo": [0.0, 0.12, 0.15], "stone": [0.0, 0.95, 0.0], "matte": [0.0, 0.8, 0.0]}
const DEFAULT_MATERIAL := {"nanite": "metal", "fairy_cloud": "glow", "fairy_core": "glow", "slime_crowd": "goo", "slime_jelly": "goo"}

static var _meshes := {}

var kind := "nanite"
var cells := 1
var count := 0
var mm: MultiMesh
var mat: ShaderMaterial
var core: MeshInstance3D           # the fairy in the middle (fairy_core)
var agents: Array = []             # [{p (global), r, a, w, h, k, s, ph}]
var radius := 0.45
var attack_t := 0.0
var hit_t := 0.0
var t_now := 0.0
var _last_pos := Vector3.ZERO


static func defaults(k: String) -> Dictionary:
	return {"kind": k, "count": int(DEFAULT_COUNT.get(k, 100)), "color": str(DEFAULT_COLOR.get(k, "ffffff")), "material": str(DEFAULT_MATERIAL.get(k, "matte"))}


func setup_swarm(cfg: Dictionary, n_cells: int) -> void:
	kind = str(cfg.get("kind", "nanite"))
	if not KINDS.has(kind):
		kind = "nanite"
	cells = n_cells
	count = clampi(int(cfg.get("count", DEFAULT_COUNT.get(kind, 100))), 1, MAX_COUNT)
	radius = 0.45 * cells
	mat = ShaderMaterial.new()
	mat.shader = load("res://ui/table/swarm_agent.gdshader")
	var col := Color.from_string(str(cfg.get("color", DEFAULT_COLOR.get(kind, "ffffff"))), Color.WHITE)
	var m: Array = MATERIALS.get(str(cfg.get("material", DEFAULT_MATERIAL.get(kind, "matte"))), MATERIALS.matte)
	mat.set_shader_parameter("kind", {"nanite": 0, "fairy_cloud": 1, "fairy_core": 3, "slime_crowd": 2, "slime_jelly": 4}[kind])
	mat.set_shader_parameter("tint", col)
	mat.set_shader_parameter("glow_color", col.lightened(0.4) if kind != "nanite" else Color(0.35, 0.9, 1.0))
	mat.set_shader_parameter("metallic_v", float(m[0]))
	mat.set_shader_parameter("roughness_v", float(m[1]))
	mat.set_shader_parameter("emission_v", float(m[2]))
	var mmi := MultiMeshInstance3D.new()
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _mesh_for(kind)
	mm.instance_count = count
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if count > 120 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)
	mmi.top_level = true            # agents live in world space (so they lag and stream)
	mmi.global_transform = Transform3D()
	if kind == "fairy_core":
		core = MeshInstance3D.new()
		core.mesh = _mesh_for("fairy")
		var cm := mat.duplicate() as ShaderMaterial
		cm.set_shader_parameter("kind", 1)
		core.material_override = cm
		core.scale = Vector3.ONE * 0.42 * cells
		core.position = Vector3(0, 0.5 * cells, 0)
		add_child(core)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(cfg))
	var ground := kind in ["slime_crowd", "slime_jelly"]
	for i in count:
		var s := 1.0
		var h := 0.0
		var r := sqrt(rng.randf())
		match kind:
			"nanite":
				s = 0.075
				h = rng.randf_range(0.12, 0.85)
			"fairy_cloud":
				s = 0.11
				h = rng.randf_range(0.2, 1.0)
			"fairy_core":
				s = 0.022
				h = rng.randf_range(0.08, 1.05)
				r = 0.25 + 0.75 * r
			"slime_crowd":
				s = rng.randf_range(0.13, 0.22)
			"slime_jelly":
				s = rng.randf_range(0.2, 0.32)
				r *= 0.62
		agents.append({"p": Vector3.ZERO, "r": r * radius, "a": rng.randf() * TAU,
			"w": (0.0 if ground else rng.randf_range(0.35, 1.3) * (1.0 if rng.randf() < 0.5 else -1.0)) * (1.6 if kind == "nanite" else 1.0),
			"h": h * cells, "k": rng.randf_range(2.5, 7.0), "s": s * cells, "ph": rng.randf(), "j": rng.randf() * TAU})
		mm.set_instance_custom_data(i, Color(agents[i].ph, 0, 0, 0))
	height = (1.1 if kind in ["fairy_cloud", "fairy_core"] else (0.9 if kind == "nanite" else 0.45)) * cells
	anim = null
	model = self
	_place_all(true)


func _target(ag: Dictionary) -> Vector3:
	var lift := 0.0
	var r: float = ag.r
	var h: float = ag.h
	if down:
		h = 0.03 * cells
		r *= 1.15
	else:
		lift = sin(t_now * 2.0 + float(ag.ph) * TAU) * 0.04 * cells
	var local := Vector3(cos(float(ag.a)) * r, h + lift, sin(float(ag.a)) * r)
	if kind in ["slime_crowd", "slime_jelly"] and not down:
		local += Vector3(cos(float(ag.j) + t_now * 0.4), 0, sin(float(ag.j) + t_now * 0.5)) * 0.06 * cells
	if attack_t > 0.0 and not down:
		var fwd := Vector3(0, 0, 1)
		if local.normalized().dot(fwd) > -0.3:
			local += fwd * radius * 1.3 * sin(clampf(1.0 - attack_t / 0.45, 0.0, 1.0) * PI)
	return global_transform * local


func _place_all(snap := false) -> void:
	if mm == null:
		return
	for i in agents.size():
		var ag: Dictionary = agents[i]
		var tg := _target(ag)
		if snap:
			ag.p = tg
		var vel: Vector3 = tg - (ag.p as Vector3)
		var b := Basis()
		if kind in ["nanite", "fairy_cloud"] and vel.length() > 0.001:
			b = Basis.looking_at(vel.normalized() if absf(vel.normalized().y) < 0.98 else Vector3(0, 0, -1), Vector3.UP)
		elif kind in ["slime_crowd", "slime_jelly"]:
			b = Basis(Vector3.UP, float(ag.j))
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * float(ag.s)), ag.p))


func _process(delta: float) -> void:
	if mm == null:
		return
	t_now += delta
	attack_t = maxf(0.0, attack_t - delta)
	hit_t = maxf(0.0, hit_t - delta)
	var rng_scatter := hit_t > 0.0
	for ag in agents:
		ag.a = float(ag.a) + float(ag.w) * delta * (0.25 if down else 1.0)
		var tg := _target(ag)
		var k: float = float(ag.k) * (0.4 if down else 1.0)
		ag.p = (ag.p as Vector3).lerp(tg, 1.0 - exp(-k * delta))
		if rng_scatter:
			ag.p = (ag.p as Vector3) + Vector3(randf() - 0.5, (randf() - 0.3) * 0.6, randf() - 0.5) * radius * 2.4 * delta
	_place_all()
	if core:
		core.position.y = (0.08 if down else 0.5) * cells + (0.0 if down else sin(t_now * 2.2) * 0.05 * cells)
		core.rotation.y += delta * 0.6


func set_moving(on: bool) -> void:
	moving = on


func attack() -> void:
	if not down:
		attack_t = 0.45


func act(_roles: Array, fallback := "attack") -> void:
	if fallback == "attack":
		attack()


func hit() -> void:
	if not down:
		hit_t = 0.3


func set_down(on: bool) -> void:
	if on == down:
		return
	down = on
	if mat:
		mat.set_shader_parameter("dim", 0.45 if on else 1.0)
	if fresh:
		_place_all(true)


func roles() -> Array:
	return ["idle", "walk", "attack", "hit", "down"]


# ---------------------------------------------------------------- meshes

static func _mesh_for(k: String) -> Mesh:
	if _meshes.has(k):
		return _meshes[k]
	var mesh: Mesh
	match k:
		"nanite":
			mesh = preload("res://ui/table/nanite_mesh.gd").build()
		"fairy", "fairy_cloud":
			mesh = _fairy_mesh()
		"fairy_core":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 6
			s.rings = 3
			mesh = s
		"slime_crowd":
			var s2 := SphereMesh.new()
			s2.radius = 0.5
			s2.height = 0.8
			s2.radial_segments = 10
			s2.rings = 6
			mesh = s2
		_:
			var s3 := SphereMesh.new()
			s3.radius = 0.5
			s3.height = 0.85
			s3.radial_segments = 12
			s3.rings = 8
			mesh = s3
	_meshes[k] = mesh
	return mesh


## A tiny fairy: body, head and four wings (UV2.x = 1 marks the wings, which the shader flaps).
## Faces -Z (Basis.looking_at), about 1 unit tall.
static func _fairy_mesh() -> ArrayMesh:
	var am := ArrayMesh.new()
	var parts := [[0.16, 0.5, Vector3(0, 0.0, 0)], [0.14, 0.28, Vector3(0, 0.36, -0.02)]]
	for pdef in parts:
		var sm := SphereMesh.new()
		sm.radius = pdef[0]
		sm.height = pdef[1]
		sm.radial_segments = 8
		sm.rings = 4
		var arr := sm.get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i] += pdef[2]
		arr[Mesh.ARRAY_VERTEX] = v
		var uv2 := PackedVector2Array()
		uv2.resize(v.size())
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	# wings: two per side, a big upper and a small lower, from the shoulders
	var wv := PackedVector3Array()
	var wn := PackedVector3Array()
	var wu2 := PackedVector2Array()
	for side in [-1.0, 1.0]:
		for w in [[0.62, 0.34, 0.12], [0.42, -0.08, 0.05]]:
			var root_a := Vector3(0.04 * side, 0.2, 0.06)
			var root_b := Vector3(0.04 * side, 0.08, 0.06)
			var tip_a := Vector3(float(w[0]) * side, 0.2 + float(w[1]), 0.16)
			var tip_b := Vector3(float(w[0]) * 0.8 * side, 0.2 + float(w[1]) - 0.22, 0.14)
			for tri in [[root_a, tip_a, tip_b], [root_a, tip_b, root_b]]:
				for p in tri:
					wv.append(p)
					wn.append(Vector3(0, 0, 1))
					wu2.append(Vector2(1, 0))
	var warr := []
	warr.resize(Mesh.ARRAY_MAX)
	warr[Mesh.ARRAY_VERTEX] = wv
	warr[Mesh.ARRAY_NORMAL] = wn
	warr[Mesh.ARRAY_TEX_UV2] = wu2
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warr)
	return am
