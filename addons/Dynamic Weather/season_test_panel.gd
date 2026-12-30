extends CanvasLayer
## A panel for trying out seasons and weather while the game runs.
## Press F1 to open it. It only exists when you run from the editor or a debug
## build, never in an exported release. Delete this node if you don't want it.

## Turn the panel off without deleting this node.
@export var enabled : bool = true
## The key that opens and closes it.
@export var toggle_key : Key = KEY_F1
## Print the frame rate and the weather every 5 seconds, to find out what makes it slow.
@export var write_log : bool = false

const SPEEDS := [1.0, 5.0, 20.0]
# The names that DynamicWeather.set_weather() knows
const WEATHER : Array[String] = ["Auto", "Clear", "Fair", "Cloudy", "Drizzle", "Rain", "Storm", "Snow"]
const SAVE_FILE := "user://dynamic_weather_test.json"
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
var _speed_timer : float = 0.0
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
	# The other parts are still getting ready
	_remember_start.call_deferred()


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
	var kind : String = _weather.get_weather()
	if state.SnowIntensity > 0.05 and state.RainIntensity > 0.05:
		kind = "sleet"
	var minutes := int(_sun.time_of_day * 1440.0)
	_status.text = "%.0f °C, %s    %d FPS" % [state.Temperature, kind, Engine.get_frames_per_second()]
	_speed_timer -= delta
	if _speed_timer <= 0.0:
		_speed_timer = 0.5      # slow enough to read
		var viewport := get_viewport().get_viewport_rid()
		_speed_label.text = "GPU %.1f ms, CPU %.1f ms per frame" % [RenderingServer.viewport_get_measured_render_time_gpu(viewport),
				RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu()]
	var indoors : float = DynamicWeatherShelter.find_for(self).get_indoors()
	if indoors > 0.05:
		_status.text += "    %d%% indoors" % roundi(indoors * 100.0)
	_time_label.text = "%02d:%02d, %.0f h of daylight" % [minutes / 60, minutes % 60, _sun.get_daylight_hours()]
	_time_slider.set_value_no_signal(_sun.time_of_day)
	_show_walking_speed()
	if _quality_label:
		_quality_label.text = "lowered to keep the speed" if _sky.is_quality_lowered() else ""
	_day_label.text = "%s, day %d of %d" % [_seasons.get_season_name(), _seasons.day_of_season + 1, _seasons.days_per_season] if _seasons.enabled else "off"
	_day_slider.set_value_no_signal(_seasons.day_of_season + 1)
	_day_slider.editable = _seasons.enabled
	if _snow:
		_snow_label.text = "%d%%" % roundi(_snow.accumulation * 100.0)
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
	_show_code("SeasonManager", "set_season_by_name(\"%s\")" % _seasons.get_season_name())
	# They are off in a new scene
	_code.text += "\n" + _code.text.get_slice(".", 0) + ".enabled = true"


func _pick_weather(index: int) -> void:
	_weather.set_weather(WEATHER[index])
	_show_code("", "set_weather(\"%s\")" % WEATHER[index].to_lower())
	_hurry()
	for button in _cloud_buttons:
		button.set_pressed_no_signal(false)


# ── The code for what you just did ──────────────────────────
# "node" is the name of the part, or "" for the weather system itself
func _show_code(node: String, code: String) -> void:
	var path := String(_weather.name) + ("/" + node if node else "")
	_code.text = ("$" + path if _weather.name.is_valid_identifier() else "$\"" + path + "\"") + "." + code
	_copy_button.disabled = false
	_copy_button.text = "Copy"


func _copy_code() -> void:
	DisplayServer.clipboard_set(_code.text)
	_copy_button.text = "Copied"


# ── Back to how the game started ────────────────────────────
# Everything this menu can change that isn't part of a saved game
func _remember_start() -> void:
	_start_data = _weather.get_save_data()
	for setting in [[_sun, "day_length"], [_sun, "sun_brightness"], [_sun, "sunlight_energy"], [_sun, "sun_color"],
			[_sky, "cloud_quality"], [_sky, "dusk_vividness"]]:
		if setting[0] and setting[1] in setting[0]:
			_start_settings.append([setting[0], setting[1], setting[0].get(setting[1])])


