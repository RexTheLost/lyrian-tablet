class_name MiniPreview
extends BoxContainer
## PRIVATE PROTOTYPE (not the author's code; Claude Opus, 2026-12-17). The turning mini preview with its view
## buttons, in one piece shared by the parts builder and the character creator: drag to turn (a click never
## turns), wheel / pinch / buttons to zoom, look up and down when zoomed in, reset, and a Spin switch that
## stops when the mini is turned by hand. The angle, zoom and height stay when the figure is swapped.
## show_model() stands a TokenMini on the base (the table's own mini node: same clips, same moves).

signal clicked(pos: Vector2)        # a press and release without a drag (the builder's Colour tab picks with it)

const DRAG_START := 8.0             # pixels a press must move before it turns the mini (a shorter one is a click)

var compact := false
var preview_box: SubViewportContainer
var viewport: SubViewport
var pivot: Node3D
var cam: Camera3D
var model: TokenMini
var buttons: Control                # the column of view buttons
var auto_btn: Button
var yaw := 0.5
var zoom := 1.0
var pan := 0.0                      # the view height when zoomed in (drag up and down, or right-drag)
var spin := true
var turning := 0.0                  # -1 / +1 while a turn button is held
var _press_at := Vector2.ZERO
var _dragged := false
var cull_out := 0                   # camera layers left out (the builder's click-pick copy)


## `box`: the preview's size (Vector2.ZERO = the builder's sizes). `with_buttons` = false: the preview alone.
func _init(small := false, box := Vector2.ZERO, with_buttons := true, cull := 0) -> void:
	compact = small
	cull_out = cull
	vertical = false                    # side by side; stack_buttons() puts the buttons underneath
	name = "MiniPreview"
	add_theme_constant_override("separation", 10)
	_build_preview(box if box != Vector2.ZERO else (Vector2(250, 330) if compact else Vector2(380, 470)))
	if with_buttons:
		_build_view_buttons()


func _build_preview(box: Vector2) -> void:
	preview_box = SubViewportContainer.new()
	preview_box.name = "Preview"
	preview_box.custom_minimum_size = box
	preview_box.stretch = true
	preview_box.tooltip_text = "Drag sideways to turn, up and down (or right-drag) to look higher or lower. Wheel or pinch to zoom."
	preview_box.gui_input.connect(_preview_input)
	add_child(preview_box)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X                 # clean edges on a small figure
	preview_box.add_child(viewport)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.13, 0.17)       # the mini picker's preview colours
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	e.ambient_light_energy = 0.6                        # less flat light, so the shapes read
	env.environment = e
	viewport.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	sun.light_energy = 1.25
	viewport.add_child(sun)
	var fill := DirectionalLight3D.new()                # a weak light from the other side
	fill.rotation_degrees = Vector3(-20, -140, 0)
	fill.light_energy = 0.35
	viewport.add_child(fill)
	cam = Camera3D.new()
	cam.fov = 35
	cam.cull_mask &= ~cull_out
	viewport.add_child(cam)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.44
	cyl.height = 0.08
	base.mesh = cyl
	base.position.y = 0.04
	viewport.add_child(base)
	pivot = Node3D.new()
	viewport.add_child(pivot)
	_aim()


## Stands a figure on the base (a glTF scene; `roles` = its clip overrides, as the table gets them). The view
## (angle, zoom, height, spin) is kept. null = an empty base. Returns the TokenMini, or null.
func show_model(source: Node3D, roles := {}) -> TokenMini:
	clear_model()
	if source == null:
		return null
	model = TokenMini.new()
	# a fit plan (as the table has), so the FEET stand on the base: without one the bottom of the whole figure
	# does, and a great axe or spear hanging below the feet lifts the figure off its base
	model.setup(source, 1, 0.08, roles, {"mode": "size", "person": 1.0})
	model.fresh = false             # a fall asked for here is played, not jumped to its end
	pivot.add_child(model)
	pivot.rotation.y = yaw
	return model


func clear_model() -> void:
	if model:
		pivot.remove_child(model)
		model.queue_free()
		model = null


# ---------------------------------------------------------------- input and the camera

func _preview_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_at = mb.position
				_dragged = false
			elif not _dragged:
				clicked.emit(mb.position)     # a click, not a drag
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.1)
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			if not _dragged and mm.position.distance_to(_press_at) < DRAG_START:
				return                        # not a drag yet: a click never turns the mini
			_dragged = true
			turn_by(mm.relative.x * 0.012)
			pan += mm.relative.y * 0.004
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			pan += mm.relative.y * 0.004
	elif ev is InputEventScreenDrag:
		var sd := ev as InputEventScreenDrag
		_dragged = true
		turn_by(sd.relative.x * 0.012)
		pan += sd.relative.y * 0.004
	elif ev is InputEventMagnifyGesture:
		zoom_by(1.0 / (ev as InputEventMagnifyGesture).factor)
	_aim()


## Turned by hand or by a button: the slow automatic turning stops.
func turn_by(a: float) -> void:
	yaw += a
	set_spin(false)


func zoom_by(f: float) -> void:
	zoom = clampf(zoom * f, 0.3, 1.6)
	_aim()


func set_spin(on: bool) -> void:
	spin = on
	if auto_btn:
		auto_btn.set_pressed_no_signal(on)


var _before_fall := []         # the view while a fall is played pulled back (restored when it stands up)


