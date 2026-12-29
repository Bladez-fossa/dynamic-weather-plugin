extends CanvasLayer
## A panel for trying out seasons and weather while the game runs.
## Press F1 to open it. It only exists when you run from the editor or a debug
## build, never in an exported release. Delete this node if you don't want it.

@export var enabled : bool = true
@export var toggle_key : Key = KEY_F1
## Print the frame rate and the weather every 5 seconds, to find out what makes it slow.
@export var write_log : bool = false

const SPEEDS := [1.0, 5.0, 20.0]
# Name and the precipitation that gives it (see CloudOrchestrator.hold_weather)
const WEATHER := [["Auto", -1.0], ["Clear", 0.0], ["Fair", 0.3], ["Grey", 0.44], ["Wet", 0.58], ["Storm", 1.0]]
# Name, the name CloudOrchestrator.hold_clouds uses, and how much of it to show
const CLOUDS := [["Cirrus", "Cirrus", 0.9], ["Cirrostratus", "Cirrostratus", 0.9],
		["Altocumulus", "Altocumulus", 0.6], ["Cumulus", "Cumulus", 0.7],
		["Stratocumulus", "Stratocumulus", 0.85], ["Stratus", "Stratus", 0.75], ["Nimbostratus", "Nimbo", 0.9], ["Cumulonimbus", "Cumulonimbus", 1.0]]

var _seasons : Node
var _clouds : Node
var _sun : Node
var _snow : Node
var _weather : Node
var _sky : Node
var _thunder : Node

var _panel : PanelContainer
var _side_panel : PanelContainer      # time and sun, on the right
var _status : Label
var _speed_label : Label
var _log_timer : float = 0.0
var _frames : int = 0
var _time_label : Label
var _snow_label : Label
var _season_toggle : CheckButton
var _season_buttons : Array[Button] = []
var _weather_buttons : Array[Button] = []
var _part_buttons : Array[Button] = []
var _cloud_buttons : Array[Button] = []
var _time_slider : HSlider
var _day_slider : HSlider
var _day_label : Label
var _snow_slider : HSlider
var _normal_day_length : float = 120.0
var _mouse_before : Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	if not enabled or not OS.is_debug_build():
		queue_free()
		return
	layer = 100
	_weather = get_parent()
	_seasons = get_node_or_null("../SeasonManager")
	_clouds = get_node_or_null("../CloudOrchestrator")
	_sun = get_node_or_null("../Sun")
	_snow = get_node_or_null("../SnowAccumulator")
	_sky = get_node_or_null("../WorldEnvironment")
	_thunder = get_node_or_null("../ThunderController")
	if _seasons == null or _clouds == null or _sun == null:
		push_warning("Season test panel: SeasonManager, CloudOrchestrator or Sun is missing.")
		queue_free()
		return
	_normal_day_length = _sun.day_length
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_build()
	_panel.hide()
	_side_panel.hide()


func _input(event: InputEvent) -> void:
	if _panel and event is InputEventKey and event.pressed and not event.echo and event.keycode == toggle_key:
		_panel.visible = not _panel.visible
		_side_panel.visible = _panel.visible
		if _panel.visible:
			# Games often hide the mouse. Give it back while the panel is open.
			_mouse_before = Input.mouse_mode
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = _mouse_before
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _panel == null:
		return
	if write_log:
		_write_log(delta)
	if not _panel.visible:
		return
	var state : DynamicWeatherState = _weather.CurrentState
	var falling := "dry"
	if state.SnowIntensity > 0.05 and state.RainIntensity > 0.05:
		falling = "sleet"
	elif state.SnowIntensity > 0.05:
		falling = "snow"
	elif state.RainIntensity > 0.05:
		falling = "rain"
	elif state.DrizzleBlend > 0.3 and state.Temperature > _weather.snowStartTemp:
		falling = "drizzle"
	var minutes := int(_sun.time_of_day * 1440.0)
	_status.text = "%.0f °C, %s    %d FPS" % [state.Temperature, falling, Engine.get_frames_per_second()]
	_time_label.text = "Time  %02d:%02d    %.0f hours of daylight" % [minutes / 60, minutes % 60, _sun.get_daylight_hours()]
	_time_slider.set_value_no_signal(_sun.time_of_day)
	_show_walking_speed()
	if _quality_label:
		_quality_label.text = "Cloud quality  " + _get_quality_name()
	_day_label.text = "Day  %d of %d" % [_seasons.day_of_season + 1, _seasons.days_per_season]
	_day_slider.set_value_no_signal(_seasons.day_of_season + 1)
	_day_slider.editable = _seasons.enabled
	if _snow:
		_snow_label.text = "Snow on the ground  %d%%" % roundi(_snow.accumulation * 100.0)
		_snow_slider.set_value_no_signal(_snow.accumulation)
	for i in _season_buttons.size():
		_season_buttons[i].set_pressed_no_signal(_seasons.enabled and _seasons.current_season == i)
	_season_toggle.set_pressed_no_signal(_seasons.enabled)


