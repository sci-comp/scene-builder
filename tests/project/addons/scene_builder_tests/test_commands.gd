@tool
extends "test_case.gd"


func run_command(command_name: String) -> void:
	for command: Dictionary in commands.commands:
		if command["name"] == command_name:
			commands.run_command(command)


## Runs a command as if these files were selected in the FileSystem dock. That selection
## can't be set from a script, so this runs a copy of the command with the files filled in.
func run_with_files(file_name: String, paths: Array, argument: Variant = null) -> void:
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(addon + "Commands/" + file_name) \
			.replace("EditorInterface.get_selected_paths()", "PackedStringArray(%s)" % var_to_str(paths))
	script.reload()
	var command: Object = script.new()
	if argument == null:
		command.execute()
	else:
		command.execute(argument)
	command.free()


func test_alphabetize_undo() -> void:
	# Every order of four children
	var letters: Array = ["A", "B", "C", "D"]
	var orders: Array = []
	for a: String in letters:
		for b: String in letters:
			for c: String in letters:
				for d: String in letters:
					if a != b and a != c and a != d and b != c and b != d and c != d:
						orders.append([a, b, c, d])
	check_equal(orders.size(), 24, "orders")
	for order: Array in orders:
		var parent: Node = add_node(Node3D.new(), "Parent" + "".join(order))
		for letter: String in order:
			add_node(Node3D.new(), letter, parent)
		select([parent])
		run_command("Alphabetize nodes")
		check_equal(names_of(parent.get_children()), letters, "sorted from %s" % [order])
		undo_history().undo()
		check_equal(names_of(parent.get_children()), order, "undo")


func test_reset_node_names() -> void:
	var nodes: Array = [add_scene(POST, "Thing"), add_scene(POST, "Post"), add_scene(POST, "Other")]
	select(nodes)
	run_command("Reset node names")
	check_equal(names_of(nodes), ["Post-n1", "Post", "Post-n2"], "names")
	undo_history().undo()
	check_equal(names_of(nodes), ["Thing", "Post", "Other"], "names after undo")


func test_reset_node_names_when_names_are_traded() -> void:
	var nodes: Array = [add_scene(POST, "Rail"), add_scene(RAIL, "Post")]
	select(nodes)
	run_command("Reset node names")
	check_equal(names_of(nodes), ["Post", "Rail"], "names")
	undo_history().undo()
	check_equal(names_of(nodes), ["Rail", "Post"], "names after undo")


func test_unique_names() -> void:
	var toolbox: GDScript = load(addon + "scene_builder_toolbox.gd")
	check_equal(toolbox.increment_name_until_unique("Fence", [&"FencePost"]), "Fence", "only a longer name exists")
	check_equal(toolbox.increment_name_until_unique("Fence", [&"Fence", &"Fence-n1"]), "Fence-n2", "name exists")


func test_select_parents_stops_at_the_scene_root() -> void:
	var node: Node = add_node(Node3D.new(), "Child")
	select([node])
	run_command("Select parents")
	check_equal(EditorInterface.get_selection().get_selected_nodes(), [root], "first time")
	run_command("Select parents")
	check_equal(EditorInterface.get_selection().get_selected_nodes(), [root], "second time")


func test_instantiate_in_a_row() -> void:
	run_with_files("instantiate_in_a_row.gd", [POST, OTHER_POST, "res://props/panel.tscn"], 5)
	var nodes: Array = root.get_children().slice(1)
	check_equal(names_of(nodes), ["Post", "Post-n1", "Panel"], "names")
	check_near(nodes[1].position, Vector3(5, 0, 0), "second position")
	undo_history().undo()
	check_equal(root.get_child_count(), 1, "nodes after undo")
	undo_history().redo()
	check_equal(root.get_child_count(), 4, "nodes after redo")


