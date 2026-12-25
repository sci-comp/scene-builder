@tool
extends EditorPlugin

func execute():
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected_nodes: Array[Node] = selection.get_selected_nodes()
	var selected_paths: PackedStringArray = EditorInterface.get_selected_paths()

	if selected_nodes.size() != 1:
		print("[Add Audio Randomizer] Exactly one AudioStreamPlayer must be selected.")
		return

	var audio_player = selected_nodes[0]
	if not (audio_player is AudioStreamPlayer or audio_player is AudioStreamPlayer2D or audio_player is AudioStreamPlayer3D):
		print("[Add Audio Randomizer] Selected node must be an AudioStreamPlayer, AudioStreamPlayer2D, or AudioStreamPlayer3D.")
		return

	if selected_paths.is_empty():
		print("[Add Audio Randomizer] At least one audio file must be selected in FileSystem.")
		return

	var audio_extensions = ["wav", "ogg", "mp3"]
	var valid_streams = []
	
	for path in selected_paths:
		if path.get_extension().to_lower() in audio_extensions:
			var audio_stream = load(path)
			if audio_stream:
				valid_streams.append(audio_stream)
				print("[Add Audio Randomizer] Loaded: " + path.get_file())

	if valid_streams.is_empty():
		print("[Add Audio Randomizer] No valid audio files found.")
		return

	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	undo_redo.create_action("Add audio streams to randomizer", UndoRedo.MERGE_DISABLE, EditorInterface.get_edited_scene_root())

	var randomizer: AudioStreamRandomizer

	if audio_player.stream and audio_player.stream is AudioStreamRandomizer:
		randomizer = audio_player.stream
		print("[Add Audio Randomizer] Using existing AudioStreamRandomizer")
	else:
		randomizer = AudioStreamRandomizer.new()
		if audio_player.stream:
			randomizer.add_stream(0, audio_player.stream, 1.0)
		undo_redo.add_do_property(audio_player, "stream", randomizer)
		undo_redo.add_undo_property(audio_player, "stream", audio_player.stream)
		print("[Add Audio Randomizer] Created new AudioStreamRandomizer")

	var first_index: int = randomizer.streams_count
	for i in range(valid_streams.size()):
		undo_redo.add_do_method(randomizer, "add_stream", first_index + i, valid_streams[i], 1.0)
		# Each removal shifts the next stream down to the same index
		undo_redo.add_undo_method(randomizer, "remove_stream", first_index)

	undo_redo.commit_action()

	print("[Add Audio Randomizer] Added " + str(valid_streams.size()) + " streams to randomizer")