# One line every 5 seconds, to see afterwards which weather was slow and why:
# GPU = time the graphics chip needs to draw a frame, CPU = time to prepare it
func _write_log(delta: float) -> void:
	_log_timer += delta
	_frames += 1
	if _log_timer < 5.0:
		return
	var state : DynamicWeatherState = _weather.CurrentState
	var viewport := get_viewport().get_viewport_rid()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu()
	_speed_label.text = "GPU %.1f ms, CPU %.1f ms" % [gpu, cpu]
	print("%d FPS | GPU %.1f ms, CPU %.1f ms | %s day %d, %02d:00 | %.0f °C, clouds: cirrus %.1f veil %.1f alto %.1f cumulus %.1f stratocu %.1f stratus %.1f nimbo %.1f | rain %.1f snow %.1f, ground %d%% | storm cloud %s | %s, %dx%d, looking %d° up" % [
			roundi(_frames / _log_timer), gpu, cpu,
			_seasons.get_season_name() if _seasons.enabled else "no season", _seasons.day_of_season + 1, int(_sun.time_of_day * 24.0),
			state.Temperature, state.CirrusWeight, state.CirrostratusWeight, state.AltocumulusWeight, state.CumulusWeight, state.StratocumulusWeight, state.StratusWeight, state.NimboWeight,
			state.RainIntensity, state.SnowIntensity, roundi(_snow.accumulation * 100.0) if _snow else 0,
			"%.0f km" % (_clouds.storm_cloud_distance / 1000.0) if _clouds.storm_cloud_strength > 0.0 else "no",
			_get_quality_name(), get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y, _get_camera_tilt()])
	_log_timer = 0.0
	_frames = 0


func _get_quality_name() -> String:
	if _sky == null or not "cloud_quality" in _sky:
		return "no clouds"
	var quality : String = ["Low", "Medium", "High"][_sky.cloud_quality]
	return quality + " lowered to keep the speed" if _sky.is_quality_lowered() else quality


func _get_camera_tilt() -> int:
	var camera := get_viewport().get_camera_3d()
	return roundi(rad_to_deg(asin(clampf(-camera.global_basis.z.y, -1.0, 1.0)))) if camera else 0


func _pick_season(index: int) -> void:
	_seasons.set_season(index)
	_seasons.enabled = true


func _pick_weather(index: int) -> void:
	_clouds.hold_weather(WEATHER[index][1])
	_hurry()
	for button in _cloud_buttons:
		button.set_pressed_no_signal(false)


# Just after sunrise (-1) or just before sunset (1). They don't exist in an endless day or night.
func _go_to_horizon(side: float) -> void:
	_sun.day_night = 0
	_part_buttons[0].set_pressed_no_signal(true)
	_seasons.set_time_of_day(0.5 + side * (_sun.get_daylight_hours() / 48.0 - 0.012))


# Nobody wants to wait for the clouds while testing
func _hurry() -> void:
	if _sky and _sky.has_method("hurry_clouds"):
		_sky.hurry_clouds()


func _bring_storm() -> void:
	_clouds.approach_storm()
	for button in _cloud_buttons + _weather_buttons:
		button.set_pressed_no_signal(false)