func test_swap_nodes() -> void:
	var nodes: Array = [add_scene(POST, "A"), add_scene(POST, "B"), add_scene(POST, "C")]
	var child: Node = add_node(Node3D.new(), "Child", nodes[0])
	nodes[1].position = Vector3(1, 2, 3)
	# In reverse order, with a nested node and the scene root
	select([nodes[1], nodes[0], child, root])
	run_with_files("swap_nodes.gd", [RAIL])
	check_equal(names_of(root.get_children()), ["Floor", "C", "Rail", "Rail-n1"], "after swap")
	check_equal(EditorInterface.get_edited_scene_root(), root, "scene root")
	check_near(root.get_node("Rail-n1").position, Vector3(1, 2, 3), "position")
	undo_history().undo()
	check_equal(names_of(root.get_children()), ["Floor", "A", "B", "C"], "after undo")
	check_equal(nodes[0].owner, root, "owner after undo")
	check_equal(child.owner, root, "owner of the child after undo")
	check_equal(nodes[0].get_node("Mesh").owner, nodes[0], "owner inside the instance after undo")
	undo_history().redo()
	check_equal(names_of(root.get_children()), ["Floor", "C", "Rail", "Rail-n1"], "after redo")


func test_change_places() -> void:
	var a: Node3D = add_node(Node3D.new(), "A")
	var b: Node3D = add_node(Node3D.new(), "B")
	b.transform = Transform3D(Basis.from_scale(Vector3(2, 2, 2)), Vector3(1, 0, 0))
	select([a, b])
	run_command("Change places")
	check_near(a.position, Vector3(1, 0, 0), "position")
	check_near(a.scale, Vector3(2, 2, 2), "scale")
	undo_history().undo()
	check_near(a.position, Vector3.ZERO, "position after undo")


func test_audio_players() -> void:
	save_sound("res://boop.tres")
	var parent: Node = add_node(Node3D.new(), "Sounds")
	select([parent])
	# Pretend that these resources are audio files
	run_audio("create_audio_stream_player_3d.gd", ["res://boop.tres", "res://props/notes.txt"])
	check_equal(names_of(parent.get_children()), ["boop"], "players")
	undo_history().undo()
	check_equal(parent.get_child_count(), 0, "players after undo")
	undo_history().redo()
	check_equal(parent.get_child(0).owner, root, "owner after redo")


func test_audio_randomizer() -> void:
	save_sound("res://boop.tres")
	var player: AudioStreamPlayer3D = add_node(AudioStreamPlayer3D.new(), "Player")
	select([player])
	run_audio("add_streams_to_randomizer.gd", ["res://boop.tres"])
	check(player.stream is AudioStreamRandomizer, "no randomizer")
	var randomizer: AudioStreamRandomizer = player.stream
	run_audio("add_streams_to_randomizer.gd", ["res://boop.tres", "res://boop.tres"])
	check_equal(randomizer.streams_count, 3, "streams")
	undo_history().undo()
	check_equal(randomizer.streams_count, 1, "streams after undo")
	undo_history().undo()
	check_equal(player.stream, null, "stream after undo")


func save_sound(path: String) -> void:
	ResourceSaver.save(AudioStreamWAV.new(), path)


func run_audio(file_name: String, paths: Array) -> void:
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(addon + "Commands/" + file_name) \
			.replace("EditorInterface.get_selected_paths()", "PackedStringArray(%s)" % var_to_str(paths)) \
			.replace("\"wav\"", "\"tres\"").replace("\".wav\"", "\".tres\"")
	script.reload()
	var command: Object = script.new()
	command.execute()
	command.free()


func test_popup_commands_are_freed_when_dismissed() -> void:
	for command_name: String in ["Create scene builder items", "Create StandardMaterial3D"]:
		var count: int = commands.get_child_count()
		run_command(command_name)
		await frames()
		var command: Node = commands.get_child(-1)
		command.popup_instance.hide()
		await frames()
		check_equal(commands.get_child_count(), count, "children after " + command_name)


func test_create_material_keeps_existing_file() -> void:
	ResourceSaver.save(GradientTexture1D.new(), "res://T_New.tres")
	ResourceSaver.save(GradientTexture1D.new(), "res://T_Old.tres")
	var existing := StandardMaterial3D.new()
	existing.roughness = 0.25
	ResourceSaver.save(existing, "res://MI_Old.tres")
	
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(addon + "Commands/create_standard_material_3d.gd") \
			.replace("get_editor_interface().get_selected_paths()", "PackedStringArray([\"res://T_New.tres\", \"res://T_Old.tres\"])")
	script.reload()
	var command: Node = script.new()
	add_child(command)
	command.execute()
	command._on_ok_pressed()
	check(load("res://MI_New.tres") is StandardMaterial3D, "no material was created")
	var saved: Resource = ResourceLoader.load("res://MI_Old.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	check_equal(saved.roughness, 0.25, "roughness of the existing material")
	command.queue_free()
