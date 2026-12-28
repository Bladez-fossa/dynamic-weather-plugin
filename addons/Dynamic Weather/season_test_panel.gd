extends CanvasLayer
## A panel for trying out seasons and weather while the game runs.
## Press F1 to open it. It only exists when you run from the editor or a debug
## build, never in an exported release. Delete this node if you don't want it.

@export var enabled : bool = true
@export var toggle_key : Key = KEY_F1

const SPEEDS := [1.0, 5.0, 20.0]
# Name and the precipitation that gives it (see CloudOrchestrator.hold_weather)
const WEATHER := [["Auto", -1.0], ["Clear", 0.0], ["Fair", 0.3], ["Grey", 0.44], ["Wet", 0.58], ["Storm", 1.0]]
# Name, the name CloudOrchestrator.hold_clouds uses, and how much of it to show
const CLOUDS := [["Cirrus", "Cirrus", 0.9], ["Altocumulus", "Altocumulus", 0.6], ["Cumulus", "Cumulus", 0.7],
		["Stratus", "Stratus", 0.75], ["Nimbostratus", "Nimbo", 0.9]]

var _seasons : Node
var _clouds : Node
var _sun : Node
var _snow : Node
var _weather : Node
var _sky : Node
var _thunder : Node

var _panel : PanelContainer
var _status : Label
var _time_label : Label
var _snow_label : Label
var _season_buttons : Array[Button] = []
var _weather_buttons : Array[Button] = []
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
	_clouds = get_node_or_null("../CloudOchestrator")
	_sun = get_node_or_null("../Sun")
	_snow = get_node_or_null("../SnowAccumulator")
	_sky = get_node_or_null("../WorldEnvironment")
	_thunder = get_node_or_null("../ThunderController")
	if _seasons == null or _clouds == null or _sun == null:
		push_warning("Season test panel: SeasonManager, CloudOchestrator or Sun is missing.")
		queue_free()
		return
	_normal_day_length = _sun.day_length
	_build()
	_panel.hide()
	print("Press ", OS.get_keycode_string(toggle_key), " to open the season test panel")


func _input(event: InputEvent) -> void:
	if _panel and event is InputEventKey and event.pressed and not event.echo and event.keycode == toggle_key:
		_panel.visible = not _panel.visible
		if _panel.visible:
			# Games often hide the mouse. Give it back while the panel is open.
			_mouse_before = Input.mouse_mode
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = _mouse_before
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _panel == null or not _panel.visible:
		return
	var state : WeatherState = _weather.CurrentState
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
	_day_label.text = "Day  %d of %d" % [_seasons.day_of_season + 1, _seasons.days_per_season]
	_day_slider.set_value_no_signal(_seasons.day_of_season + 1)
	_day_slider.editable = _seasons.enabled
	if _snow:
		_snow_label.text = "Snow on the ground  %d%%" % roundi(_snow.accumulation * 100.0)
		_snow_slider.set_value_no_signal(_snow.accumulation)
	for i in _season_buttons.size():
		# The first button is "Off"
		_season_buttons[i].set_pressed_no_signal(_seasons.enabled and _seasons.current_season == i - 1 or not _seasons.enabled and i == 0)


func _pick_season(index: int) -> void:
	if index < 0:
		_seasons.enabled = false
		return
	_seasons.set_season(index)
	_seasons.enabled = true


func _pick_weather(index: int) -> void:
	_clouds.hold_weather(WEATHER[index][1])
	for button in _cloud_buttons:
		button.set_pressed_no_signal(false)


# Any number of cloud types can be on together. With none, the weather decides again.
func _pick_clouds(_on: bool) -> void:
	var chosen := {}
	for i in CLOUDS.size():
		if _cloud_buttons[i].button_pressed:
			chosen[CLOUDS[i][1]] = CLOUDS[i][2]
	_clouds.hold_clouds(chosen)
	for i in _weather_buttons.size():
		_weather_buttons[i].set_pressed_no_signal(chosen.is_empty() and i == 0)


# ── Building the panel ─────────────────────────────────────
func _build() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(12, 12)
	_panel.custom_minimum_size.x = 330
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.09, 0.10, 0.12, 0.88)
	back.set_corner_radius_all(6)
	back.set_content_margin_all(14)
	_panel.add_theme_stylebox_override("panel", back)
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)

	_status = _label(box, "")
	_status.add_theme_font_size_override("font_size", 20)

	_label(box, "Season")
	var names : Array[String] = ["Off"]
	for season in _seasons.seasons:
		names.append(season.season_name if season else "(empty)")
	_season_buttons = _buttons(box, names, func(i: int) -> void: _pick_season(i - 1))

	_day_label = _label(box, "")
	_day_slider = _slider(box, 1, _seasons.days_per_season, 1)
	_day_slider.value_changed.connect(func(day: float) -> void: _seasons.day_of_season = int(day) - 1)

	_time_label = _label(box, "")
	_time_slider = _slider(box, 0.0, 0.999, 0.001)
	_time_slider.value_changed.connect(func(time: float) -> void: _seasons.set_time_of_day(time))

	_label(box, "Clock speed")
	var speeds : Array[String] = ["Paused"]
	for speed in SPEEDS:
		speeds.append("%dx" % speed)
	var speed_buttons := _buttons(box, speeds, func(i: int) -> void:
		_sun.day_length = 1.0e9 if i == 0 else _normal_day_length / SPEEDS[i - 1])
	speed_buttons[1].set_pressed_no_signal(true)

	_label(box, "Weather")
	var kinds : Array[String] = []
	for kind in WEATHER:
		kinds.append(kind[0])
	_weather_buttons = _buttons(box, kinds, _pick_weather)
	_weather_buttons[0].set_pressed_no_signal(true)

	if _thunder and _thunder.has_method("strike"):
		var button := Button.new()
		button.text = "Strike lightning"
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 14)
		button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		button.pressed.connect(func() -> void: _thunder.strike())
		box.add_child(button)

	_label(box, "Only these clouds (pick one or more)")
	var cloud_names : Array[String] = []
	for cloud in CLOUDS:
		cloud_names.append(cloud[0])
	_cloud_buttons = _buttons(box, cloud_names, Callable())
	for button in _cloud_buttons:
		button.button_group = null
		button.toggled.connect(_pick_clouds)

	if _sky and "cloud_quality" in _sky:
		_label(box, "Cloud quality")
		var levels : Array[String] = ["Low", "Medium", "High"]
		_buttons(box, levels, func(i: int) -> void:
			_sky.cloud_quality = i
			print("Cloud quality: ", levels[i]))[_sky.cloud_quality].set_pressed_no_signal(true)

	if _snow:
		_snow_label = _label(box, "")
		_snow_slider = _slider(box, 0.0, 1.0, 0.01)
		_snow_slider.value_changed.connect(func(amount: float) -> void: _snow.set_accumulation(amount))


func _label(box: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	box.add_child(label)
	return label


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
