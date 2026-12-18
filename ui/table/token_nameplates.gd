extends RefCounted
## The selected and hovered tokens each have a fixed-screen-size billboard.
## Place colliding labels on opposite sides of their own anchors. The token and its picking stay put.
var _first: Label3D
var _second: Label3D

func _reset() -> void:
	for label in [_first, _second]:
		if is_instance_valid(label):
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.offset = Vector2.ZERO
	_first = null
	_second = null

static func _pixel_size(label: Label3D) -> Vector2:
	if label.get_meta("measured_text", "") != label.text or not label.has_meta("measured_size"):
		var font: Font = label.font if label.font else ThemeDB.fallback_font
		var size := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)
		var lines := label.text.count("\n") + 1
		size.y += (lines - 1) * label.line_spacing
		label.set_meta("measured_text", label.text)
		label.set_meta("measured_size", size)
	return label.get_meta("measured_size")

static func screen_scale(label: Label3D, camera: Camera3D) -> float:
	var view_height := camera.get_viewport().get_visible_rect().size.y
	return 0.5 * view_height * camera.get_camera_projection().y.y * label.pixel_size * label.global_basis.get_scale().x

## Screen bounds of a camera-facing fixed-size label, including its outline.
static func screen_rect(label: Label3D, camera: Camera3D, centered := false) -> Rect2:
	var scale := screen_scale(label, camera)
	var pos := camera.unproject_position(label.global_position)
	if not centered:
		pos += Vector2(label.offset.x, -label.offset.y) * scale
	var size := _pixel_size(label) * scale
	var left := pos.x - size.x * 0.5
	if not centered and label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT:
		left = pos.x
	elif not centered and label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		left = pos.x - size.x
	return Rect2(Vector2(left, pos.y - size.y * 0.5), size).grow(0.5 * label.outline_size * scale + 2.0)

func arrange(first: Label3D, second: Label3D, camera: Camera3D) -> void:
	if first != _first or second != _second or camera == null:
		_reset()
	if not is_instance_valid(first) or not is_instance_valid(second) or not is_instance_valid(camera):
		return
	_first = first
	_second = second
	if camera.is_position_behind(first.global_position) or camera.is_position_behind(second.global_position):
		_reset()
		return
	var view := camera.get_viewport().get_visible_rect()
	var first_rect := screen_rect(first, camera, true)
	var second_rect := screen_rect(second, camera, true)
	if not first_rect.grow(4).intersects(second_rect.grow(4)):
		_reset()
		return
	var a := first_rect.get_center()
	var b := second_rect.get_center()
	var sa := screen_scale(first, camera)
	var sb := screen_scale(second, camera)
	var asize := first_rect.size
	var bsize := second_rect.size
	var gap := 8.0 + maxf(first.outline_size * sa, second.outline_size * sb)
	var left := first if a.x <= b.x else second
	var right := second if left == first else first
	var lpos := a if left == first else b
	var rpos := b if left == first else a
	var lsize := asize if left == first else bsize
	var rsize := bsize if left == first else asize
	if lpos.x - lsize.x - gap >= view.position.x and rpos.x + rsize.x + gap <= view.end.x:
		left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		left.offset = Vector2(-gap * 0.5 / (sa if left == first else sb), 0.0)
		right.offset = Vector2(gap * 0.5 / (sb if right == second else sa), 0.0)
	else:
		# Stack at a screen edge, shifting each name horizontally only as much as needed.
		first.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		second.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var upper := first if a.y <= b.y else second
		var lower := second if upper == first else first
		var overlap := 0.5 * (asize.y + bsize.y) + gap - absf(a.y - b.y)
		var above := minf(a.y - asize.y * 0.5, b.y - bsize.y * 0.5) - view.position.y
		var lift := clampf(above - gap, 0.0, overlap)
		upper.offset = Vector2(0, lift / screen_scale(upper, camera))
		lower.offset = Vector2(0, -(overlap - lift) / screen_scale(lower, camera))
		first.offset.x = (_inside_x(a.x, asize.x, view) - a.x) / sa
		second.offset.x = (_inside_x(b.x, bsize.x, view) - b.x) / sb


static func _inside_x(x: float, width: float, view: Rect2) -> float:
	return clampf(x, view.position.x + width * 0.5, view.end.x - width * 0.5) if width < view.size.x else view.get_center().x
