@tool
extends EditorPlugin

func _enter_tree():
	add_tool_menu_item("Add Weather System", _add_weather_system)

func _exit_tree():
	remove_tool_menu_item("Add Weather System")

func _add_weather_system():
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		push_warning("Dynamic Weather: open or create a scene first, then try again.")
		return

	# Build the path from this script's own folder, so it works wherever the
	# plugin is installed.
	var folder: String = get_script().resource_path.get_base_dir()
	var scene: PackedScene = load(folder.path_join("Scenes/weather_system.tscn"))
	if scene == null:
		push_error("Dynamic Weather: could not load weather_system.tscn from " + folder)
		return

	# Add to the selected node, or to the scene root if nothing is selected
	var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	var parent: Node = selected[0] if selected.size() > 0 else scene_root
	var instance: Node = scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	parent.add_child(instance, true)
	# Without an owner the node is hidden in the Scene dock and never saved
	instance.owner = scene_root
	EditorInterface.mark_scene_as_unsaved()