# Any number of cloud types can be on together. With none, the weather decides again.
func _pick_clouds(_on: bool) -> void:
	var chosen := {}
	for i in CLOUDS.size():
		if _cloud_buttons[i].button_pressed:
			chosen[CLOUDS[i][1]] = CLOUDS[i][2]
	_clouds.hold_clouds(chosen)
	_hurry()
	for i in _weather_buttons.size():
		_weather_buttons[i].set_pressed_no_signal(chosen.is_empty() and i == 0)


# ── Building the panel ─────────────────────────────────────
func _build() -> void:
	_panel = PanelContainer.new()
	_side_panel = PanelContainer.new()
	var box := _make_panel(_panel)
	var side := _make_panel(_side_panel)
	_side_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_side_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	_status = _label(box, "")
	_status.add_theme_font_size_override("font_size", 20)
	_speed_label = _label(box, "")

	_season_toggle = CheckButton.new()
	_season_toggle.text = "Seasons"
	_season_toggle.focus_mode = Control.FOCUS_NONE
	_season_toggle.add_theme_font_size_override("font_size", 14)
	# Turning them on goes on where the calendar was
	_season_toggle.toggled.connect(func(on: bool) -> void: _seasons.enabled = on)
	box.add_child(_season_toggle)
	var names : Array[String] = []
	for season in _seasons.seasons:
		names.append(season.season_name if season else "(empty)")
	_season_buttons = _buttons(box, names, _pick_season)

	_day_label = _label(box, "")
	_day_slider = _slider(box, 1, _seasons.days_per_season, 1)
	_day_slider.value_changed.connect(func(day: float) -> void: _seasons.day_of_season = int(day) - 1)

	_label(box, "Weather")
	var kinds : Array[String] = []
	for kind in WEATHER:
		kinds.append(kind[0])
	_weather_buttons = _buttons(box, kinds, _pick_weather)
	_weather_buttons[0].set_pressed_no_signal(true)

	if _thunder and _thunder.has_method("strike"):
		var row := HBoxContainer.new()
		box.add_child(row)
		_action(row, "Strike lightning", func() -> void: _thunder.strike())
		_action(row, "Incoming storm", _bring_storm)

	_label(box, "Only these clouds (pick one or more)")
	var cloud_names : Array[String] = []
	for cloud in CLOUDS:
		cloud_names.append(cloud[0])
	_cloud_buttons = _buttons(box, cloud_names, Callable())
	for button in _cloud_buttons:
		button.button_group = null
		button.toggled.connect(_pick_clouds)

	if _sky and "cloud_quality" in _sky:
		_quality_label = _label(box, "Cloud quality")
		var levels : Array[String] = ["Low", "Medium", "High"]
		_buttons(box, levels, func(i: int) -> void:
			_sky.cloud_quality = i)[_sky.cloud_quality].set_pressed_no_signal(true)

	if _snow:
		_snow_label = _label(box, "")
		_snow_slider = _slider(box, 0.0, 1.0, 0.01)
		_snow_slider.value_changed.connect(func(amount: float) -> void: _snow.set_accumulation(amount))

	_add_walking_speed(side)
	_time_label = _label(side, "")
	_time_slider = _slider(side, 0.0, 0.999, 0.001)
	_time_slider.value_changed.connect(func(time: float) -> void: _seasons.set_time_of_day(time))

	var parts : Array[String] = ["Day and night", "Always day", "Always night"]
	_part_buttons = _buttons(side, parts, func(i: int) -> void: _sun.day_night = i)
	_part_buttons[_sun.day_night].set_pressed_no_signal(true)

	if _sky and _sky.has_method("new_dusk_colors"):
		var row := HBoxContainer.new()
		side.add_child(row)
		_action(row, "Sunrise", func() -> void: _go_to_horizon(-1.0))
		_action(row, "Sunset", func() -> void: _go_to_horizon(1.0))
		_action(row, "New colours", func() -> void: _sky.new_dusk_colors())
		_setting(side, "Strength of the colours", 0.0, 2.0, 0.05, _sky, "dusk_vividness")

	_label(side, "Clock speed")
	var speeds : Array[String] = ["Paused"]
	for speed in SPEEDS:
		speeds.append("%dx" % speed)
	var speed_buttons := _buttons(side, speeds, func(i: int) -> void:
		_sun.day_length = 1.0e9 if i == 0 else _normal_day_length / SPEEDS[i - 1])
	speed_buttons[1].set_pressed_no_signal(true)

	if "sun_brightness" in _sun:
		_setting(side, "Sun brightness", 0.0, 10.0, 0.1, _sun, "sun_brightness")
		_setting(side, "Light on the ground", 0.0, 5.0, 0.05, _sun, "sunlight_energy")
		_label(side, "Sun colour")
		var picker := ColorPickerButton.new()
		picker.color = _sun.sun_color
		picker.edit_alpha = false
		picker.focus_mode = Control.FOCUS_NONE
		picker.custom_minimum_size.y = 28
		picker.color_changed.connect(func(color: Color) -> void: _sun.sun_color = color)
		side.add_child(picker)


