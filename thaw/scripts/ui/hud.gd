extends CanvasLayer
class_name Hud
## All on-screen UI, built in code: top status (money, backpack, region and global thaw meters),
## objective, toasts, minimap, floating joystick, tool belt, action buttons, and the Shop / Journal /
## Settings / popup panels.

signal joystick(v: Vector2)
signal work_held(on: bool)
signal drive_pressed
signal place_heater
signal buy_plow
signal quality_changed(q: int)

const BG := Color(0.06, 0.11, 0.2, 0.86)
const ACCENT := Color(0.35, 0.8, 1.0)
const WARM := Color(1.0, 0.72, 0.3)

var main: Node
var root: Control
var theme_res: Theme
var safe_top := 0.0
var safe_bottom := 0.0

# status
var money_label: Label
var money_shown := 0.0
var pack_bar: ProgressBar
var pack_label: Label
var region_label: Label
var region_bar: ProgressBar
var meter: Control
var meter_value := 0.0
var meter_shown := 0.0
var meter_label: Label
var objective_label: Label
var objective_panel: PanelContainer
var toasts: VBoxContainer
var minimap: TextureRect
var map_img: Image
var map_tex: ImageTexture
var map_row := 0
var map_dot: Control
# controls
var joy: Control
var joy_base: Control
var joy_knob: Control
var joy_touch := -1
var joy_origin := Vector2.ZERO
var tool_belt: HBoxContainer
var work_btn: Button
var drive_btn: Button
var shop_btn: Button
var hint_label: Label
# panels
var modal: Control
var shop_panel: Control
var shop_list: VBoxContainer
var shop_tab := 0
var shop_tabs: Array = []
var price_buttons: Array = []   # [Button, Callable cost, Callable can]
var journal_panel: Control
var settings_panel: Control
var popup_queue: Array = []
var popup: Control
var reset_armed := false

func _ready() -> void:
	layer = 5
	_make_theme()
	var sa := DisplayServer.get_display_safe_area()
	var ws := DisplayServer.window_get_size()
	if ws.y > 0 and sa.size.y > 0:
		var scale := 1280.0 / float(ws.y) if ws.x * 1280 > ws.y * 720 else 720.0 / float(ws.x)
		safe_top = max(0.0, sa.position.y * scale)
		safe_bottom = max(0.0, (ws.y - sa.end.y) * scale)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme_res
	add_child(root)
	_build_joystick()
	_build_status()
	_build_controls()
	modal = Control.new()
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(modal)
	Game.money_changed.connect(_on_money)
	Game.backpack_changed.connect(_update_pack)
	Game.notify.connect(toast)
	Game.objective_changed.connect(_update_objective)
	Game.upgraded.connect(func(_id): rebuild_tools(); _refresh_prices())
	money_shown = Game.money
	_update_pack()
	_update_objective()
	rebuild_tools()