func _reset() -> void:
	for setting in _start_settings:
		setting[0].set(setting[1], setting[2])
	if is_instance_valid(_player):
		_player.walk_speed = WALKING["Normal"]
	_weather.load_save_data(_start_data)
	_weather.set_weather("auto")
	_refresh_controls()
	_press(_weather_buttons, 0)
	_code.text = ""
	_copy_button.disabled = true


# After a reset or a loaded game the controls have to follow
func _refresh_controls() -> void:
	for button in _cloud_buttons + _weather_buttons:
		button.set_pressed_no_signal(false)
	_press(_part_buttons, _sun.day_night)
	for follow in _followers:
		follow.call()


# Just after sunrise (-1) or just before sunset (1). They don't exist in an endless day or night.
func _go_to_horizon(side: float) -> void:
	_sun.day_night = 0
	_part_buttons[0].set_pressed_no_signal(true)
	_seasons.set_time_of_day(0.5 + side * (_sun.get_daylight_hours() / 48.0 - 0.012))
	_show_code("SeasonManager", "set_time_of_day(%.2f)" % _seasons.get_time_of_day())


# Nobody wants to wait for the clouds while testing
func _hurry() -> void:
	if _sky and _sky.has_method("hurry_clouds"):
		_sky.hurry_clouds()


# This is all your own game needs as well: put the Dictionary in your save file
func _save() -> void:
	var file := FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(_weather.get_save_data()))
		file.close()
	_describe_save()
	_show_code("", "get_save_data()")


func _load() -> void:
	var data : Variant = _read_save()
	if data == null:
		return
	_weather.load_save_data(data)
	_refresh_controls()
	_show_code("", "load_save_data(data)")


func _read_save() -> Variant:
	if not FileAccess.file_exists(SAVE_FILE):
		return null
	var data : Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_FILE))
	return data if data is Dictionary else null


func _describe_save() -> void:
	var data : Variant = _read_save()
	if data == null or not data.has("Sun"):
		_save_label.text = "nothing saved yet"
		_load_button.disabled = true
		return
	_load_button.disabled = false
	var minutes := int(data["Sun"]["time_of_day"] * 1440.0)
	_save_label.text = "saved at %02d:%02d, %.0f °C" % [minutes / 60, minutes % 60, data["now"]["Temperature"]]


func _bring_storm() -> void:
	_clouds.approach_storm()
	_show_code("CloudOrchestrator", "approach_storm()")
	for button in _cloud_buttons + _weather_buttons:
		button.set_pressed_no_signal(false)


# Any number of cloud types can be on together. With none, the weather decides again.
func _pick_clouds(_on: bool) -> void:
	var chosen := {}
	for i in CLOUDS.size():
		if _cloud_buttons[i].button_pressed:
			chosen[CLOUDS[i][1]] = CLOUDS[i][2]
	_clouds.hold_clouds(chosen)
	_show_code("CloudOrchestrator", "hold_clouds(%s)" % JSON.stringify(chosen).replace(":", ": ").replace(",", ", "))
	_hurry()
	for i in _weather_buttons.size():
		_weather_buttons[i].set_pressed_no_signal(chosen.is_empty() and i == 0)


# ── Building the panel ─────────────────────────────────────
const ACCENT := Color(0.45, 0.76, 1.0)         # headings
const QUIET := Color(0.68, 0.72, 0.78)         # small print
const CHOSEN := Color(0.16, 0.44, 0.78)
const BUTTON := Color(0.20, 0.22, 0.26)