# ── Walking speed, only in the demo scene ───────────────────
const WALKING := {"Normal": 5.0, "Fast": 12.0, "Faster": 30.0, "Very fast": 80.0}
var _player : Node
var _walk_label : Label
var _quality_label : Label
var _walk_slider : HSlider

func _add_walking_speed(box: Control) -> void:
	_walk_label = _label(box, "")
	_walk_slider = _slider(box, 1.0, 100.0, 1.0)
	_walk_slider.value_changed.connect(func(speed: float) -> void:
		if is_instance_valid(_player):
			_player.walk_speed = speed)
	var row := HBoxContainer.new()
	box.add_child(row)
	for speed_name in WALKING:
		_action(row, speed_name, func() -> void: _walk_slider.value = WALKING[speed_name])
	_walk_slider.set_meta(&"row", row)

func _show_walking_speed() -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"weather_demo_player")
	# Your own game has its own player, so leave that alone
	for part in [_walk_label, _walk_slider, _walk_slider.get_meta(&"row")]:
		part.visible = _player != null
	if _player:
		_walk_slider.set_value_no_signal(_player.walk_speed)
		_walk_label.text = "Walking speed  %d m/s, %d with Shift" % [roundi(_player.walk_speed), roundi(_player.walk_speed * _player.sprint_factor)]


func _make_panel(panel: PanelContainer) -> VBoxContainer:
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size.x = 330
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.09, 0.10, 0.12, 0.88)
	back.set_corner_radius_all(6)
	back.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", back)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	return box


# A slider for one property of a node, with its value in the label
func _setting(box: Control, text: String, from: float, to: float, step: float, node: Node, property: String) -> void:
	var label := _label(box, "%s  %.2f" % [text, node.get(property)])
	var slider := _slider(box, from, to, step)
	slider.set_value_no_signal(node.get(property))
	slider.value_changed.connect(func(value: float) -> void:
		node.set(property, value)
		label.text = "%s  %.2f" % [text, value])


func _label(box: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	box.add_child(label)
	return label


func _action(row: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(action)
	row.add_child(button)


# A row of buttons of which one is pressed
func _buttons(box: Control, names: Array[String], action: Callable) -> Array[Button]:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	box.add_child(row)
	var group := ButtonGroup.new()
	var made : Array[Button] = []
	for i in names.size():
		var button := Button.new()
		button.text = names[i]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE      # or Space would press it
		button.add_theme_font_size_override("font_size", 14)
		var chosen := StyleBoxFlat.new()
		chosen.bg_color = Color(0.20, 0.45, 0.75)
		chosen.set_corner_radius_all(3)
		chosen.set_content_margin_all(4)
		button.add_theme_stylebox_override("pressed", chosen)
		button.add_theme_stylebox_override("hover_pressed", chosen)
		if action.is_valid():
			button.pressed.connect(action.bind(i))
		row.add_child(button)
		made.append(button)
	return made


func _slider(box: Control, from: float, to: float, step: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = from
	slider.max_value = to
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE
	slider.scrollable = false
	box.add_child(slider)
	return slider
