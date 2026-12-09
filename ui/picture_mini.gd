class_name PictureMini
extends RefCounted
## Token minis made from a picture (DESIGN.txt "TOKEN MINIS FROM A PICTURE").
## Every route ends in .glb bytes that UserMinis.save_bytes stores as an ordinary "My minis" mini:
##   standee(img)      - the cut-out picture on a base, built here (every platform, instant)
##   MeshForge / OnlineModels make a 3D model; AutoRig can add bones and clips to any of them.

const MAX_SIDE := 512          # the picture is shrunk to this before it goes into a standee
const BG_TOLERANCE := 0.16     # colour distance (0-1.7) still counted as the plain background


## The picture with its background made transparent and cropped to the subject.
## A picture that already has see-through pixels keeps its own alpha; otherwise every pixel joined
## to the border that is close to the border's usual colour is removed (flood fill).
static func cutout(src: Image, max_side := MAX_SIDE) -> Image:
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	if w < 8 or h < 8:
		return img
	if not _has_alpha(img):
		_remove_background(img)
	var used := img.get_used_rect()
	if used.size.x < 4 or used.size.y < 4:
		# nothing left: keep the whole picture (still RGBA8 and no bigger than max_side)
		img = src.duplicate() as Image
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		used = Rect2i(0, 0, w, h)
	var pad := int(maxf(used.size.x, used.size.y) * 0.02)
	used = used.grow(pad).intersection(Rect2i(0, 0, w, h))
	img = img.get_region(used)
	var big := maxi(img.get_width(), img.get_height())
	if big > max_side:
		var k := float(max_side) / big
		img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	return img


## The cut-out as online 3D services want it: a SERVICE_SIDE px square PNG, the figure centred
## with a margin on a see-through background. (Sorceress' Hunyuan refused the small, narrow
## cut-out: "could not start generation".)
const SERVICE_SIDE := 1024


static func service_png(pic: Image) -> PackedByteArray:
	var img := pic.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var inner := int(SERVICE_SIDE * 0.86)
	var k := float(inner) / maxf(1.0, maxf(img.get_width(), img.get_height()))
	img.resize(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	var sq := Image.create_empty(SERVICE_SIDE, SERVICE_SIDE, false, Image.FORMAT_RGBA8)
	sq.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), (Vector2i(SERVICE_SIDE, SERVICE_SIDE) - img.get_size()) / 2)
	return sq.save_png_to_buffer()


static func _has_alpha(img: Image) -> bool:
	var w := img.get_width()
	var h := img.get_height()
	var clear := 0
	var total := 0
	for x in range(0, w, maxi(1, w / 64)):
		for y in [0, h - 1]:
			total += 1
			if img.get_pixel(x, y).a < 0.5:
				clear += 1
	for y in range(0, h, maxi(1, h / 64)):
		for x in [0, w - 1]:
			total += 1
			if img.get_pixel(x, y).a < 0.5:
				clear += 1
	return clear * 2 > total


## The border's most common colour (in coarse buckets), averaged.
static func border_colour(img: Image) -> Color:
	var w := img.get_width()
	var h := img.get_height()
	var buckets := {}
	var pts: Array[Vector2i] = []
	for x in w:
		pts.append(Vector2i(x, 0))
		pts.append(Vector2i(x, h - 1))
	for y in h:
		pts.append(Vector2i(0, y))
		pts.append(Vector2i(w - 1, y))
	for p in pts:
		var c := img.get_pixelv(p)
		var key := Vector3i(int(c.r * 8), int(c.g * 8), int(c.b * 8))
		if not buckets.has(key):
			buckets[key] = [0, Vector3.ZERO]
		buckets[key][0] += 1
		buckets[key][1] += Vector3(c.r, c.g, c.b)
	var best = null
	for k in buckets:
		if best == null or buckets[k][0] > best[0]:
			best = buckets[k]
	var v: Vector3 = best[1] / float(best[0])
	return Color(v.x, v.y, v.z)


static func _dist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