func _build() -> void:
	_panel = PanelContainer.new()
	_side_panel = PanelContainer.new()
	var box := _make_panel(_panel)
	var side := _make_panel(_side_panel)
	_side_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_side_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	# Left: what the weather is like
	_status = _label(box, "")
	_status.add_theme_font_size_override("font_size", 20)
	_speed_label = _small(box, "")
	_action(_row(box), "Reset everything", _reset).tooltip_text = "Back to how the game started"

	var weather := _section(box, "Weather")
	_weather_buttons = _buttons(weather, WEATHER, _pick_weather)
	_weather_buttons[0].set_pressed_no_signal(true)
	if _thunder and _thunder.has_method("strike"):
		var row := _row(weather)
		_action(row, "Strike lightning", func() -> void:
			_thunder.strike()
			_show_code("ThunderController", "strike()"))
		_action(row, "Incoming storm", _bring_storm)

	var code := _section(box, "Code")
	_small(code, "Does what you clicked last, from your own script:")
	_code = _label(code, "")
	_code.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_code.custom_minimum_size.x = 300
	_copy_button = _action(_row(code), "Copy", _copy_code)
	_copy_button.disabled = true

	var season := _section(box, "Season")
	_day_label = season.get_meta(&"value")
	_season_toggle = CheckButton.new()
	_season_toggle.text = "Use seasons"
	_season_toggle.focus_mode = Control.FOCUS_NONE
	_season_toggle.add_theme_font_size_override("font_size", 14)
	# Turning them on goes on where the calendar was
	_season_toggle.toggled.connect(func(on: bool) -> void:
		_seasons.enabled = on
		_show_code("SeasonManager", "enabled = %s" % on))
	season.add_child(_season_toggle)
	var names : Array[String] = []
	for one in _seasons.seasons:
		names.append(one.season_name if one else "(empty)")
	_season_buttons = _buttons(season, names, _pick_season)
	_day_slider = _slider(season, 1, _seasons.days_per_season, 1)
	_day_slider.tooltip_text = "Day of the season"
	_day_slider.value_changed.connect(func(day: float) -> void:
		_seasons.day_of_season = int(day) - 1
		_show_code("SeasonManager", "day_of_season = %d" % _seasons.day_of_season))

	if _snow:
		var snow := _section(box, "Snow on the ground")
		_snow_label = snow.get_meta(&"value")
		_snow_slider = _slider(snow, 0.0, 1.0, 0.01)
		_snow_slider.value_changed.connect(func(amount: float) -> void:
			_snow.set_accumulation(amount)
			_show_code("SnowAccumulator", "set_accumulation(%.2f)" % amount))

	var clouds := _section(box, "Clouds", false)
	_small(clouds, "Show only these. Pick one or more.")
	var cloud_names : Array[String] = []
	for cloud in CLOUDS:
		cloud_names.append(cloud[0])
	_cloud_buttons = _buttons(clouds, cloud_names, Callable())
	for button in _cloud_buttons:
		button.button_group = null
		button.toggled.connect(_pick_clouds)

	# Right: time, looks and tools
	var time := _section(side, "Time")
	_time_label = time.get_meta(&"value")
	_time_slider = _slider(time, 0.0, 0.999, 0.001)
	_time_slider.value_changed.connect(func(now: float) -> void:
		_seasons.set_time_of_day(now)
		_show_code("SeasonManager", "set_time_of_day(%.2f)" % now))
	if _sky:
		var row := _row(time)
		_action(row, "Sunrise", func() -> void: _go_to_horizon(-1.0))
		_action(row, "Sunset", func() -> void: _go_to_horizon(1.0))
	var parts : Array[String] = ["Day and night", "Always day", "Always night"]
	_part_buttons = _buttons(time, parts, func(i: int) -> void:
		_sun.day_night = i
		_show_code("Sun", "day_night = %d" % i))
	_part_buttons[_sun.day_night].set_pressed_no_signal(true)
	_small(time, "Clock speed")
	var speeds : Array[String] = ["Paused"]
	for speed in SPEEDS:
		speeds.append("%dx" % speed)
	var speed_buttons := _buttons(time, speeds, func(i: int) -> void:
		_sun.day_length = 1.0e9 if i == 0 else _normal_day_length / SPEEDS[i - 1]
		_show_code("Sun", "day_length = %.0f" % _sun.day_length))
	_follow(func() -> void:
		for i in speed_buttons.size():
			var length : float = 1.0e9 if i == 0 else _normal_day_length / SPEEDS[i - 1]
			speed_buttons[i].set_pressed_no_signal(is_equal_approx(_sun.day_length, length)))

	if _sky and "cloud_quality" in _sky:
		var quality := _section(side, "Cloud quality")
		_quality_label = quality.get_meta(&"value")
		var levels : Array[String] = ["Low", "Medium", "High"]
		var level_buttons := _buttons(quality, levels, func(i: int) -> void:
			_sky.cloud_quality = i
			_show_code("WorldEnvironment", "cloud_quality = %d" % i))
		_follow(func() -> void: _press(level_buttons, _sky.cloud_quality))

	var saving := _section(side, "Save and load")
	_save_label = saving.get_meta(&"value")
	var save_row := _row(saving)
	_action(save_row, "Save", _save)
	_load_button = _action(save_row, "Load", _load)
	_describe_save()

	_add_walking_speed(side)

	if "sun_brightness" in _sun:
		var sun := _section(side, "Sun and colours", false)
		_setting(sun, "Sun brightness", 0.0, 10.0, 0.1, _sun, "sun_brightness")
		_setting(sun, "Light on the ground", 0.0, 5.0, 0.05, _sun, "sunlight_energy")
		_small(sun, "Sun colour")
		var picker := ColorPickerButton.new()
		picker.edit_alpha = false
		picker.focus_mode = Control.FOCUS_NONE
		picker.custom_minimum_size.y = 28
		picker.color_changed.connect(func(color: Color) -> void:
			_sun.sun_color = color
			_show_code("Sun", "sun_color = Color(\"%s\")" % color.to_html(false)))
		_follow(func() -> void: picker.color = _sun.sun_color)
		sun.add_child(picker)
		if _sky and _sky.has_method("new_dusk_colors"):
			_setting(sun, "Sunrise and sunset colours", 0.0, 2.0, 0.05, _sky, "dusk_vividness")
			_action(_row(sun), "New colours", func() -> void:
				_sky.new_dusk_colors()
				_show_code("WorldEnvironment", "new_dusk_colors()"))

	_small(side, "%s closes this menu" % OS.get_keycode_string(toggle_key))


