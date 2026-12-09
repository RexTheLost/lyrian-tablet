class_name ModelJob
extends Node
## One "make a 3D model from a picture" job (DESIGN.txt "TOKEN MINIS FROM A PICTURE").
## Add it to the tree, call one start_* method, listen to `progress` and `finished`.
##   finished(result): {"bytes": PackedByteArray (a .glb)} or {"why": "..."}
## Routes: start_forge (meshforge on this PC; start_install fetches it first), start_meshy,
## start_tripo, start_sorceress (the player's own key, sent only to that service).
## Online results are shrunk by ModelJob.shrink (triangles + textures) to fit the mini limit.

signal progress(text: String, frac: float)
signal finished(result: Dictionary)

const FORGE_URL := "https://github.com/RexTheLost/lyrian-tablet-builds/releases/download/meshforge-1/meshforge-win64.zip"
const FORGE_SHA256 := "8887c43882a8ecde8b986c6bd7215825676bccb9523574d60f7ba81610b6b46b"
const FORGE_MB := 330
const MESHY := "https://api.meshy.ai/openapi/v2"
const TRIPO := "https://openapi.tripo3d.ai/v3"
const SORCERESS := "https://sorceress.games/api/v1"
const POLL_S := 4.0
const TIMEOUT_S := 900.0
const TARGET_TRIS := 6000
const TEX_SIDE := 512

## What each service is called in the dialog, and a rough price on the player's own account.
const SERVICES := {
	"tripo": {"name": "Tripo", "price": "about $0.20-0.30 per model", "site": "developers.tripo3d.ai"},
	"meshy": {"name": "Meshy", "price": "about 30 Meshy credits per model", "site": "meshy.ai"},
	"sorceress": {"name": "Sorceress", "price": "30-45 credits per model (pick the model below)", "site": "sorceress.games"},
}
## Sorceress runs several 3D makers; one can be down while the others work (Hunyuan refused every
## picture on 2026-12-09). Credits are charged only when a model is made.
const SORCERESS_MODELS := [
	{"id": "hunyuan3d-3.1", "label": "Hunyuan 3D 3.1", "credits": 30, "params": {}},
	{"id": "tripo-v3.1", "label": "Tripo v3.1", "credits": 40, "params": {"texture": "standard"}},
	{"id": "meshy-6", "label": "Meshy 6", "credits": 45, "params": {}},
]

var _thread: Thread
var _cancel := false
var _http: HTTPRequest
var _done := false


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.timeout = 120
	add_child(_http)


func cancel() -> void:
	_cancel = true
	if _http:
		_http.cancel_request()


func _exit_tree() -> void:
	_cancel = true
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func _finish(r: Dictionary) -> void:
	if _done:
		return
	_done = true
	finished.emit.call_deferred(r)      # deferred: a caller can always connect / await first


# ---------------------------------------------------------------- meshforge (offline, PC)

## Only Windows PCs run meshforge; phones ask a PC at the table (TableNet "forge_req").
static func forge_supported() -> bool:
	return OS.get_name() == "Windows"


static func forge_dir() -> String:
	var env := OS.get_environment("LT_MESHFORGE_DIR")
	if env != "":
		return env
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("tools/meshforge")
	return ProjectSettings.globalize_path("res://saves/tools/meshforge")


static func forge_installed() -> bool:
	var d := forge_dir()
	return FileAccess.file_exists(d.path_join("forge.exe")) and FileAccess.file_exists(d.path_join("models/triposr_encoder_int8.onnx"))


## Downloads the meshforge pack (once, ~330 MB) and unpacks it next to the app.
func start_install() -> void:
	var d := forge_dir()
	DirAccess.make_dir_recursive_absolute(d)
	var zip := d.path_join("meshforge.zip.part")
	_http.download_file = zip
	_http.timeout = 0
	var url := OS.get_environment("LT_MESHFORGE_URL")
	if url == "":
		url = FORGE_URL
	if _http.request(url) != OK:
		_finish({"why": "Couldn't start the download."})
		return
	var res := []
	_http.request_completed.connect(func(r, c, _h, _b): res.append_array([r, c]), CONNECT_ONE_SHOT)
	while res.is_empty():
		if _cancel:
			return
		var got := _http.get_downloaded_bytes()
		var total := _http.get_body_size()
		if total > 0:
			progress.emit("Downloading the 3D maker: %d of %d MB" % [got / 1048576, total / 1048576], float(got) / total)
		else:
			progress.emit("Downloading the 3D maker: %d MB" % (got / 1048576), -1.0)
		await get_tree().create_timer(0.25).timeout
	_http.download_file = ""
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		DirAccess.remove_absolute(zip)
		_finish({"why": "The download failed (%s). Check the internet connection and try again." % res[1]})
		return
	progress.emit("Checking the download...", -1.0)
	_thread = Thread.new()
	_thread.start(_unpack.bind(zip, d))
	while _thread.is_alive():
		await get_tree().process_frame
	var why: String = _thread.wait_to_finish()
	_finish({"why": why} if why != "" else {"installed": true})