static func _remove_background(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var bg := border_colour(img)
	var gone := PackedByteArray()
	gone.resize(w * h)
	var stack := PackedInt32Array()
	for x in w:
		stack.append(x)
		stack.append((h - 1) * w + x)
	for y in h:
		stack.append(y * w)
		stack.append(y * w + w - 1)
	while not stack.is_empty():
		var i := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		if gone[i] != 0:
			continue
		var x := i % w
		var y := i / w
		var c := img.get_pixel(x, y)
		# soft shadows on the plain background are a slightly darker, grey version of it
		var d := _dist(c, bg)
		var greyish := absf(c.r - c.g) < 0.05 and absf(c.g - c.b) < 0.05 and absf(bg.r - bg.g) < 0.05 and c.v > bg.v - 0.3
		if d > BG_TOLERANCE and not greyish:
			continue
		gone[i] = 1
		if x > 0: stack.append(i - 1)
		if x < w - 1: stack.append(i + 1)
		if y > 0: stack.append(i - w)
		if y < h - 1: stack.append(i + w)
	# background shut inside the figure (between an arm and the body, inside a bow): big enclosed
	# patches of nearly exactly the background colour go too; small ones (eye whites) stay
	var min_area := maxi(40, w * h / 800)
	var seen := gone.duplicate()
	for start in w * h:
		if seen[start] != 0 or _dist(img.get_pixel(start % w, start / w), bg) > BG_TOLERANCE * 0.5:
			continue
		var region := PackedInt32Array()
		stack.append(start)
		while not stack.is_empty():
			var i := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			if seen[i] != 0:
				continue
			var x := i % w
			var y := i / w
			if _dist(img.get_pixel(x, y), bg) > BG_TOLERANCE * 0.5:
				continue
			seen[i] = 1
			region.append(i)
			if x > 0: stack.append(i - 1)
			if x < w - 1: stack.append(i + 1)
			if y > 0: stack.append(i - w)
			if y < h - 1: stack.append(i + w)
		if region.size() >= min_area:
			for i in region:
				gone[i] = 1
	for y in h:
		for x in w:
			if gone[y * w + x] != 0:
				img.set_pixel(x, y, Color(bg.r, bg.g, bg.b, 0.0))
	# soften the edge: a kept pixel next to removed ones is half see-through
	var edge := []
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := y * w + x
			if gone[i] == 0 and (gone[i - 1] + gone[i + 1] + gone[i - w] + gone[i + w]) > 0:
				edge.append(Vector2i(x, y))
	for p in edge:
		var c := img.get_pixelv(p)
		c.a = 0.6
		img.set_pixelv(p, c)


## A standee scene: the cut-out picture as a card (printed on both sides) on a round base.
## Front faces +Z like the bundled minis; it is 1 unit tall (TokenMini sizes it to the token).
static func standee_scene(pic: Image) -> Node3D:
	var root := Node3D.new()
	root.name = "Standee"
	var aspect := float(pic.get_width()) / maxf(1.0, pic.get_height())
	var card_h := 1.0
	var card_w := card_h * aspect
	var base_r := clampf(card_w * 0.55, 0.28, 0.5)
	var base := MeshInstance3D.new()
	base.name = "Base"
	var cyl := CylinderMesh.new()
	cyl.top_radius = base_r
	cyl.bottom_radius = base_r * 1.04
	cyl.height = 0.06
	cyl.radial_segments = 24
	cyl.rings = 1
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.18, 0.15, 0.13)
	bm.roughness = 0.7
	cyl.material = bm
	base.mesh = cyl
	base.position.y = 0.03
	root.add_child(base)
	var tex := ImageTexture.create_from_image(pic)
	var card := MeshInstance3D.new()
	card.name = "Card"
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	card.mesh = _card_mesh(card_w, card_h, m)
	card.position.y = 0.06
	root.add_child(card)
	return root


## Two quads back to back (glTF has no "both sides" switch that every reader honours), the back one
## mirrored so the picture reads the right way round from behind as well.
static func _card_mesh(w: float, h: float, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var x0 := -w * 0.5
	var x1 := w * 0.5
	var z := 0.004
	# front (+Z)
	_quad(st, Vector3(x0, 0, z), Vector3(x1, 0, z), Vector3(x1, h, z), Vector3(x0, h, z), Vector3(0, 0, 1), false)
	# back (-Z), seen from behind: left edge of the picture is on +X
	_quad(st, Vector3(x1, 0, -z), Vector3(x0, 0, -z), Vector3(x0, h, -z), Vector3(x1, h, -z), Vector3(0, 0, -1), true)
	return st.commit()


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, mirror: bool) -> void:
	var ua := Vector2(1, 1) if mirror else Vector2(0, 1)
	var ub := Vector2(0, 1) if mirror else Vector2(1, 1)
	var uc := Vector2(0, 0) if mirror else Vector2(1, 0)
	var ud := Vector2(1, 0) if mirror else Vector2(0, 0)
	for v in [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]:
		st.set_normal(n)
		st.set_uv(v[1])
		st.add_vertex(v[0])


## Any scene as .glb bytes (empty on failure).
static func scene_to_glb(scene: Node) -> PackedByteArray:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_scene(scene, st) != OK:
		return PackedByteArray()
	return doc.generate_buffer(st)


## glTF says COLOR_0 tints the material, but Godot's runtime import leaves it off: turn it on for
## every surface that has vertex colours (models from meshforge are coloured only that way).
static func use_vertex_colours(top: Node) -> void:
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mesh: Mesh = null
		if n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
		elif n is ImporterMeshInstance3D and (n as ImporterMeshInstance3D).mesh:
			continue
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			if mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR == 0:
				continue
			var mat := mesh.surface_get_material(i) as BaseMaterial3D
			if mat == null:
				mat = StandardMaterial3D.new()
				mesh.surface_set_material(i, mat)
			mat.vertex_color_use_as_albedo = true


## .glb bytes back to a scene (null on failure).
static func glb_to_scene(bytes: PackedByteArray) -> Node3D:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(bytes, "", st) != OK:
		return null
	var n := doc.generate_scene(st) as Node3D
	if n:
		use_vertex_colours(n)
	return n


## The picture as a standee mini, stored. Returns {id} or {why}.
static func make_standee(src: Image, title: String) -> Dictionary:
	var pic := cutout(src)
	var scene := standee_scene(pic)
	var bytes := scene_to_glb(scene)
	scene.free()
	return store(bytes, title, "standee")


## Stores finished .glb bytes as a "My minis" mini. Returns {id} or {why}.
static func store(bytes: PackedByteArray, title: String, kind: String, anims := {}) -> Dictionary:
	if bytes.is_empty():
		return {"why": "The model couldn't be made."}
	if bytes.size() > UserMinis.MAX_BYTES:
		return {"why": "The model came out %.1f MB; the limit is 10 MB." % (bytes.size() / 1048576.0)}
	var h := UserMinis.save_bytes(bytes, {"name": title if title != "" else "My mini", "anims": anims, "made": kind})
	if h == "":
		return {"why": "Couldn't save it."}
	return {"id": "user:" + h}