# ── Walking speed, only in the demo scene ───────────────────
const WALKING := {"Normal": 5.0, "Fast": 12.0, "Faster": 30.0, "Very fast": 80.0}
var _player : Node
var _walk_section : Control
var _walk_label : Label
var _quality_label : Label
var _save_label : Label
var _code : Label
var _copy_button : Button
var _followers : Array[Callable] = []
var _start_data : Dictionary = {}
var _start_settings : Array = []
var _load_button : Button
var _walk_slider : HSlider

func _add_walking_speed(box: Control) -> void:
	var walking := _section(box, "Walking speed")
	_walk_section = walking.get_parent()
	_walk_label = walking.get_meta(&"value")
	_walk_slider = _slider(walking, 1.0, 100.0, 1.0)
	_walk_slider.value_changed.connect(func(speed: float) -> void:
		if is_instance_valid(_player):
			_player.walk_speed = speed)
	var row := _row(walking)
	for speed_name in WALKING:
		_action(row, speed_name, func() -> void: _walk_slider.value = WALKING[speed_name])

func _show_walking_speed() -> void:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"weather_demo_player")
	# Your own game has its own player, so leave that alone
	_walk_section.visible = _player != null
	if _player:
		_walk_slider.set_value_no_signal(_player.walk_speed)
		_walk_label.text = "%d m/s, Shift %d" % [roundi(_player.walk_speed), roundi(_player.walk_speed * _player.sprint_factor)]


# ── Parts ───────────────────────────────────────────────────
func _make_panel(panel: PanelContainer) -> VBoxContainer:
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size.x = 364      # also wide enough with a scroll bar
	var back := _flat(Color(0.07, 0.08, 0.10, 0.90), 8)
	back.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", back)
	add_child(panel)
	# In a small window you scroll, so nothing falls off the screen
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_right", 10)      # room for the scroll bar
	margin.custom_minimum_size.x = 330
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	var fit := func() -> void:
		var room := get_viewport().get_visible_rect().size.y - 48.0
		scroll.custom_minimum_size.y = minf(margin.get_combined_minimum_size().y, room)
		panel.reset_size()
	margin.minimum_size_changed.connect(fit)
	get_viewport().size_changed.connect(fit)
	fit.call_deferred()
	return box