## (thread) checks the pack's hash and unzips it.
func _unpack(zip: String, d: String) -> String:
	var f := FileAccess.open(zip, FileAccess.READ)
	if f == null:
		return "The download couldn't be opened."
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		ctx.update(f.get_buffer(1 << 20))
	f.close()
	if ctx.finish().hex_encode() != FORGE_SHA256:
		DirAccess.remove_absolute(zip)
		return "The download was damaged. Try again."
	var zr := ZIPReader.new()
	if zr.open(zip) != OK:
		return "The download couldn't be unpacked."
	for name in zr.get_files():
		if name.ends_with("/"):
			continue
		var out := d.path_join(name)
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var w := FileAccess.open(out, FileAccess.WRITE)
		if w == null:
			zr.close()
			return "Couldn't write %s." % name
		w.store_buffer(zr.read_file(name))
		w.close()
	zr.close()
	DirAccess.remove_absolute(zip)
	return ""


## Makes the model on this PC from an already cut-out picture.
func start_forge(pic: Image) -> void:
	if not forge_installed():
		_finish({"why": "The 3D maker isn't installed yet."})
		return
	var stamp := str(Time.get_ticks_usec())
	var src := forge_dir().path_join("_in_%s.png" % stamp)
	var dst := forge_dir().path_join("_out_%s.glb" % stamp)
	pic.save_png(src)
	progress.emit("Making the 3D model on this PC (about 20 seconds)...", -1.0)
	_thread = Thread.new()
	_thread.start(_run_forge.bind(src, dst))
	while _thread.is_alive():
		await get_tree().process_frame
	var out: Array = _thread.wait_to_finish()
	DirAccess.remove_absolute(src)
	if _cancel:
		DirAccess.remove_absolute(dst)
		return
	var bytes := FileAccess.get_file_as_bytes(dst)
	DirAccess.remove_absolute(dst)
	if int(out[0]) != 0 or bytes.is_empty():
		_finish({"why": "The 3D maker failed: %s" % str(out[1]).strip_edges().get_slice("\n", 0)})
		return
	_finish({"bytes": bytes})


func _run_forge(src: String, dst: String) -> Array:
	var d := forge_dir()
	var log := []
	var threads := maxi(1, OS.get_processor_count() - 1)
	var code := OS.execute(d.path_join("forge.exe"), ["-i", src, "-o", dst, "--models", d.path_join("models"), "--tris", str(TARGET_TRIS), "-t", str(threads)], log, true, false)
	return [code, "\n".join(log)]


# ---------------------------------------------------------------- online, the player's own key

func _req(url: String, method: int, headers: PackedStringArray, body := PackedByteArray()) -> Dictionary:
	if _cancel:
		return {"code": 0, "why": "cancelled"}
	var err := _http.request_raw(url, headers, method, body)
	if err != OK:
		return {"code": 0, "why": "Couldn't reach the service."}
	var r: Array = await _http.request_completed
	var text := (r[3] as PackedByteArray).get_string_from_utf8()
	var data = JSON.parse_string(text) if text != "" else null
	return {"code": int(r[1]), "ok": int(r[0]) == HTTPRequest.RESULT_SUCCESS, "data": data, "raw": r[3], "text": text}


static func _find(d, keys: Array):
	## The first value under any of `keys`, searching nested dictionaries (service replies differ).
	if d is Dictionary:
		for k in keys:
			if d.has(k) and d[k] != null and str(d[k]) != "":
				return d[k]
		for v in d.values():
			var f = _find(v, keys)
			if f != null:
				return f
	elif d is Array:
		for v in d:
			var f = _find(v, keys)
			if f != null:
				return f
	return null