## A figure lying down is longer than it is tall: pull the view back and lower while it lies, then return.
func fall_view(on: bool) -> void:
	if on and _before_fall.is_empty():
		_before_fall = [zoom, pan]
		zoom = 2.2                     # a lying figure reaches about its height out from the base's middle
		pan = -0.5
		_aim()
	elif not on and not _before_fall.is_empty():
		zoom = float(_before_fall[0])
		pan = float(_before_fall[1])
		_before_fall = []
		_aim()


func reset_view() -> void:
	yaw = 0.5
	zoom = 1.0
	pan = 0.0
	_aim()


## A view to copy into another preview: [yaw, zoom, pan, spin].
func view() -> Array:
	return [yaw, zoom, pan, spin]


func set_view(v: Array) -> void:
	if v.size() == 4:
		yaw = float(v[0])
		zoom = float(v[1])
		pan = float(v[2])
		set_spin(bool(v[3]))
		_aim()


func _aim() -> void:
	if cam == null:
		return
	# zoomed in, the camera rises to the head and shoulders; dragging up and down (pan) then looks
	# lower, down to the feet. Zoomed right out there is nothing to move: the whole figure is in view.
	var t := clampf((zoom - 0.35) / 0.65, 0.0, 1.0)
	var base := lerpf(0.9, 0.58, t)
	var look_y := clampf(base + pan, lerpf(0.3, base, t), lerpf(0.95, base, t))
	pan = look_y - base
	# set as a transform, not with look_at(): this runs before the preview is in the tree too (look_at there
	# is an engine error); the camera's parent is the SubViewport, so its own transform is its world one
	var at := Vector3(0, look_y + 0.18 * zoom, 2.75 * zoom)
	cam.transform = Transform3D(Basis.looking_at(Vector3(0, look_y, 0) - at, Vector3.UP), at)
	if pivot:
		pivot.rotation.y = yaw


func _process(delta: float) -> void:
	if pivot == null:
		return
	if turning != 0.0:
		yaw += turning * delta * 1.8
	elif spin:
		yaw += delta * 0.5
	pivot.rotation.y = yaw


## The buttons under the preview instead of beside it, `cols` to a row, each `w` wide (a narrow column).
func stack_buttons(cols: int, w: float) -> void:
	vertical = true
	add_theme_constant_override("separation", 4)
	var grid := buttons.get_node("ViewGrid") as GridContainer
	grid.columns = cols
	for b in grid.get_children():
		(b as Control).custom_minimum_size.x = w
	auto_btn.custom_minimum_size.x = w


## Turn, zoom, height and reset buttons beside the preview (they work by touch and controller too).
func _build_view_buttons() -> void:
	var col := VBoxContainer.new()
	col.name = "ViewButtons"
	col.add_theme_constant_override("separation", 4 if compact else 6)
	add_child(col)
	buttons = col
	var grid := GridContainer.new()
	grid.name = "ViewGrid"
	grid.columns = 2 if compact else 1          # two short columns beside the short screen's smaller preview
	grid.add_theme_constant_override("v_separation", 4 if compact else 6)
	grid.add_theme_constant_override("h_separation", 4)
	col.add_child(grid)
	var h := 40 if compact else 44
	var mk := func(id: String, icon: String, text: String, tip: String) -> Button:
		var b := UiTheme.button(text, icon, func(): pass, h)
		b.name = id
		b.custom_minimum_size.x = 88 if compact else 112
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = tip
		b.expand_icon = false                  # the icon at a readable size, not squeezed by the frame's margins
		b.add_theme_constant_override("icon_max_width", 24)
		if compact:
			b.add_theme_font_size_override("font_size", 16)
		grid.add_child(b)
		return b
	for d in [["TurnLeft", "anticlockwise-rotation", "Left", -1.0, "Turn the mini left (hold to keep turning)"], ["TurnRight", "clockwise-rotation", "Right", 1.0, "Turn the mini right (hold to keep turning)"]]:
		var b: Button = mk.call(d[0], d[1], d[2], d[4])
		var way: float = d[3]
		b.button_down.connect(func():
			turning = way
			set_spin(false))
		b.button_up.connect(func(): turning = 0.0)
	var zi: Button = mk.call("ZoomIn", "plus", "Closer", "Zoom in (the mouse wheel and a pinch zoom too)")
	zi.pressed.connect(func(): zoom_by(0.8))
	var zo: Button = mk.call("ZoomOut", "minus", "Farther", "Zoom out")
	zo.pressed.connect(func(): zoom_by(1.25))
	var up: Button = mk.call("ViewUp", "", "Look up", "Look higher, up to the head (when zoomed in; dragging up and down does it too)")
	up.pressed.connect(func():
		pan += 0.1
		_aim())
	var dn: Button = mk.call("ViewDown", "", "Look down", "Look lower, down to the legs and feet (when zoomed in)")
	dn.pressed.connect(func():
		pan -= 0.1
		_aim())
	var rs: Button = mk.call("ResetView", "cycle", "Reset", "Back to the first view: whole figure, front, not zoomed")
	rs.pressed.connect(reset_view)
	# the slow turning: a plain on/off switch with its words
	auto_btn = CheckButton.new()
	auto_btn.name = "AutoTurn"
	auto_btn.text = "Spin"
	auto_btn.button_pressed = spin
	auto_btn.custom_minimum_size = Vector2(88 if compact else 112, h)
	auto_btn.tooltip_text = "The mini turns slowly by itself (on or off). Turning it by hand or with a button stops it."
	if compact:
		auto_btn.add_theme_font_size_override("font_size", 16)
	auto_btn.toggled.connect(func(on): spin = on)
	col.add_child(auto_btn)