# A heading you can click to fold its part of the menu away. Its value, on the right, stays
# visible. Returns the box for what belongs under it.
func _section(box: Control, title: String, open: bool = true) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	box.add_child(section)
	if box.get_child_count() > 1:      # no line above the very first one
		section.add_child(HSeparator.new())

	var heading := Button.new()
	heading.text = title
	heading.flat = true
	heading.alignment = HORIZONTAL_ALIGNMENT_LEFT
	heading.focus_mode = Control.FOCUS_NONE
	heading.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	heading.tooltip_text = "Click to fold or unfold"
	heading.add_theme_font_size_override("font_size", 17)
	for state in ["font_color", "font_pressed_color"]:
		heading.add_theme_color_override(state, ACCENT)
	for state in ["icon_normal_color", "icon_pressed_color"]:
		heading.add_theme_color_override(state, ACCENT * 2.5)      # the arrows are dark grey
	for state in ["font_hover_color", "font_hover_pressed_color", "icon_hover_color", "icon_hover_pressed_color"]:
		heading.add_theme_color_override(state, Color.WHITE)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		heading.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	section.add_child(heading)

	var value := Label.new()
	value.set_anchors_preset(Control.PRESET_FULL_RECT)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.add_theme_font_size_override("font_size", 14)
	heading.add_child(value)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	content.set_meta(&"value", value)
	section.add_child(content)

	var fold := func(show_it: bool) -> void:
		content.visible = show_it
		heading.icon = heading.get_theme_icon("arrow" if show_it else "arrow_collapsed", "Tree")
	heading.pressed.connect(func() -> void: fold.call(not content.visible))
	fold.call(open)
	return content


func _flat(color: Color, corner: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(corner)
	return style


func _row(box: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 5)
	row.add_theme_constant_override("v_separation", 5)
	box.add_child(row)
	return row


# A slider for one property of a node, with its value in the label
func _setting(box: Control, text: String, from: float, to: float, step: float, node: Node, property: String) -> void:
	var label := _small(box, "")
	var slider := _slider(box, from, to, step)
	var show_value := func() -> void:
		slider.set_value_no_signal(node.get(property))
		label.text = "%s  %.2f" % [text, node.get(property)]
	_follow(show_value)
	slider.value_changed.connect(func(value: float) -> void:
		node.set(property, value)
		show_value.call()
		_show_code(node.name, "%s = %.2f" % [property, value]))


# Without the signals. In code, pressing one button of a row doesn't release the others.
func _press(buttons: Array[Button], chosen: int) -> void:
	for i in buttons.size():
		buttons[i].set_pressed_no_signal(i == chosen)


# Keeps a control the same as the value it belongs to, also after a reset
func _follow(action: Callable) -> void:
	_followers.append(action)
	action.call()


func _label(box: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	box.add_child(label)
	return label


func _small(box: Control, text: String) -> Label:
	var label := _label(box, text)
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", QUIET)
	return label


# Does something once. It has an outline, so it looks different from a choice.
func _action(row: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	_style(button, text, true)
	button.pressed.connect(action)
	row.add_child(button)
	return button


# A row of buttons of which one is pressed
func _buttons(box: Control, names: Array[String], action: Callable) -> Array[Button]:
	var row := _row(box)
	var group := ButtonGroup.new()
	var made : Array[Button] = []
	for i in names.size():
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		_style(button, names[i], false)
		if action.is_valid():
			button.pressed.connect(action.bind(i))
		row.add_child(button)
		made.append(button)
	return made


func _style(button: Button, text: String, outline: bool) -> void:
	button.text = text
	button.focus_mode = Control.FOCUS_NONE      # or Space would press it
	button.add_theme_font_size_override("font_size", 14)
	var looks := {
		"normal": Color(BUTTON, 0.0) if outline else BUTTON,
		"disabled": Color(BUTTON, 0.0),
		"hover": BUTTON.lightened(0.15),
		"pressed": CHOSEN,
		"hover_pressed": CHOSEN.lightened(0.1),
	}
	for look in looks:
		var style := _flat(looks[look], 4)
		style.content_margin_left = 9
		style.content_margin_right = 9
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		if outline:
			style.set_border_width_all(1)
			style.border_color = Color(QUIET, 0.2 if look == "disabled" else 0.6)
		button.add_theme_stylebox_override(look, style)


func _slider(box: Control, from: float, to: float, step: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = from
	slider.max_value = to
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE
	slider.scrollable = false
	box.add_child(slider)
	return slider