func _fail_http(service: String, r: Dictionary) -> void:
	var msg = _find(r.get("data"), ["message", "error_message", "error", "detail"])
	if int(r.get("code", 0)) in [401, 403]:
		_finish({"why": "%s turned the key down. Check the key in Settings." % service})
	elif int(r.get("code", 0)) == 402:
		_finish({"why": "%s says the account is out of credits." % service})
	else:
		_finish({"why": "%s: %s" % [service, str(msg) if msg != null else ("error %s" % r.get("code", "?"))]})


func _download_model(service: String, url: String) -> void:
	progress.emit("Downloading the model...", -1.0)
	var r := await _req(url, HTTPClient.METHOD_GET, PackedStringArray())
	if int(r.code) != 200:
		_fail_http(service, r)
		return
	progress.emit("Making it table-sized...", -1.0)
	var small := shrink(r.raw)
	if small.is_empty():
		_finish({"why": "%s sent a model that couldn't be read." % service})
		return
	_finish({"bytes": small})


func start_meshy(pic: Image, key: String) -> void:
	var name := "Meshy"
	var auth := PackedStringArray(["Authorization: Bearer " + key, "Content-Type: application/json"])
	var body := {
		"image_url": "data:image/png;base64," + Marshalls.raw_to_base64(PictureMini.service_png(pic)),
		"ai_model": "latest", "should_texture": true, "texture_model": "meshy-6-lite", "enable_pbr": false,
		"should_remesh": true, "topology": "triangle", "target_polycount": TARGET_TRIS,
	}
	progress.emit("Sending the picture to Meshy...", -1.0)
	var r := await _req(MESHY + "/image-to-3d", HTTPClient.METHOD_POST, auth, JSON.stringify(body).to_utf8_buffer())
	if int(r.code) < 200 or int(r.code) >= 300:
		_fail_http(name, r)
		return
	var id = _find(r.data, ["id", "result", "task_id"])
	if id == null:
		_finish({"why": "Meshy didn't return a job."})
		return
	var t0 := Time.get_ticks_msec()
	while not _cancel:
		await get_tree().create_timer(POLL_S).timeout
		var q := await _req(MESHY + "/tasks/" + str(id), HTTPClient.METHOD_GET, auth)
		if int(q.code) != 200:
			_fail_http(name, q)
			return
		var st := str(_find(q.data, ["status"])).to_upper()
		var pc = _find(q.data, ["progress"])
		progress.emit("Meshy is making it... %s%%" % (str(pc) if pc != null else "?"), (float(pc) / 100.0) if pc != null else -1.0)
		if st == "SUCCEEDED":
			var urls = _find(q.data, ["model_urls"])
			var glb = urls.get("glb") if urls is Dictionary else null
			if glb == null:
				_finish({"why": "Meshy finished but sent no .glb."})
				return
			await _download_model(name, str(glb))
			return
		if st in ["FAILED", "CANCELED", "CANCELLED"]:
			var e = _find(q.data, ["task_error"])
			_finish({"why": "Meshy couldn't make it: %s" % (str(_find(e, ["message"])) if e != null else st)})
			return
		if Time.get_ticks_msec() - t0 > TIMEOUT_S * 1000:
			_finish({"why": "Meshy is taking too long; try again later."})
			return


func start_tripo(pic: Image, key: String) -> void:
	var name := "Tripo"
	var boundary := "----lyrian" + str(Time.get_ticks_usec())
	var body := PackedByteArray()
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"picture.png\"\r\nContent-Type: image/png\r\n\r\n" % boundary).to_utf8_buffer())
	body.append_array(PictureMini.service_png(pic))
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	progress.emit("Sending the picture to Tripo...", -1.0)
	var up := await _req(TRIPO + "/files", HTTPClient.METHOD_POST, PackedStringArray(["Authorization: Bearer " + key, "Content-Type: multipart/form-data; boundary=" + boundary]), body)
	var token = _find(up.get("data"), ["file_token", "image_token"])
	if int(up.code) != 200 or token == null:
		_fail_http(name, up)
		return
	var auth := PackedStringArray(["Authorization: Bearer " + key, "Content-Type: application/json"])
	var task := {"input": str(token), "model": "v3.1-20260211", "face_limit": TARGET_TRIS, "texture": true, "pbr": false, "texture_quality": "standard"}
	var r := await _req(TRIPO + "/generation/image-to-model", HTTPClient.METHOD_POST, auth, JSON.stringify(task).to_utf8_buffer())
	var id = _find(r.get("data"), ["task_id"])
	if int(r.code) != 200 or id == null:
		_fail_http(name, r)
		return
	var t0 := Time.get_ticks_msec()
	while not _cancel:
		await get_tree().create_timer(POLL_S).timeout
		var q := await _req(TRIPO + "/tasks/" + str(id), HTTPClient.METHOD_GET, auth)
		if int(q.code) != 200:
			_fail_http(name, q)
			return
		var st := str(_find(q.data, ["status"])).to_lower()
		var pc = _find(q.data, ["progress"])
		progress.emit("Tripo is making it... %s%%" % (str(pc) if pc != null else "?"), (float(pc) / 100.0) if pc != null else -1.0)
		if st == "success":
			var url = _find(q.data, ["model_url", "pbr_model", "model"])
			if url == null:
				_finish({"why": "Tripo finished but sent no model."})
				return
			await _download_model(name, str(url))
			return
		if st in ["failed", "cancelled", "banned", "expired"]:
			var e = _find(q.data, ["error_message"])
			_finish({"why": "Tripo couldn't make it: %s" % (str(e) if e != null else st)})
			return
		if Time.get_ticks_msec() - t0 > TIMEOUT_S * 1000:
			_finish({"why": "Tripo is taking too long; try again later."})
			return