# ---------------- theme ----------------
func _box(c: Color, r := 18, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	return s

func _make_theme() -> void:
	theme_res = Theme.new()
	theme_res.default_font_size = 26
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Roboto", "Google Sans", "Noto Sans", "sans-serif"])
	f.font_weight = 700
	theme_res.default_font = f
	theme_res.set_stylebox("panel", "PanelContainer", _box(BG, 22))
	theme_res.set_stylebox("normal", "Button", _box(Color(0.17, 0.42, 0.72), 16, Color(0.5, 0.8, 1.0, 0.5), 2))
	theme_res.set_stylebox("hover", "Button", _box(Color(0.2, 0.5, 0.82), 16, Color(0.6, 0.85, 1.0, 0.7), 2))
	theme_res.set_stylebox("pressed", "Button", _box(Color(0.1, 0.3, 0.55), 16, Color(0.6, 0.85, 1.0, 0.7), 2))
	theme_res.set_stylebox("disabled", "Button", _box(Color(0.22, 0.25, 0.3, 0.9), 16))
	theme_res.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme_res.set_color("font_color", "Button", Color(1, 1, 1))
	theme_res.set_color("font_disabled_color", "Button", Color(0.6, 0.63, 0.7))
	theme_res.set_color("font_color", "Label", Color(0.95, 0.97, 1.0))
	theme_res.set_color("font_outline_color", "Label", Color(0.02, 0.05, 0.12))
	theme_res.set_constant("outline_size", "Label", 6)
	var bg := _box(Color(0.1, 0.15, 0.25, 0.9), 10)
	bg.content_margin_top = 0
	bg.content_margin_bottom = 0
	theme_res.set_stylebox("background", "ProgressBar", bg)
	theme_res.set_stylebox("fill", "ProgressBar", _box(ACCENT, 10))
	theme_res.set_font_size("font_size", "ProgressBar", 1)
	theme_res.set_color("font_color", "ProgressBar", Color(0, 0, 0, 0))
	var grab := _box(Color(1, 1, 1), 16)
	theme_res.set_stylebox("slider", "HSlider", _box(Color(0.15, 0.22, 0.35), 8))
	theme_res.set_stylebox("grabber_area", "HSlider", _box(ACCENT, 8))
	theme_res.set_stylebox("grabber_area_highlight", "HSlider", _box(ACCENT, 8))

func _label(text: String, size := 26, c := Color(0.95, 0.97, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _button(text: String, cb: Callable, size := 26, color := Color(-1, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(func(): Sfx.play("click"); cb.call())
	if color.r >= 0.0:
		b.add_theme_stylebox_override("normal", _box(color, 16, color.lightened(0.4), 2))
		b.add_theme_stylebox_override("hover", _box(color.lightened(0.1), 16, color.lightened(0.5), 2))
		b.add_theme_stylebox_override("pressed", _box(color.darkened(0.25), 16, color.lightened(0.4), 2))
	b.focus_mode = Control.FOCUS_NONE
	return b

func _bar(fill: Color, h := 22) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(0, h)
	b.show_percentage = false
	b.add_theme_stylebox_override("fill", _box(fill, 10))
	b.max_value = 1.0
	b.step = 0.0001
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

# ---------------- status ----------------
func _build_status() -> void:
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 14
	top.offset_right = -14
	top.offset_top = 10 + safe_top
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	money_label = _label("$0", 44, Color(0.6, 1.0, 0.65))
	money_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(money_label)
	row.add_child(_button("JOURNAL", open_journal, 22))
	row.add_child(_button("MENU", open_settings, 22))
	var prow := HBoxContainer.new()
	v.add_child(prow)
	pack_label = _label("Backpack", 22)
	pack_label.custom_minimum_size.x = 250
	prow.add_child(pack_label)
	pack_bar = _bar(ACCENT)
	pack_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pack_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(pack_bar)
	var rrow := HBoxContainer.new()
	v.add_child(rrow)
	region_label = _label("Frozen Suburb 0%", 22)
	region_label.custom_minimum_size.x = 250
	rrow.add_child(region_label)
	region_bar = _bar(Color(0.55, 0.9, 0.45))
	region_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	region_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rrow.add_child(region_bar)
	# animated global thaw meter
	meter = Control.new()
	meter.custom_minimum_size = Vector2(0, 40)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.draw.connect(_draw_meter)
	v.add_child(meter)
	meter_label = _label("WORLD THAW 0.00%", 22)
	meter_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	meter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	meter.add_child(meter_label)
	# objective + minimap row
	var orow := HBoxContainer.new()
	orow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orow.add_theme_constant_override("separation", 8)
	top.add_child(orow)
	objective_panel = PanelContainer.new()
	objective_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objective_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	objective_panel.add_theme_stylebox_override("panel", _box(Color(0.1, 0.08, 0.02, 0.72), 16, WARM * Color(1, 1, 1, 0.6), 2))
	orow.add_child(objective_panel)
	objective_label = _label("", 21, Color(1.0, 0.9, 0.7))
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_panel.add_child(objective_label)
	var mp := PanelContainer.new()
	mp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mbox := _box(BG, 14)
	mbox.set_content_margin_all(6)
	mp.add_theme_stylebox_override("panel", mbox)
	orow.add_child(mp)
	map_img = Image.create(36, 95, false, Image.FORMAT_RGBA8)
	map_img.fill(Color(0.85, 0.9, 0.97))
	map_tex = ImageTexture.create_from_image(map_img)
	minimap = TextureRect.new()
	minimap.texture = map_tex
	minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	minimap.custom_minimum_size = Vector2(108, 285)
	minimap.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	minimap.stretch_mode = TextureRect.STRETCH_SCALE
	minimap.flip_v = true
	minimap.flip_h = true
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mp.add_child(minimap)
	map_dot = Control.new()
	map_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_dot.draw.connect(_draw_map_marks)
	minimap.add_child(map_dot)
	map_dot.set_anchors_preset(Control.PRESET_FULL_RECT)
	# toasts
	toasts = VBoxContainer.new()
	toasts.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toasts.offset_top = 470 + safe_top
	toasts.offset_left = -330
	toasts.offset_right = 330
	toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toasts.add_theme_constant_override("separation", 6)
	root.add_child(toasts)
	hint_label = _label("", 24, WARM)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_top = -330 - safe_bottom
	hint_label.offset_left = -340
	hint_label.offset_right = 340
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint_label)

func _draw_meter() -> void:
	var r := Rect2(Vector2.ZERO, meter.size)
	meter.draw_style_box(_box(Color(0.08, 0.12, 0.22), 12), r)
	var w: float = r.size.x * clamp(meter_shown, 0.0, 1.0)
	var vis_w: float = max(w, 6.0) if meter_shown > 0.0 else 0.0
	if vis_w > 0.0:
		# frozen blue -> spring green -> sunny gold gradient, drawn in slices
		var n := 24
		for i in n:
			var x0 := vis_w * i / n
			var x1 := vis_w * (i + 1) / n
			var t := (x0 / r.size.x)
			var c := Color(0.35, 0.7, 1.0).lerp(Color(0.45, 0.95, 0.5), clamp(t * 2.0, 0.0, 1.0)).lerp(Color(1.0, 0.8, 0.3), clamp(t * 2.0 - 1.0, 0.0, 1.0))
			meter.draw_rect(Rect2(x0, 4, x1 - x0 + 0.5, r.size.y - 8), c)
		# moving shimmer
		var tt := fmod(Time.get_ticks_msec() / 1000.0 * 0.6, 1.6) - 0.3
		var sx := tt * vis_w
		meter.draw_rect(Rect2(clamp(sx, 0, vis_w), 4, clamp(min(36.0, vis_w - sx), 0, 36), r.size.y - 8), Color(1, 1, 1, 0.28))
	meter.draw_rect(r.grow(-1), Color(0.6, 0.85, 1.0, 0.5), false, 2.0)

func _draw_map_marks() -> void:
	if main == null or main.player == null:
		return
	var s := map_dot.size
	var pp: Vector3 = main.active_pos()
	var px := Vector2((1.0 - pp.x / 72.0) * s.x, (1.0 - pp.z / 190.0) * s.y)
	map_dot.draw_circle(px, 6, Color(0.05, 0.1, 0.2))
	map_dot.draw_circle(px, 4.5, Color(1.0, 0.45, 0.15))
	var cp: Vector3 = main.world.converter_pos
	map_dot.draw_rect(Rect2(Vector2((1.0 - cp.x / 72.0) * s.x - 4, (1.0 - cp.z / 190.0) * s.y - 4), Vector2(8, 8)), Color(0.3, 0.9, 1.0))
	if main.world.gate != null:
		var gy := (1.0 - 110.0 / 190.0) * s.y
		map_dot.draw_line(Vector2(0, gy), Vector2(s.x, gy), Color(0.4, 0.7, 1.0), 2.0)

func update_minimap_rows(fields: Dictionary) -> void:
	# a few rows per frame; each pixel = 4x4 cells (2 m)
	for _r in 6:
		var py := map_row
		map_row = (map_row + 1) % 95
		var wz := py * 2.0 + 1.0
		var f: IceField = fields.suburb if wz < 110.0 else fields.industrial
		var lz := int((wz - f.position.z) / IceField.CELL)
		for px in 36:
			var lx := px * 4 + 2
			var s := 0.0
			var blocked := 0
			for dz in [-1, 1]:
				for dx in [-1, 1]:
					var i := f.idx(clampi(lx + dx, 0, f.nx - 1), clampi(lz + dz, 0, f.nz - 1))
					if f.ground[i] == IceField.G.BLOCKED:
						blocked += 1
					s += f.cell_total(i)
			var c: Color
			if blocked >= 2:
				c = Color(0.55, 0.4, 0.35)
			elif s / 4.0 > 0.02:
				c = Color(0.8, 0.9, 1.0).lerp(Color(0.45, 0.65, 0.95), clamp(s / 4.0 / 1.2, 0.0, 1.0))
			else:
				var g: int = f.ground[f.idx(clampi(lx, 0, f.nx - 1), clampi(lz, 0, f.nz - 1))]
				c = [Color(0.35, 0.75, 0.3), Color(0.3, 0.3, 0.33), Color(0.6, 0.6, 0.6), Color(0.7, 0.7, 0.7), Color(0.5, 0.38, 0.25), Color(0.2, 0.5, 0.8), Color(0.5, 0.4, 0.35), Color(0.9, 0.85, 0.6)][g]
			if wz >= 110.0 and main.world.gate != null:
				c = c.darkened(0.45)
			map_img.set_pixel(px, py, c)
	map_tex.update(map_img)
	map_dot.queue_redraw()

func _on_money() -> void:
	_refresh_prices()

func _update_pack() -> void:
	var cap := Game.capacity()
	pack_bar.value = clamp(Game.backpack / cap, 0.0, 1.0)
	var full := Game.backpack >= cap - 0.01
	pack_label.text = "Pack %s/%s" % [Game.fmt(Game.backpack), Game.fmt(cap)]
	pack_bar.add_theme_stylebox_override("fill", _box(Color(1.0, 0.45, 0.35) if full else ACCENT, 10))

func _update_objective() -> void:
	if Game.objective >= Data.OBJECTIVES.size():
		objective_label.text = "All objectives complete! Keep thawing."
		return
	var o: Dictionary = Data.OBJECTIVES[Game.objective]
	objective_label.text = "GOAL: %s\nReward $%s" % [o.text, Game.fmt(o.reward)]

func set_region(name: String, p: float) -> void:
	region_label.text = "%s %.1f%%" % [name, p * 100.0]
	region_bar.value = p

func set_global(p: float) -> void:
	meter_value = p

func toast(text: String, c := Color(1, 1, 1)) -> void:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_theme_stylebox_override("panel", _box(Color(0.05, 0.09, 0.18, 0.9), 16, c * Color(1, 1, 1, 0.7), 2))
	var l := _label(text, 24, c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(l)
	toasts.add_child(pc)
	while toasts.get_child_count() > 4:
		toasts.get_child(0).queue_free()
		toasts.remove_child(toasts.get_child(0))
	pc.modulate.a = 0.0
	var tw := pc.create_tween()
	tw.tween_property(pc, "modulate:a", 1.0, 0.2)
	tw.tween_interval(2.6)
	tw.tween_property(pc, "modulate:a", 0.0, 0.5)
	tw.tween_callback(pc.queue_free)

func set_hint(text: String) -> void:
	hint_label.text = text

func _process(delta: float) -> void:
	# animated money counter
	if abs(money_shown - Game.money) > 0.01:
		money_shown = lerp(money_shown, Game.money, clamp(delta * 8.0, 0.0, 1.0))
		if abs(money_shown - Game.money) < max(0.5, Game.money * 0.001):
			money_shown = Game.money
	money_label.text = "$" + Game.fmt(money_shown)
	meter_shown = lerp(meter_shown, meter_value, clamp(delta * 3.0, 0.0, 1.0))
	meter_label.text = "WORLD THAW %.2f%%" % (meter_shown * 100.0)
	meter.queue_redraw()
	if drive_btn:
		work_btn.modulate.a = 0.55 if Game.settings.auto else 1.0

# ---------------- controls ----------------
func _build_joystick() -> void:
	joy = Control.new()
	joy.set_anchors_preset(Control.PRESET_FULL_RECT)
	joy.mouse_filter = Control.MOUSE_FILTER_STOP
	joy.gui_input.connect(_joy_input)
	root.add_child(joy)
	joy_base = Control.new()
	joy_base.draw.connect(func():
		var r: float = 95.0 * Game.settings.joy_size
		joy_base.draw_circle(Vector2.ZERO, r, Color(0.05, 0.1, 0.2, 0.35))
		joy_base.draw_arc(Vector2.ZERO, r, 0, TAU, 48, Color(0.7, 0.9, 1.0, 0.6), 4.0))
	joy_base.visible = false
	joy.add_child(joy_base)
	joy_knob = Control.new()
	joy_knob.draw.connect(func():
		joy_knob.draw_circle(Vector2.ZERO, 42.0 * Game.settings.joy_size, Color(0.85, 0.95, 1.0, 0.85)))
	joy_base.add_child(joy_knob)

func _joy_input(e: InputEvent) -> void:
	var r: float = 95.0 * Game.settings.joy_size
	if e is InputEventScreenTouch:
		if e.pressed and joy_touch < 0:
			joy_touch = e.index
			joy_origin = e.position
			joy_base.position = e.position
			joy_knob.position = Vector2.ZERO
			joy_base.visible = true
			joy_base.queue_redraw()
			joy_knob.queue_redraw()
		elif not e.pressed and e.index == joy_touch:
			joy_touch = -1
			joy_base.visible = false
			joystick.emit(Vector2.ZERO)
	elif e is InputEventScreenDrag and e.index == joy_touch:
		var d: Vector2 = e.position - joy_origin
		if d.length() > r:
			# drag the base along so the stick never "runs out"
			joy_origin = e.position - d.normalized() * r
			joy_base.position = joy_origin
			d = d.normalized() * r
		joy_knob.position = d
		var v := d / r
		if v.length() < 0.12:
			v = Vector2.ZERO
		joystick.emit(v)

func _build_controls() -> void:
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -200 - safe_bottom
	bottom.offset_bottom = -18 - safe_bottom
	bottom.offset_left = 14
	bottom.offset_right = -14
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	var arow := HBoxContainer.new()
	arow.alignment = BoxContainer.ALIGNMENT_END
	arow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arow.add_theme_constant_override("separation", 10)
	bottom.add_child(arow)
	shop_btn = _button("SHOP", open_shop, 30, Color(0.9, 0.45, 0.15))
	shop_btn.custom_minimum_size = Vector2(150, 84)
	arow.add_child(shop_btn)
	drive_btn = _button("DRIVE", func(): drive_pressed.emit(), 30, Color(0.85, 0.65, 0.1))
	drive_btn.custom_minimum_size = Vector2(150, 84)
	drive_btn.visible = false
	arow.add_child(drive_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arow.add_child(spacer)
	work_btn = Button.new()
	work_btn.text = "USE"
	work_btn.custom_minimum_size = Vector2(150, 84)
	work_btn.add_theme_font_size_override("font_size", 30)
	work_btn.add_theme_stylebox_override("normal", _box(Color(0.2, 0.6, 0.4), 42, Color(0.6, 1.0, 0.8, 0.6), 3))
	work_btn.add_theme_stylebox_override("pressed", _box(Color(0.1, 0.45, 0.3), 42, Color(0.6, 1.0, 0.8, 0.8), 3))
	work_btn.add_theme_stylebox_override("hover", _box(Color(0.2, 0.6, 0.4), 42, Color(0.6, 1.0, 0.8, 0.6), 3))
	work_btn.focus_mode = Control.FOCUS_NONE
	work_btn.button_down.connect(func(): work_held.emit(true))
	work_btn.button_up.connect(func(): work_held.emit(false))
	# a second finger (while the other one steers) arrives as a touch, not a mouse click
	work_btn.gui_input.connect(func(e):
		if e is InputEventScreenTouch and e.index > 0:
			work_held.emit(e.pressed))
	arow.add_child(work_btn)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 92)
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	bottom.add_child(sc)
	tool_belt = HBoxContainer.new()
	tool_belt.add_theme_constant_override("separation", 8)
	sc.add_child(tool_belt)

func rebuild_tools() -> void:
	for c in tool_belt.get_children():
		c.queue_free()
	for t in Data.TOOLS:
		if not t.id in Game.tools_owned:
			continue
		var sel: bool = Game.current_tool == t.id
		var b := _button("%s\nLv %d" % [t.name.get_slice(" ", t.name.get_slice_count(" ") - 1), Game.tool_level(t.id, "power")],
			func(): main.player.set_tool(t.id); rebuild_tools(), 19,
			Color(0.95, 0.6, 0.15) if sel else Color(0.16, 0.3, 0.5))
		b.custom_minimum_size = Vector2(108, 84)
		tool_belt.add_child(b)

func show_drive(v: bool, text := "DRIVE") -> void:
	drive_btn.visible = v
	drive_btn.text = text

func _input(e: InputEvent) -> void:
	# keyboard (desktop testing): WASD
	if e is InputEventKey:
		var v := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		joystick.emit(v)

# ---------------- modal panels ----------------
func _panel(title: String) -> Array:
	close_modal()
	var dim := ColorRect.new()
	dim.color = Color(0, 0.02, 0.06, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.add_child(dim)
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pc.offset_left = 16
	pc.offset_right = -16
	pc.offset_top = 40 + safe_top
	pc.offset_bottom = -30 - safe_bottom
	pc.add_theme_stylebox_override("panel", _box(Color(0.06, 0.1, 0.19, 0.97), 24, Color(0.5, 0.8, 1.0, 0.5), 2))
	modal.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := _label(title, 38, ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := _button("CLOSE", close_modal, 24, Color(0.6, 0.2, 0.25))
	head.add_child(x)
	main.set_paused_input(true)
	return [pc, v]

func close_modal() -> void:
	for c in modal.get_children():
		c.queue_free()
	shop_panel = null
	journal_panel = null
	settings_panel = null
	popup = null
	price_buttons.clear()
	reset_armed = false
	if main:
		main.set_paused_input(false)
	if not popup_queue.is_empty():
		call_deferred("_next_popup")

func is_modal_open() -> bool:
	return modal.get_child_count() > 0

# ---- shop ----
func open_shop() -> void:
	var r := _panel("THAW SUPPLY")
	shop_panel = r[0]
	var v: VBoxContainer = r[1]
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	shop_tabs.clear()
	var names := ["TOOLS", "GEAR", "MACHINES", "SPECIAL"]
	for i in names.size():
		var b := _button(names[i], func(): shop_tab = i; _fill_shop(), 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
		shop_tabs.append(b)
	var money := _label("", 30, Color(0.6, 1.0, 0.65))
	money.name = "ShopMoney"
	v.add_child(money)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	shop_list = VBoxContainer.new()
	shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_list.add_theme_constant_override("separation", 10)
	sc.add_child(shop_list)
	_fill_shop()

func _card(title: String, desc: String, accent := ACCENT) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box(Color(0.1, 0.16, 0.28, 0.95), 18, accent * Color(1, 1, 1, 0.45), 2))
	shop_list.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pc.add_child(v)
	v.add_child(_label(title, 28, accent))
	if desc != "":
		var d := _label(desc, 21, Color(0.8, 0.86, 0.95))
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
	return v

func _price_button(parent: Control, text: String, cost: Callable, can: Callable, action: Callable) -> Button:
	var b := _button("", func():
		action.call()
		_fill_shop(), 24, Color(0.2, 0.55, 0.35))
	b.set_meta("label", text)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(b)
	price_buttons.append([b, cost, can])
	_refresh_one(price_buttons[-1])
	return b

func _refresh_one(e: Array) -> void:
	var b: Button = e[0]
	if not is_instance_valid(b):
		return
	var can: bool = e[2].call()
	var cost: float = e[1].call()
	if not can:
		b.text = "%s  -  MAX" % b.get_meta("label") if cost < 0 else b.get_meta("label")
		b.disabled = true
		return
	b.text = "%s  $%s" % [b.get_meta("label"), Game.fmt(cost)]
	b.disabled = Game.money + 0.001 < cost

func _refresh_prices() -> void:
	for e in price_buttons:
		_refresh_one(e)
	if shop_panel and is_instance_valid(shop_panel):
		var m := shop_panel.find_child("ShopMoney", true, false)
		if m:
			m.text = "You have $" + Game.fmt(Game.money)

func _fill_shop() -> void:
	if shop_list == null or not is_instance_valid(shop_list):
		return
	for c in shop_list.get_children():
		c.queue_free()
	price_buttons.clear()
	for i in shop_tabs.size():
		shop_tabs[i].add_theme_stylebox_override("normal", _box(Color(0.95, 0.6, 0.15) if i == shop_tab else Color(0.16, 0.3, 0.5), 16))
	match shop_tab:
		0: _shop_tools()
		1: _shop_gear()
		2: _shop_machines()
		3: _shop_specials()
	_refresh_prices()

func _shop_tools() -> void:
	var mats := ["powder snow", "packed snow", "thin ice", "thick ice"]
	for t in Data.TOOLS:
		var owned: bool = t.id in Game.tools_owned
		var breaks := ", ".join(mats.slice(0, t.tier))
		var v := _card(t.name + ("  (equipped)" if Game.current_tool == t.id else ""), "%s\nBreaks: %s" % [t.desc, breaks], WARM if owned else ACCENT)
		if not owned:
			_price_button(v, "BUY", func(): return float(t.cost), func(): return true, func(): Game.buy_tool(t.id); main.player.set_tool(t.id))
		else:
			var s := Game.tool_stats(t.id)
			v.add_child(_label("Power Lv %d  (%.2f m3/s)    Size Lv %d  (%.1f m)" % [Game.tool_level(t.id, "power"), s.rate, Game.tool_level(t.id, "radius"), s.radius * 2.0], 21, Color(0.7, 0.95, 0.8)))
			var h := HBoxContainer.new()
			v.add_child(h)
			_price_button(h, "POWER", func(): return Game.tool_upgrade_cost(t.id, "power") if Game.tool_level(t.id, "power") < Data.TOOL_MAX_LEVEL else -1.0,
				func(): return Game.tool_level(t.id, "power") < Data.TOOL_MAX_LEVEL, func(): Game.upgrade_tool(t.id, "power"))
			_price_button(h, "SIZE", func(): return Game.tool_upgrade_cost(t.id, "radius") if Game.tool_level(t.id, "radius") < Data.TOOL_MAX_LEVEL else -1.0,
				func(): return Game.tool_level(t.id, "radius") < Data.TOOL_MAX_LEVEL, func(): Game.upgrade_tool(t.id, "radius"))
			if Game.current_tool != t.id:
				v.add_child(_button("EQUIP", func(): main.player.set_tool(t.id); rebuild_tools(); _fill_shop(), 24))

func _level_card(u: Dictionary) -> void:
	var v := _card("%s  Lv %d/%d" % [u.name, Game.lvl(u.id), u.max], u.desc)
	_price_button(v, "UPGRADE", func(): return Game.upgrade_cost(u) if Game.lvl(u.id) < u.max else -1.0,
		func(): return Game.lvl(u.id) < u.max, func(): Game.buy_upgrade(u))

func _shop_gear() -> void:
	for u in Data.UPGRADES:
		if u.kind == "level":
			_level_card(u)

func _shop_machines() -> void:
	var v := _card("Snowplow", "A drivable plow. The blade clears a wide strip of snow and fills a cargo hopper. Drive to the Converter to unload.", WARM)
	if not Game.plow.owned:
		_price_button(v, "BUY SNOWPLOW", func(): return float(Data.PLOW_COST), func(): return true, func(): buy_plow.emit())
	else:
		v.add_child(_label("Blade %.1f m   Cargo %s   Speed %.1f m/s" % [Game.plow_width(), Game.fmt(Game.plow_capacity()), Game.plow_speed()], 21, Color(0.7, 0.95, 0.8)))
		for u in Data.PLOW_UPGRADES:
			_level_card(u)
	var hv := _card("Heater  (%d/%d placed)" % [Game.heaters.size(), Data.HEATER_MAX],
		"Automatic melting machine. Place it on the ice and it melts everything around it, storing crystals in its tank. Walk past to collect. Keeps working while you are away, until the tank is full.", Color(1.0, 0.55, 0.35))
	_price_button(hv, "PLACE HEATER HERE", func(): return Game.heater_cost() if Game.heaters.size() < Data.HEATER_MAX else -1.0,
		func(): return Game.heaters.size() < Data.HEATER_MAX, func(): place_heater.emit())
	if not Game.heaters.is_empty():
		hv.add_child(_label("Radius %.1f m   Melt %.2f m3/s   Tank %s" % [Game.heater_radius(), Game.heater_rate() * Game.power_mult(), Game.fmt(Game.heater_tank())], 21, Color(0.7, 0.95, 0.8)))
	for u in Data.HEATER_UPGRADES:
		if u.get("kind", "level") == "special":
			var sv := _card(u.name + ("  (owned)" if Game.has_special(u.id) else ""), u.desc, Color(0.8, 0.6, 1.0))
			_price_button(sv, "BUY", func(): return float(u.cost), func(): return not Game.has_special(u.id), func(): Game.buy_upgrade(u))
		else:
			_level_card(u)

func _shop_specials() -> void:
	for u in Data.UPGRADES:
		if u.kind == "special":
			var v := _card(u.name + ("  (owned)" if Game.has_special(u.id) else ""), u.desc, Color(0.8, 0.6, 1.0))
			_price_button(v, "UNLOCK", func(): return float(u.cost), func(): return not Game.has_special(u.id), func(): Game.buy_upgrade(u))

# ---- journal ----
func open_journal() -> void:
	var r := _panel("JOURNAL")
	journal_panel = r[0]
	var v: VBoxContainer = r[1]
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	sc.add_child(list)
	var st := Game.stats
	var hp: int = main.world.houses_restored
	list.add_child(_label("Found %d / %d discoveries" % [Game.found.size(), Data.DISCOVERIES.size()], 28, WARM))
	list.add_child(_label("Earned $%s   Snow cleared %.0f m3   Buildings restored %d/%d" % [Game.fmt(Game.lifetime), st.removed, hp, main.world.house_count], 21, Color(0.8, 0.88, 1.0)))
	var regions := [["suburb", "FROZEN SUBURB", 0, 24], ["industrial", "INDUSTRIAL DISTRICT", 24, 34]]
	var ids := Data.DISCOVERIES.keys()
	for reg in regions:
		var p: float = Game.region_progress.get(reg[0], 0.0)
		var locked: bool = not reg[0] in Game.unlocked
		list.add_child(_label("%s  -  %s" % [reg[1], "LOCKED" if locked else "%.1f%% thawed" % (p * 100.0)], 28, ACCENT))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		list.add_child(grid)
		for k in range(reg[2], reg[3]):
			var id: String = ids[k]
			var d: Dictionary = Data.DISCOVERIES[id]
			var got := Game.found.has(id)
			var pc := PanelContainer.new()
			pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var col := Color(1.0, 0.8, 0.3) if d.rare else ACCENT
			pc.add_theme_stylebox_override("panel", _box(Color(0.1, 0.16, 0.28, 0.95) if got else Color(0.08, 0.1, 0.15, 0.9), 14, col * Color(1, 1, 1, 0.5 if got else 0.15), 2))
			grid.add_child(pc)
			var cv := VBoxContainer.new()
			pc.add_child(cv)
			cv.add_child(_label((d.name if got else "? ? ?") + ("  *" if d.rare and got else ""), 22, col if got else Color(0.5, 0.55, 0.65)))
			var desc := _label(d.desc if got else "Still buried somewhere under the ice.", 18, Color(0.78, 0.84, 0.94) if got else Color(0.45, 0.5, 0.6))
			desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			desc.custom_minimum_size.x = 250
			cv.add_child(desc)
			if got and d.has("bonus"):
				cv.add_child(_label("Bonus: " + Data.BONUS_TEXT[d.bonus], 18, Color(0.6, 1.0, 0.6)))

# ---- settings ----
func open_settings() -> void:
	var r := _panel("MENU")
	settings_panel = r[0]
	var v: VBoxContainer = r[1]
	v.add_child(_label("Graphics", 28, ACCENT))
	var q := HBoxContainer.new()
	v.add_child(q)
	for i in 3:
		var b := _button(["LOW", "MEDIUM", "HIGH"][i], func():
			Game.settings.quality = i
			Game.save_settings()
			quality_changed.emit(i)
			open_settings(), 24, Color(0.95, 0.6, 0.15) if int(Game.settings.quality) == i else Color(0.16, 0.3, 0.5))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		q.add_child(b)
	v.add_child(_label("Low: no shadows, shorter view, fewer particles. High: longest view distance.", 19, Color(0.7, 0.78, 0.9)))
	_slider(v, "Music volume", "music")
	_slider(v, "Sound effects", "sfx")
	_slider(v, "Joystick size", "joy_size", 0.7, 1.4)
	_slider(v, "Camera distance", "zoom", 0.7, 1.5)
	var auto := CheckButton.new()
	auto.text = "Use tool automatically when facing ice"
	auto.add_theme_font_size_override("font_size", 24)
	auto.button_pressed = Game.settings.auto
	auto.toggled.connect(func(on): Game.settings.auto = on; Game.save_settings())
	auto.focus_mode = Control.FOCUS_NONE
	v.add_child(auto)
	v.add_child(_label("Your progress saves automatically.", 20, Color(0.7, 0.78, 0.9)))
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	var rb := _button("RESET ALL PROGRESS", func(): pass, 22, Color(0.55, 0.15, 0.2))
	rb.pressed.connect(func():
		if reset_armed:
			Game.reset_game()
		else:
			reset_armed = true
			rb.text = "TAP AGAIN TO ERASE EVERYTHING")
	v.add_child(rb)

func _slider(v: VBoxContainer, title: String, key: String, lo := 0.0, hi := 1.0) -> void:
	var h := HBoxContainer.new()
	v.add_child(h)
	var l := _label(title, 24)
	l.custom_minimum_size.x = 260
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.05
	s.value = Game.settings[key]
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 50
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(func(x): Game.settings[key] = x; Game.save_settings(); joy_base.queue_redraw(); joy_knob.queue_redraw())
	h.add_child(s)

# ---- popups (discoveries, region complete, welcome back) ----
func show_popup(title: String, body: String, accent: Color, big := false) -> void:
	popup_queue.append([title, body, accent, big])
	if not is_modal_open():
		_next_popup()

func _next_popup() -> void:
	if popup_queue.is_empty() or is_modal_open():
		return
	var p: Array = popup_queue.pop_front()
	var dim := ColorRect.new()
	dim.color = Color(0, 0.02, 0.06, 0.4)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.add_child(dim)
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.custom_minimum_size = Vector2(600, 0)
	pc.add_theme_stylebox_override("panel", _box(Color(0.06, 0.1, 0.2, 0.97), 26, p[2], 4))
	modal.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	pc.add_child(v)
	var t := _label(p[0], 46 if p[3] else 36, p[2])
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size.x = 560
	v.add_child(t)
	var b := _label(p[1], 25)
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size.x = 560
	v.add_child(b)
	var ok := _button("NICE!", close_modal, 30, Color(0.2, 0.55, 0.35))
	v.add_child(ok)
	popup = pc
	main.set_paused_input(true)
	# centre after layout and pop in
	await get_tree().process_frame
	if not is_instance_valid(pc):
		return
	pc.position = (root.size - pc.size) * 0.5
	pc.pivot_offset = pc.size * 0.5
	pc.scale = Vector2(0.6, 0.6)
	var tw := pc.create_tween()
	tw.tween_property(pc, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