func start_sorceress(pic: Image, key: String, model_id := "hunyuan3d-3.1") -> void:
	var name := "Sorceress"
	var model: Dictionary = SORCERESS_MODELS[0]
	for m in SORCERESS_MODELS:
		if m.id == model_id:
			model = m
	var auth := PackedStringArray(["Authorization: Bearer " + key, "Content-Type: application/json"])
	progress.emit("Sending the picture to Sorceress...", -1.0)
	var u := await _req(SORCERESS + "/tools/file_upload", HTTPClient.METHOD_POST, auth, JSON.stringify({"filename": "token.png", "contentType": "image/png"}).to_utf8_buffer())
	var put_url = _find(u.get("data"), ["uploadUrl"])
	var pub = _find(u.get("data"), ["publicUrl"])
	if int(u.code) != 200 or put_url == null or pub == null:
		_fail_http(name, u)
		return
	var p := await _req(str(put_url), HTTPClient.METHOD_PUT, PackedStringArray(["Content-Type: image/png"]), PictureMini.service_png(pic))
	if int(p.code) < 200 or int(p.code) >= 300:
		_fail_http(name, p)
		return
	var gen := {"model": model.id, "imageUrl": str(pub)}
	if not (model.params as Dictionary).is_empty():
		gen["params"] = model.params
	progress.emit("Asking Sorceress to make it with %s..." % model.label, -1.0)
	var g := await _req(SORCERESS + "/tools/model_generate", HTTPClient.METHOD_POST, auth, JSON.stringify(gen).to_utf8_buffer())
	var job = _find(g.get("data"), ["jobId", "job_id"])
	if int(g.code) < 200 or int(g.code) >= 300 or job == null:
		var said = _find(g.get("data"), ["message", "error"])
		if int(g.code) in [400, 500, 502, 503] and said != null and str(said).to_lower().contains("start"):
			_finish({"why": "Sorceress couldn't start %s right now (it said: %s). Nothing was charged. Try again later, or pick another Sorceress model." % [model.label, str(said)]})
			return
		_fail_http(name, g)
		return
	var t0 := Time.get_ticks_msec()
	while not _cancel:
		await get_tree().create_timer(POLL_S).timeout
		var q := await _req(SORCERESS + "/jobs/" + str(job), HTTPClient.METHOD_GET, auth)
		if int(q.code) == 503:
			continue
		if int(q.code) != 200:
			_fail_http(name, q)
			return
		var st := str(_find(q.data, ["status", "state"])).to_lower()
		progress.emit("Sorceress is making it... (%s)" % st, -1.0)
		if st in ["succeeded", "success", "completed", "done"]:
			var res = _find(q.data, ["result"])
			var url = _find(res if res != null else q.data, ["mesh", "modelUrl", "glb", "url"])
			if url is Dictionary:
				url = _find(url, ["url", "glb"])
			if url == null:
				_finish({"why": "Sorceress finished but sent no model."})
				return
			await _download_model(name, str(url))
			return
		if st in ["failed", "error", "cancelled", "canceled"]:
			_finish({"why": "Sorceress couldn't make it: %s" % str(_find(q.data, ["error", "message"]))})
			return
		if Time.get_ticks_msec() - t0 > TIMEOUT_S * 1000:
			_finish({"why": "Sorceress is taking too long; try again later."})
			return


# ---------------------------------------------------------------- shrinking

## A downloaded model made table-sized: every mesh cut down to about TARGET_TRIS triangles in all,
## textures to TEX_SIDE px, written back as one .glb. Empty if it can't be read.
static func shrink(bytes: PackedByteArray) -> PackedByteArray:
	var scene := PictureMini.glb_to_scene(bytes)
	if scene == null:
		return PackedByteArray()
	var meshes: Array = []
	var total := 0
	var stack: Array = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			meshes.append(n)
			var m: Mesh = (n as MeshInstance3D).mesh
			for i in m.get_surface_count():
				total += m.surface_get_array_index_len(i) / 3 if m.surface_get_array_index_len(i) > 0 else m.surface_get_array_len(i) / 3
	var ratio := minf(1.0, float(TARGET_TRIS) / maxf(1.0, total))
	var shrunk_tex := {}
	for mi in meshes:
		var src: Mesh = mi.mesh
		var out := ArrayMesh.new()
		for i in src.get_surface_count():
			var mat := src.surface_get_material(i)
			var st := SurfaceTool.new()
			st.create_from(src, i)
			st.index()
			var arrays := st.commit_to_arrays()
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if ratio < 0.98 and idx.size() > 300:
				var want := maxi(300, int(idx.size() * ratio) / 3 * 3)
				var im := ImporterMesh.new()
				im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
				im.generate_lods(25.0, 60.0, [])
				var best := idx
				for l in im.get_surface_lod_count(0):
					var li := im.get_surface_lod_indices(0, l)
					if li.size() >= 3 and absi(li.size() - want) < absi(best.size() - want):
						best = li
				arrays[Mesh.ARRAY_INDEX] = best
				arrays = _compact(arrays)
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			if mat is BaseMaterial3D:
				mat = (mat as BaseMaterial3D).duplicate()
				for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ORM, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]:
					var tex: Texture2D = (mat as BaseMaterial3D).get_texture(slot)
					if tex == null:
						continue
					if slot != BaseMaterial3D.TEXTURE_ALBEDO:
						(mat as BaseMaterial3D).set_texture(slot, null)    # keep minis light: colour only
						continue
					if not shrunk_tex.has(tex):
						var img := tex.get_image()
						if img:
							if img.is_compressed():
								img.decompress()
							var big := maxi(img.get_width(), img.get_height())
							if big > TEX_SIDE:
								var k := float(TEX_SIDE) / big
								img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
							shrunk_tex[tex] = ImageTexture.create_from_image(img)
					(mat as BaseMaterial3D).set_texture(slot, shrunk_tex.get(tex, tex))
				(mat as BaseMaterial3D).normal_enabled = false
				(mat as BaseMaterial3D).metallic = 0.0
			out.surface_set_material(i, mat)
		mi.mesh = out
	var res := PictureMini.scene_to_glb(scene)
	scene.free()
	return res


## Drops the vertices no triangle uses any more (after cutting triangles) and renumbers the rest.
static func _compact(a: Array) -> Array:
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var remap := PackedInt32Array()
	remap.resize(pos.size())
	remap.fill(-1)
	var order := PackedInt32Array()
	for j in idx.size():
		var v := idx[j]
		if remap[v] < 0:
			remap[v] = order.size()
			order.append(v)
		idx[j] = remap[v]
	var out := a.duplicate()
	out[Mesh.ARRAY_INDEX] = idx
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR]:
		var src = a[slot]
		if src == null or src.size() != pos.size():
			out[slot] = null if src == null or src.size() != pos.size() else src
			continue
		var dst = src.duplicate()
		dst.resize(order.size())
		for k in order.size():
			dst[k] = src[order[k]]
		out[slot] = dst
	for slot in [[Mesh.ARRAY_TANGENT, 4], [Mesh.ARRAY_BONES, 0], [Mesh.ARRAY_WEIGHTS, 0]]:
		var src = a[slot[0]]
		if src == null or src.is_empty():
			continue
		var per: int = slot[1] if slot[1] > 0 else int(src.size() / maxi(1, pos.size()))
		var dst = src.duplicate()
		dst.resize(order.size() * per)
		for k in order.size():
			for q in per:
				dst[k * per + q] = src[order[k] * per + q]
		out[slot[0]] = dst
	return out
