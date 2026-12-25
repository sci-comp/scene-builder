@tool
extends EditorPlugin
class_name SceneBuilderDock

const ForwardAxis = SceneBuilderToolbox.ForwardAxis
const TransformMode = SceneBuilderToolbox.TransformMode

const ITEM_BUTTON_SIZE: int = 80
const MIN_GRID_COLUMNS: int = 4

# Every tile is an instance of the item's scene
const MAX_TILES: int = 256
const MIN_TILE_SPACING: float = 0.05

# Less room than this between two surfaces is not a place for an item. When tiling, the
# height of the item is used instead, but tall items should still stay below a ceiling.
const MIN_CLEARANCE: float = 0.1
const MAX_CLEARANCE: float = 1.0
const MAX_SURFACES: int = 8

# Transform mode started by each number key: [without shift, with shift]
const TRANSFORM_MODE_KEYS: Dictionary = {
	KEY_1: [TransformMode.ROTATION_X, TransformMode.POSITION_X],
	KEY_2: [TransformMode.ROTATION_Y, TransformMode.POSITION_Y],
	KEY_3: [TransformMode.ROTATION_Z, TransformMode.POSITION_Z],
	KEY_4: [TransformMode.SCALE, TransformMode.NONE],
}

# Shared with the plugin and the commands, set through update_config()
var config: SceneBuilderConfig

var _is_reloading: bool = false
# Collections that changed while a reload was already running
var _pending_collection_refreshes: Array[String] = []

# Paths
var data_dir: String = ""
var path_to_collection_names: String

# Constants
var num_collections: int = 24
var num_palettes: int = 5

# Palette state
var current_palette_index: int = 0
var all_collection_names: Array[Array] = []  # 5 arrays of 24 names each
var all_collection_colors: Array[Array] = []  # 5 arrays of 24 colors each

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var undo_redo: EditorUndoRedoManager

# Godot controls
var base_control: Control

# SceneBuilderDock controls
var scene_builder_dock: VBoxContainer
var tab_containers: Array[TabContainer] = []  # One per palette
var btns_collection_tabs_by_palette: Array[Array] = []  # 5 arrays of 24 buttons
var tab_container: TabContainer  # Current active tab container
var btns_collection_tabs: Array = []  # Current active buttons (reference to one palette)
# Options
var btn_use_surface_normal: CheckButton
var btn_use_local_space: CheckButton
var btn_surface_normal_x: CheckBox
var btn_surface_normal_y: CheckBox
var btn_surface_normal_z: CheckBox
var btn_parent_node_selector: Button
var btn_group_surface_orientation: ButtonGroup
var btn_find_world_3d: Button
var btn_reload_all_items: Button
var btn_clear_items: Button
var btn_force_root_node: CheckButton
# Fence Tool
var spinbox_spacing_multiplier: SpinBox
var option_forward_axis: OptionButton
var spinbox_position_jitter_x: SpinBox
var spinbox_position_jitter_y: SpinBox
var spinbox_position_jitter_z: SpinBox
var spinbox_rotation_jitter_x: SpinBox
var spinbox_rotation_jitter_y: SpinBox
var spinbox_rotation_jitter_z: SpinBox
var btn_place_fence: Button
# Snap
var checkbox_snap_enabled: CheckButton
var spinbox_translate_snap: SpinBox
var spinbox_rotate_snap: SpinBox
var spinbox_scale_snap: SpinBox
var spinbox_tile_gap: SpinBox
var btn_enable_plane: CheckButton
var option_plane_mode: OptionButton  
var spinbox_plane_y_pos: SpinBox
# Misc
var btn_disable_hotkeys: CheckButton

# Indicators
var lbl_indicator_x: Label
var lbl_indicator_y: Label
var lbl_indicator_z: Label
var lbl_indicator_scale: Label

# Updated with update_world_3d()
var editor: EditorInterface
var physics_space: PhysicsDirectSpaceState3D
var world3d: World3D
var viewport: Viewport
var camera: Camera3D
var scene_root: Node3D

# Updated when reloading all collections
var collection_names: Array[String] = []
var items_by_collection: Dictionary = {} # A dictionary of dictionaries
var ordered_keys_by_collection: Dictionary = {}
# [collection_name][item_name] is an array, since a collection may be shown in several palettes
var item_highlighters_by_collection: Dictionary = {}
# Also updated on tab button click
var selected_collection: Dictionary = {}
var selected_collection_name: String = ""
var selected_collection_index: int = 0
# Also updated on item click
var selected_item_data: Dictionary = {}
var selected_item_name: String = ""
var preview_instance: Node3D = null
var preview_instance_rid_array: Array[RID] = []
var selected_parent_node: Node3D = null

var placement_mode_enabled: bool = false
var current_transform_mode: TransformMode = TransformMode.NONE
var is_dragging_to_rotate: bool = false
var rotation_sensitivity := 0.01

func is_transform_mode_enabled() -> bool:
	return current_transform_mode != TransformMode.NONE

# Preview item
var pos_offset: Vector3 = Vector3.ZERO
var rot_offset: float = 0
var scale_offset: float = 0
var random_offset_y: float = 0
var original_preview_position: Vector3 = Vector3.ZERO
var original_preview_basis: Basis = Basis.IDENTITY
var original_preview_scale: Vector3 = Vector3.ONE
var original_mouse_position: Vector2 = Vector2.ONE
# State to restore when a transform mode is cancelled
var transform_before_mode: Transform3D = Transform3D.IDENTITY
var pos_offset_before_mode: Vector3 = Vector3.ZERO
var scene_builder_temp: Node # Used as a parent to the preview item

# Tiling (shift + drag)
var is_tiling: bool = false
var is_tiling_area: bool = false # A single line otherwise
var tile_anchor: Dictionary = {} # The surface below the first tile
var tile_drag_start: Vector3 = Vector3.ZERO
var tile_directions: Array[Vector3] = []
var tile_spacing: Vector2 = Vector2.ONE
var tile_clearance: float = MIN_CLEARANCE
var is_tile_limit_reported: bool = false
# Keys are Vector2i, with the first tile at (0, 0)
var tiles: Dictionary = {} # {node, surface}, the first node is the preview itself
var tile_rolls: Dictionary = {} # Kept until the drag ends, so that tiles don't flicker

var updater: SceneBuilderUpdater
var database: SceneBuilderDatabase
var thumbnail_generator: SceneBuilderThumbnailGenerator
var database_path: String


# ---- Notifications -----------------------------------------------------------


func _enter_tree() -> void:
	if config == null:
		config = SceneBuilderConfig.new()
	
	path_to_collection_names = config.root_dir + "collection_names.tres"
	
	editor = get_editor_interface()
	undo_redo = get_undo_redo()
	base_control = editor.get_base_control()

	#region Initialize controls for the SceneBuilderDock
	
	scene_builder_dock = load(SceneBuilderToolbox.ADDON_DIR + "scene_builder_dock.tscn").instantiate()
	
	add_control_to_dock(EditorPlugin.DOCK_SLOT_RIGHT_UL, scene_builder_dock)
	
	# Options tab
	btn_use_surface_normal = scene_builder_dock.get_node("%UseSurfaceNormal")
	btn_use_local_space = scene_builder_dock.get_node("%UseLocalSpace")
	btn_surface_normal_x = scene_builder_dock.get_node("%Orientation/ButtonGroup/X")
	btn_surface_normal_y = scene_builder_dock.get_node("%Orientation/ButtonGroup/Y")
	btn_surface_normal_z = scene_builder_dock.get_node("%Orientation/ButtonGroup/Z")
	
	btn_parent_node_selector = scene_builder_dock.get_node("%ParentNodeSelector")
	btn_parent_node_selector.set_script(load(SceneBuilderToolbox.ADDON_DIR + "scene_builder_node_path_selector.gd"))
	btn_parent_node_selector.path_selected.connect(_on_parent_node_selected)
	
	#
	btn_group_surface_orientation = ButtonGroup.new()
	btn_surface_normal_x.button_group = btn_group_surface_orientation
	btn_surface_normal_y.button_group = btn_group_surface_orientation
	btn_surface_normal_z.button_group = btn_group_surface_orientation
	#
	btn_find_world_3d = scene_builder_dock.get_node("%FindWorld3D")
	btn_reload_all_items = scene_builder_dock.get_node("%ReloadAllItems")
	btn_clear_items = scene_builder_dock.get_node("%ClearItems")
	btn_disable_hotkeys = scene_builder_dock.get_node("%DisableHotkeys")
	btn_force_root_node = scene_builder_dock.get_node("%ForceRootNode")
	btn_find_world_3d.pressed.connect(update_world_3d)
	btn_reload_all_items.pressed.connect(reload_all_items)
	btn_force_root_node.toggled.connect(on_force_root_toggled)
	btn_clear_items.pressed.connect(clear_items)
	
	# Fence Tool tab
	spinbox_spacing_multiplier = scene_builder_dock.get_node("%Fence/SpacingMultiplier/SpinBox")
	option_forward_axis = scene_builder_dock.get_node("%Fence/ForwardAxis/OptionButton")
	spinbox_position_jitter_x = scene_builder_dock.get_node("%Fence/PositionJitter/X")
	spinbox_position_jitter_y = scene_builder_dock.get_node("%Fence/PositionJitter/Y")
	spinbox_position_jitter_z = scene_builder_dock.get_node("%Fence/PositionJitter/Z")
	spinbox_rotation_jitter_x = scene_builder_dock.get_node("%Fence/RotationJitter/X")
	spinbox_rotation_jitter_y = scene_builder_dock.get_node("%Fence/RotationJitter/Y")
	spinbox_rotation_jitter_z = scene_builder_dock.get_node("%Fence/RotationJitter/Z")
	btn_place_fence = scene_builder_dock.get_node("%Fence/PlaceFence")
	btn_place_fence.pressed.connect(place_fence)
	
	# Setup snap controls
	checkbox_snap_enabled = scene_builder_dock.get_node("%EnableSnap")
	spinbox_translate_snap = scene_builder_dock.get_node("%TranslateSnap/SpinBox")
	spinbox_rotate_snap = scene_builder_dock.get_node("%RotateSnap/SpinBox")
	spinbox_scale_snap = scene_builder_dock.get_node("%ScaleSnap/SpinBox")
	spinbox_tile_gap = scene_builder_dock.get_node("%TileGap/SpinBox")
	btn_enable_plane = scene_builder_dock.get_node("%EnablePlane")
	option_plane_mode = scene_builder_dock.get_node("%PlaneMode") 
	spinbox_plane_y_pos = scene_builder_dock.get_node("%PlaneYPosition")
	
	# Misc
	btn_disable_hotkeys.button_pressed = config.disable_hotkeys
	btn_disable_hotkeys.pressed.connect(disable_hotkeys)
	checkbox_snap_enabled.toggled.connect(_on_snapping_toggled)
	btn_use_local_space.toggled.connect(_on_snapping_toggled)
	
	updater = SceneBuilderUpdater.new()
	add_child(updater)
	updater.set_up(scene_builder_dock.get_node("Settings/Tab/Misc"), scene_builder_dock.get_node("%UpdateBranch"),
			scene_builder_dock.get_node("%UpdateButton"), scene_builder_dock.get_node("%InstalledVersion"))
	
	# Indicators
	lbl_indicator_x = scene_builder_dock.get_node("%Indicators/1")
	lbl_indicator_y = scene_builder_dock.get_node("%Indicators/2")
	lbl_indicator_z = scene_builder_dock.get_node("%Indicators/3")
	lbl_indicator_scale = scene_builder_dock.get_node("%Indicators/4")
	
	#endregion
	
	database_path = config.root_dir + "scene_builder_database.tres"
	load_database_from_disk()
	thumbnail_generator = SceneBuilderThumbnailGenerator.new()
	add_child(thumbnail_generator)
	
	var palette_container: TabContainer = scene_builder_dock.get_node("%PaletteContainer")
	palette_container.tab_changed.connect(on_palette_changed)

	for palette_idx in range(num_palettes):
		var tc: TabContainer = scene_builder_dock.get_node("%%PaletteContainer/Palette %d/TabContainer" % (palette_idx + 1))
		tab_containers.append(tc)
		
		var palette_buttons: Array = []
		for i in range(num_collections):
			var btn: Button = scene_builder_dock.get_node("%%PaletteContainer/Palette %d/Panel/Grid/%s" % [palette_idx + 1, str(i + 1)])
			btn.pressed.connect(select_collection.bind(i))
			btn.set_drag_forwarding(Callable(), _can_drop_scenes, _drop_scenes_on_collection_button.bind(palette_idx, i))
			palette_buttons.append(btn)
			
			var grid: GridContainer = _get_grid(palette_idx, i)
			var scroll_container: ScrollContainer = grid.get_parent()
			# Otherwise the columns set a minimum width, and a widened dock could not shrink again
			scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
			scroll_container.resized.connect(_update_grid_columns.bind(grid))
			for drop_target: Control in [grid, scroll_container]:
				drop_target.set_drag_forwarding(Callable(), _can_drop_scenes, _drop_scenes_on_selected_collection)
		btns_collection_tabs_by_palette.append(palette_buttons)

	# Set current reference
	btns_collection_tabs = btns_collection_tabs_by_palette[current_palette_index]
	tab_container = tab_containers[current_palette_index]

	#
	call_deferred("_delayed_reload")
	update_world_3d()


func _delayed_reload() -> void:
	# Items are looked up by UID, and UIDs are only known once the scan is done
	while is_inside_tree() and EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	if is_inside_tree():
		await reload_all_items()


func _exit_tree() -> void:
	if not is_instance_valid(scene_builder_dock):
		return
	end_placement_mode()
	remove_control_from_docks(scene_builder_dock)
	scene_builder_dock.queue_free()


func _process(_delta: float) -> void:
	if not placement_mode_enabled:
		return
	
	if not is_instance_valid(scene_root) or not scene_root.is_inside_tree():
		print("[SceneBuilderDock] Scene root invalid, ending placement mode")
		end_placement_mode()
		return
	
	if not is_instance_valid(preview_instance) or not preview_instance.is_inside_tree():
		print("[SceneBuilderDock] The preview was removed, ending placement mode")
		end_placement_mode()
		return
	
	if is_transform_mode_enabled() or is_dragging_to_rotate:
		return
	
	if is_tiling:
		_update_tiles()
		return
	
	# Update preview item position
	var surface: Dictionary = _find_surface_under_mouse()
	if surface.is_empty():
		return
	_put_on_surface(preview_instance, surface, random_offset_y)


## Returns {position, normal, is_collider}, or an empty dictionary. The position is snapped.
func _find_surface_under_mouse() -> Dictionary:
	refresh_preview_instance_rid_array()
	var result: Dictionary = perform_raycast_with_exclusion(preview_instance_rid_array)
	if result.is_empty():
		return {}
	
	var surface: Dictionary = {"position": result.position, "normal": result.normal, "is_collider": result.has("collider")}
	if not is_position_snapped():
		return surface
	
	# Rounding every axis would leave the item floating next to the surface, or sunk into
	# it. So move it back onto the surface: up or down for floors and ceilings, and
	# sideways for walls.
	var up: Vector3 = result.normal
	if absf(up.y) >= 0.7:
		up = Vector3.UP * signf(up.y)
	return _follow_surface(surface, snap_position_to_grid(result.position), up, spinbox_translate_snap.value)


## Looks for the surface near a position, up to a slope of 45 degrees when the reach is
## the distance from the previous position. If there is none, then the slope continues.
func _follow_surface(from: Dictionary, position: Vector3, up: Vector3, reach: float, clearance: float = MIN_CLEARANCE) -> Dictionary:
	var surface: Dictionary = from.duplicate()
	
	# Where the surface is, if it's flat
	var expected: Vector3 = position
	var normal: Vector3 = from["normal"]
	if normal.dot(up) > 0.7:
		expected += up * (from["position"] - position).dot(normal) / normal.dot(up)
	surface["position"] = expected
	if not from["is_collider"]:
		return surface
	
	# There may be several, such as a floor below a ceiling, or a bridge above the ground.
	# Stay on the one that we came from. The reach is a little longer, for rounding errors.
	var start: Vector3 = position + up * reach * 1.01
	var end: Vector3 = position - up * reach * 1.01
	var above: Vector3 = start
	var best_distance: float = INF
	for i in MAX_SURFACES:
		var hit: Dictionary = _intersect_ray(start, end)
		if hit.is_empty():
			break
		var distance: float = absf((hit.position - expected).dot(up))
		if distance < best_distance and (i == 0 or _has_room(hit.position, above, up, clearance)):
			best_distance = distance
			surface["position"] = hit.position
			surface["normal"] = hit.normal
		above = hit.position
		start = hit.position - up * 0.01
	return surface


## False when the space between two surfaces is solid, such as the ground inside of a rock.
func _has_room(position: Vector3, above: Vector3, up: Vector3, clearance: float) -> bool:
	if (above - position).dot(up) <= clearance:
		return false
	# Rays don't hit what they start in, so this only finds the bottom of something
	return not _intersect_ray(position + up * clearance, above).is_empty()


func _intersect_ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = preview_instance_rid_array
	query.hit_back_faces = false
	return physics_space.intersect_ray(query)


func _put_on_surface(node: Node3D, surface: Dictionary, vertical_offset: float) -> void:
	var position: Vector3 = surface["position"] + _get_snapped_offset(pos_offset)
	
	# This offset prevents z-fighting when placing overlapping quads
	if selected_item_data["use_random_vertical_offset"]:
		position.y += vertical_offset
	
	node.global_position = position
	if btn_use_surface_normal.button_pressed:
		node.basis = align_up(node.basis, surface["normal"])


func forward_3d_gui_input(event_camera: Camera3D, event: InputEvent) -> AfterGUIInput:
	if not placement_mode_enabled or not is_instance_valid(preview_instance):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	
	if event is InputEventMouse:
		# Follow the viewport under the mouse, there may be up to four
		camera = event_camera
		viewport = event_camera.get_viewport()
	
	if is_tiling and event is InputEventWithModifiers:
		is_tiling_area = event.is_command_or_control_pressed()
	
	if event is InputEventMouseMotion:
		return _handle_mouse_motion(event)
	elif event is InputEventMouseButton:
		return _handle_mouse_button(event)
	elif event is InputEventKey and (is_tiling or not config.disable_hotkeys):
		_handle_key(event)
	
	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _handle_mouse_motion(event: InputEventMouseMotion) -> AfterGUIInput:
	if is_tiling:
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	if is_dragging_to_rotate:
		# rotate around Y axis based on horizontal mouse movement
		_rotate_preview(preview_instance.basis, Vector3.UP, event.relative.x * rotation_sensitivity)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	var relative_motion: float
	if abs(event.relative.x) > abs(event.relative.y):
		relative_motion = event.relative.x
	else:
		relative_motion = -event.relative.y
	relative_motion *= 0.01 # Sensitivity factor
	
	match current_transform_mode:
		TransformMode.POSITION_X, TransformMode.POSITION_Y, TransformMode.POSITION_Z:
			pos_offset += _get_transform_mode_axis() * relative_motion
			# The original position already includes the offset from before this mode
			var new_position: Vector3 = original_preview_position + _get_snapped_offset(pos_offset) - _get_snapped_offset(pos_offset_before_mode)
			preview_instance.global_position = new_position
		TransformMode.ROTATION_X, TransformMode.ROTATION_Y, TransformMode.ROTATION_Z:
			rot_offset += relative_motion
			var angle: float = rot_offset
			if checkbox_snap_enabled.button_pressed:
				angle = snappedf(rot_offset, deg_to_rad(spinbox_rotate_snap.value))
			_rotate_preview(original_preview_basis, _get_transform_mode_axis(), fposmod(angle, TAU))
		TransformMode.SCALE:
			scale_offset = clamp(scale_offset + relative_motion, -0.95, 20.0)
			preview_instance.scale = snap_scale_to_grid(original_preview_scale * (1 + scale_offset))
	
	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _handle_mouse_button(event: InputEventMouseButton) -> AfterGUIInput:
	# Both before the check below, since a drag may end anywhere
	if is_dragging_to_rotate and event.button_index == MOUSE_BUTTON_LEFT and not event.is_pressed():
		instantiate_selected_item_at_position()
		_end_drag_rotation()
		reroll_random_settings()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	if is_tiling:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.is_pressed():
			_update_tiles()
			place_tiles()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event.button_index == MOUSE_BUTTON_RIGHT and event.is_pressed():
			cancel_tiling()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	
	var mouse_pos: Vector2 = viewport.get_mouse_position()
	if mouse_pos.x < 0 or mouse_pos.y < 0 or mouse_pos.x > viewport.size.x or mouse_pos.y > viewport.size.y:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	
	if event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		if is_transform_mode_enabled():
			original_preview_basis = preview_instance.basis
			original_preview_scale = preview_instance.scale
			end_transform_mode()
			viewport.warp_mouse(original_mouse_position)
		elif event.shift_pressed:
			start_tiling(event.is_command_or_control_pressed())
		else:
			_start_drag_rotation()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.is_pressed() and is_transform_mode_enabled():
		cancel_transform_mode()
		viewport.warp_mouse(original_mouse_position)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	
	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _handle_key(event: InputEventKey) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	
	var key: Key = event.physical_keycode
	
	# The other keys would change the preview, or replace it
	if is_tiling:
		if key == KEY_ESCAPE:
			cancel_tiling()
		return
	
	if not event.alt_pressed and not event.ctrl_pressed:
		if TRANSFORM_MODE_KEYS.has(key):
			var mode: TransformMode = TRANSFORM_MODE_KEYS[key][1 if event.shift_pressed else 0]
			if mode != TransformMode.NONE:
				_toggle_transform_mode(mode)
			return
		elif key == KEY_5 and not event.shift_pressed:
			if is_transform_mode_enabled():
				end_transform_mode()
			reroll_preview_instance_transform()
			return
		elif key == KEY_ESCAPE:
			end_placement_mode()
			return
	
	if event.shift_pressed:
		if key == KEY_LEFT:
			select_previous_item()
		elif key == KEY_RIGHT:
			select_next_item()
	
	if event.alt_pressed:
		if key == KEY_LEFT:
			select_previous_collection()
		elif key == KEY_RIGHT:
			select_next_collection()
	elif key == KEY_BRACKETLEFT:
		preview_instance.rotate_y(deg_to_rad(-90))
	elif key == KEY_BRACKETRIGHT:
		preview_instance.rotate_y(deg_to_rad(90))


func _toggle_transform_mode(mode: TransformMode) -> void:
	var is_same_mode: bool = current_transform_mode == mode
	if is_transform_mode_enabled():
		end_transform_mode()
	if not is_same_mode:
		start_transform_mode(mode)


func _get_transform_mode_axis() -> Vector3:
	match current_transform_mode:
		TransformMode.POSITION_X, TransformMode.ROTATION_X:
			return Vector3(1, 0, 0)
		TransformMode.POSITION_Y, TransformMode.ROTATION_Y:
			return Vector3(0, 1, 0)
		TransformMode.POSITION_Z, TransformMode.ROTATION_Z:
			return Vector3(0, 0, 1)
	return Vector3.ZERO


func _rotate_preview(from_basis: Basis, axis: Vector3, angle: float) -> void:
	var rotation := Basis(axis, angle)
	if btn_use_local_space.button_pressed:
		preview_instance.basis = from_basis * rotation
	else:
		preview_instance.basis = rotation * from_basis


# ---- Buttons -----------------------------------------------------------------


func is_collection_populated(tab_index: int) -> bool:
	var _collection_name: String = all_collection_names[current_palette_index][tab_index]
	return not ordered_keys_by_collection.get(_collection_name, []).is_empty()


func select_collection(tab_index: int) -> void:
	if collection_names.size() == 0:
		print("[SceneBuilderDock] Unable to select collection, none exist")
		return
	
	end_placement_mode()
	
	for button: Button in btns_collection_tabs:
		button.button_pressed = false
	
	tab_container.current_tab = tab_index
	selected_collection_name = all_collection_names[current_palette_index][tab_index]
	selected_collection_index = tab_index
	
	if selected_collection_name == "" or selected_collection_name == " ":
		selected_collection = {}
	else:
		# Load collection from database if not already in memory
		if not (selected_collection_name in items_by_collection):
			load_items_from_database(selected_collection_name)
		
		selected_collection = items_by_collection.get(selected_collection_name, {})


func on_item_icon_clicked(_button_name: String) -> void:
	if not selected_collection.has(_button_name):
		return
	
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		if Input.is_key_pressed(KEY_SHIFT):
			confirm_remove_item(selected_collection_name, _button_name)
			return
		var scene_path: String = _get_item_scene_path(selected_collection[_button_name])
		if scene_path != "":
			EditorInterface.get_file_system_dock().navigate_to_path(scene_path)
		return
	
	if !update_world_3d():
		return
	
	if placement_mode_enabled and selected_item_name == _button_name:
		end_placement_mode()
	else:
		select_item(selected_collection_name, _button_name)


var previous_parent_node: Node3D = null
func on_force_root_toggled(pressed: bool) -> void:
	if pressed:
		if is_instance_valid(selected_parent_node):
			previous_parent_node = selected_parent_node
		set_parent_node(NodePath())
	else:
		if is_instance_valid(scene_root) and is_instance_valid(previous_parent_node) and scene_root.is_ancestor_of(previous_parent_node):
			set_parent_node(scene_root.get_path_to(previous_parent_node))
		else:
			set_parent_node(NodePath())


func _on_parent_node_selected(node_path: NodePath) -> void:
	# The dropped node belongs to the open scene, which may not be the one we last used
	if update_world_3d():
		set_parent_node(node_path)


func set_parent_node(node_path: NodePath) -> void:
	if not is_instance_valid(scene_root):
		selected_parent_node = null
		btn_parent_node_selector.set_node_info(null, null)
		return
	
	# Force root node or empty path both default to scene root
	if btn_force_root_node.button_pressed or node_path.is_empty():
		selected_parent_node = scene_root
		btn_parent_node_selector.set_node_info(scene_root, _get_node_icon(scene_root))
		return
	
	var new_parent: Node3D = scene_root.get_node_or_null(node_path) as Node3D
	if new_parent == null:
		selected_parent_node = scene_root
		btn_parent_node_selector.set_node_info(scene_root, _get_node_icon(scene_root))
		printerr("[SceneBuilderDock] ", node_path, " is not a Node3D in this scene, defaulting to scene root")
		return
	
	selected_parent_node = new_parent
	previous_parent_node = new_parent
	btn_parent_node_selector.set_node_info(new_parent, _get_node_icon(new_parent))
	print("[SceneBuilderDock] Parent node set to ", new_parent.name)


func _get_node_icon(node: Node) -> Texture2D:
	var icon_name: String = node.get_class()
	if not base_control.has_theme_icon(icon_name, "EditorIcons"):
		icon_name = "Node"
	return base_control.get_theme_icon(icon_name, "EditorIcons")


func reload_all_items() -> void:
	if _is_reloading:
		print("[SceneBuilderDock] Reload already in progress, skipping")
		return
	_is_reloading = true
	
	end_placement_mode()
	load_database_from_disk()
	refresh_collection_names()
	
	print("[SceneBuilderDock] Loading all items from all collections")
	_free_item_buttons()
	items_by_collection.clear()
	ordered_keys_by_collection.clear()
	
	var names_to_load: Array[String] = []
	for palette_collection_names: Array in all_collection_names:
		for collection_name: String in palette_collection_names:
			if collection_name.strip_edges() != "" and not names_to_load.has(collection_name):
				names_to_load.append(collection_name)
	
	await _load_collections(names_to_load)
	if not is_inside_tree():
		return
	
	select_collection(0)
	print("[SceneBuilderDock] Reload complete")
	_finish_reload()


## Rebuilds one collection after its items have changed.
func refresh_collection(collection_name: String) -> void:
	if _is_reloading:
		if not _pending_collection_refreshes.has(collection_name):
			_pending_collection_refreshes.append(collection_name)
		return
	_is_reloading = true
	
	if selected_collection_name == collection_name:
		end_placement_mode()
	
	load_database_from_disk()
	await _load_collections([collection_name])
	if not is_inside_tree():
		return
	
	if selected_collection_name == collection_name:
		end_placement_mode()
		selected_collection = items_by_collection[collection_name]
	_finish_reload()


func _finish_reload() -> void:
	_is_reloading = false
	if not _pending_collection_refreshes.is_empty():
		refresh_collection(_pending_collection_refreshes.pop_front())


func _load_collections(names_to_load: Array[String]) -> void:
	# Render the thumbnails for all collections together, in batches
	var scene_paths: Array[String] = []
	for collection_name in names_to_load:
		load_items_from_database(collection_name)
		for item_data: Dictionary in items_by_collection[collection_name].values():
			var scene_path: String = _get_item_scene_path(item_data)
			if scene_path != "" and not scene_paths.has(scene_path):
				scene_paths.append(scene_path)
	
	var thumbnails: Dictionary = await thumbnail_generator.generate_thumbnails_batch(scene_paths)
	if not is_inside_tree():
		return
	
	for collection_name in names_to_load:
		item_highlighters_by_collection[collection_name] = {}
		for palette_idx in range(num_palettes):
			for i in range(num_collections):
				if all_collection_names[palette_idx][i] == collection_name:
					_fill_grid(_get_grid(palette_idx, i), collection_name, thumbnails)


func _fill_grid(grid: GridContainer, collection_name: String, thumbnails: Dictionary) -> void:
	_free_children(grid)
	
	for key: String in ordered_keys_by_collection[collection_name]:
		var scene_path: String = _get_item_scene_path(items_by_collection[collection_name][key])
		
		var texture_button := TextureButton.new()
		texture_button.toggle_mode = true
		texture_button.texture_normal = thumbnails.get(scene_path)
		texture_button.tooltip_text = key + "\n\nRight-click: show in FileSystem\nShift + right-click: remove from collection"
		texture_button.ignore_texture_size = true
		texture_button.stretch_mode = TextureButton.STRETCH_SCALE
		texture_button.custom_minimum_size = Vector2(ITEM_BUTTON_SIZE, ITEM_BUTTON_SIZE)
		texture_button.pressed.connect(on_item_icon_clicked.bind(key))
		texture_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		texture_button.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		texture_button.set_drag_forwarding(Callable(), _can_drop_scenes, _drop_scenes_on_selected_collection)
		grid.add_child(texture_button)
		
		var nine_patch := NinePatchRect.new()
		nine_patch.texture = CanvasTexture.new()
		nine_patch.draw_center = false
		nine_patch.set_anchors_preset(Control.PRESET_FULL_RECT)
		nine_patch.patch_margin_left = 4
		nine_patch.patch_margin_top = 4
		nine_patch.patch_margin_right = 4
		nine_patch.patch_margin_bottom = 4
		nine_patch.self_modulate = Color.BLACK
		texture_button.add_child(nine_patch)
		item_highlighters_by_collection[collection_name].get_or_add(key, []).append(nine_patch)


func _get_grid(palette_idx: int, collection_idx: int) -> GridContainer:
	return tab_containers[palette_idx].get_node("%d/Grid" % (collection_idx + 1))


func _free_item_buttons() -> void:
	item_highlighters_by_collection.clear()
	for palette_idx in range(num_palettes):
		for i in range(num_collections):
			_free_children(_get_grid(palette_idx, i))


func _free_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## Returns an empty string if the item's scene no longer exists.
func _get_item_scene_path(item_data: Dictionary) -> String:
	var uid: int = ResourceUID.text_to_id(item_data.get("uid", ""))
	return ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else ""


func update_world_3d() -> bool:
	var new_scene_root: Node3D = EditorInterface.get_edited_scene_root() as Node3D
	if new_scene_root != null and is_instance_valid(scene_root) and scene_root == new_scene_root:
		return true
	
	end_placement_mode()
	previous_parent_node = null
	
	if new_scene_root != null:
		scene_root = new_scene_root
		viewport = EditorInterface.get_editor_viewport_3d()
		world3d = viewport.find_world_3d()
		physics_space = world3d.direct_space_state
		camera = viewport.get_camera_3d()
		set_parent_node(NodePath())
		return true
	else:
		print("[SceneBuilderDock] Failed to update world 3d")
		scene_root = null
		viewport = null
		world3d = null
		physics_space = null
		camera = null
		set_parent_node(NodePath())
		return false


func disable_hotkeys() -> void:
	config.disable_hotkeys = btn_disable_hotkeys.button_pressed
	print("[SceneBuilderDock] Hotkeys ", "disabled" if config.disable_hotkeys else "enabled")
	# There is no path when the config file could not be read. Leave that file alone.
	if config.resource_path != "":
		var err: Error = ResourceSaver.save(config)
		if err != OK:
			printerr("[SceneBuilderDock] Failed to save the config file: ", error_string(err))


func _on_snapping_toggled(_pressed: bool) -> void:
	if checkbox_snap_enabled.button_pressed and btn_use_local_space.button_pressed:
		print("[SceneBuilderDock] Snapping is disabled when local space is enabled")


func on_palette_changed(palette_index: int) -> void:
	current_palette_index = palette_index
	btns_collection_tabs = btns_collection_tabs_by_palette[palette_index]
	tab_container = tab_containers[palette_index]
	
	# Names are filled in by the first reload
	if all_collection_names.is_empty():
		return
	
	_update_collection_buttons()
	select_collection(0)


func _update_collection_buttons() -> void:
	collection_names = all_collection_names[current_palette_index]
	for i in range(num_collections):
		var collection_name: String = collection_names[i]
		btns_collection_tabs[i].text = collection_name if collection_name != "" else " "
		btns_collection_tabs[i].add_theme_color_override("font_color", all_collection_colors[current_palette_index][i])


# ---- Helpers -----------------------------------------------------------------


func align_up(node_basis, normal) -> Basis:
	var result: Basis = Basis()
	var scale: Vector3 = node_basis.get_scale()
	var orientation: String = btn_group_surface_orientation.get_pressed_button().name
	
	var arbitrary_vector: Vector3 = Vector3(1, 0, 0) if abs(normal.dot(Vector3(1, 0, 0))) < 0.999 else Vector3(0, 1, 0)
	var cross1: Vector3
	var cross2: Vector3
	
	match orientation:
		"X":
			# From z, so that an item standing on a floor keeps its rotation around y
			cross1 = node_basis.z.cross(normal).normalized()
			if cross1.length_squared() < 0.001:
				cross1 = arbitrary_vector.cross(normal).normalized()
			cross2 = normal.cross(cross1).normalized()
			result = Basis(normal, cross1, cross2)
		"Y":
			cross1 = normal.cross(node_basis.z).normalized()
			if cross1.length_squared() < 0.001:
				cross1 = normal.cross(arbitrary_vector).normalized()
			cross2 = cross1.cross(normal).normalized()
			result = Basis(cross1, normal, cross2)
		"Z":
			arbitrary_vector = Vector3(0, 0, 1) if abs(normal.dot(Vector3(0, 0, -1))) < 0.99 else Vector3(-1, 0, 0)
			cross1 = normal.cross(node_basis.x).normalized()
			if cross1.length_squared() < 0.001:
				cross1 = normal.cross(arbitrary_vector).normalized()
			cross2 = cross1.cross(normal).normalized()
			result = Basis(cross2, cross1, normal)
	
	result = result.orthonormalized()
	result.x *= scale.x
	result.y *= scale.y
	result.z *= scale.z
	
	return result


func clear_preview_instance() -> void:
	preview_instance = null
	preview_instance_rid_array = []
	is_dragging_to_rotate = false
	is_tiling = false
	tiles = {}
	tile_rolls = {}
	
	if is_instance_valid(scene_root):
		scene_builder_temp = scene_root.get_node_or_null("SceneBuilderTemp")
		if scene_builder_temp:
			_free_children(scene_builder_temp)
			# Older versions saved this node into the user's scene, only remove our own
			if scene_builder_temp.owner == null:
				scene_root.remove_child(scene_builder_temp)
				scene_builder_temp.queue_free()
	scene_builder_temp = null


func create_preview_instance() -> void:
	if not is_instance_valid(scene_root):
		printerr("[SceneBuilderDock] scene_root is null inside create_preview_item_instance")
		return
	
	clear_preview_instance()
	
	preview_instance = get_instance_from_path(selected_item_data["uid"])
	if preview_instance == null:
		end_placement_mode()
		return
	
	# Neither node gets an owner, so that a preview is never saved with the scene
	scene_builder_temp = scene_root.get_node_or_null("SceneBuilderTemp")
	if not scene_builder_temp:
		scene_builder_temp = Node.new()
		scene_builder_temp.name = "SceneBuilderTemp"
		scene_root.add_child(scene_builder_temp)
	
	scene_builder_temp.add_child(preview_instance)
	
	reroll_preview_instance_transform()
	
	# We only receive viewport input while a Node3D is selected
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(scene_root)


func end_placement_mode() -> void:
	clear_preview_instance()
	end_transform_mode()
	
	placement_mode_enabled = false
	
	if selected_item_name != "":
		_set_item_highlight(selected_collection_name, selected_item_name, Color.BLACK)
	
	selected_item_data = {}
	selected_item_name = ""


func _set_item_highlight(collection_name: String, item_name: String, color: Color) -> void:
	var highlighters: Array = item_highlighters_by_collection.get(collection_name, {}).get(item_name, [])
	for nine_patch: NinePatchRect in highlighters:
		nine_patch.self_modulate = color


func end_transform_mode() -> void:
	current_transform_mode = TransformMode.NONE
	reset_indicators()


func cancel_transform_mode() -> void:
	pos_offset = pos_offset_before_mode
	preview_instance.global_transform = transform_before_mode
	original_preview_basis = preview_instance.basis
	original_preview_scale = preview_instance.scale
	end_transform_mode()


func _start_drag_rotation() -> void:
	# Checked here rather than on release, since rotating may move the mouse off the surface
	refresh_preview_instance_rid_array()
	if perform_raycast_with_exclusion(preview_instance_rid_array).is_empty():
		print("[SceneBuilderDock] Raycast missed, items must be instantiated on a StaticBody with a CollisionShape")
		return
	
	is_dragging_to_rotate = true
	original_preview_basis = preview_instance.basis


func _end_drag_rotation() -> void:
	is_dragging_to_rotate = false
	preview_instance.basis = original_preview_basis


func load_database_from_disk() -> void:
	database = SceneBuilderDatabase.open(database_path)
	if database == null:
		printerr("[SceneBuilderDock] Unable to read the item database at: ", database_path)


func load_items_from_database(_collection_name: String) -> void:
	# Copy the items, so that nothing the dock does can change the database
	var items: Dictionary = {}
	if database != null:
		items = database.get_collection(_collection_name).duplicate(true)
	
	for item_name: String in items.keys():
		if _get_item_scene_path(items[item_name]) == "":
			print("[SceneBuilderDock] Skipping '%s/%s', its scene was not found" % [_collection_name, item_name])
			items.erase(item_name)
	
	items_by_collection[_collection_name] = items
	ordered_keys_by_collection[_collection_name] = items.keys()


func instantiate_selected_item_at_position() -> void:
	if not is_instance_valid(preview_instance) or selected_item_data.is_empty():
		printerr("[SceneBuilderDock] Preview instance or selected item is null")
		return
	_instantiate_selected_item([preview_instance.global_transform], "Instantiate selected item")


func _instantiate_selected_item(global_transforms: Array[Transform3D], action_name: String) -> void:
	var parent: Node3D = scene_root
	if is_instance_valid(selected_parent_node) and selected_parent_node.is_inside_tree():
		parent = selected_parent_node
	
	var instances: Array[Node3D] = []
	var used_names: Dictionary = _get_used_names()
	for i in global_transforms.size():
		var instance: Node3D = get_instance_from_path(selected_item_data["uid"])
		if instance == null:
			return
		instance.name = SceneBuilderToolbox.increment_name_until_unique(selected_item_name, used_names)
		used_names[str(instance.name)] = true
		instances.append(instance)
	
	# The global transform keeps the preview's size when the parent is scaled
	undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, scene_root)
	for i in instances.size():
		undo_redo.add_do_method(parent, "add_child", instances[i])
		undo_redo.add_do_method(instances[i], "set_owner", scene_root)
		undo_redo.add_do_method(instances[i], "set_global_transform", global_transforms[i])
		undo_redo.add_do_reference(instances[i])
		undo_redo.add_undo_method(parent, "remove_child", instances[i])
	undo_redo.commit_action()


## The names are the keys.
func _get_used_names() -> Dictionary:
	var used_names: Dictionary = {}
	for child in scene_root.get_children():
		# The preview usually has the same name, but it isn't part of the scene
		if child != scene_builder_temp:
			used_names[str(child.name)] = true
			for descendant_name in SceneBuilderToolbox.get_all_node_names(child):
				used_names[str(descendant_name)] = true
	return used_names


func perform_raycast_with_exclusion(exclude_rids: Array[RID] = []) -> Dictionary:
	if not is_instance_valid(viewport) or not is_instance_valid(camera):
		if not update_world_3d():
			print("[SceneBuilderDock] The editor's root scene must be of type Node3D, deselecting item")
			return {}
	
	var mouse_pos: Vector2 = viewport.get_mouse_position()
	var origin: Vector3 = camera.project_ray_origin(mouse_pos)
	var direction: Vector3 = camera.project_ray_normal(mouse_pos)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 1000)
	query.exclude = exclude_rids
	
	var collision_result: Dictionary = physics_space.intersect_ray(query)
	if not btn_enable_plane.button_pressed:
		return collision_result
	
	# Null when looking away from the plane
	var plane := Plane(Vector3.UP, spinbox_plane_y_pos.value)
	var plane_position: Variant = plane.intersects_ray(origin, direction)
	var plane_result: Dictionary = {}
	if plane_position != null:
		plane_result = {"position": plane_position, "normal": Vector3.UP}
	
	match option_plane_mode.selected:
		0: # Prefer colliders
			return collision_result if not collision_result.is_empty() else plane_result
		1: # Closest wins
			if collision_result.is_empty() or plane_result.is_empty():
				return collision_result if plane_result.is_empty() else plane_result
			var collision_distance: float = origin.distance_squared_to(collision_result.position)
			var plane_distance: float = origin.distance_squared_to(plane_result.position)
			return collision_result if collision_distance < plane_distance else plane_result
	
	# Ignore colliders
	return plane_result


func refresh_preview_instance_rid_array() -> void:
	preview_instance_rid_array.clear()
	populate_preview_instance_rid_array(preview_instance)
	for coordinates: Vector2i in tiles:
		if coordinates != Vector2i.ZERO:
			populate_preview_instance_rid_array(tiles[coordinates]["node"])


func populate_preview_instance_rid_array(instance: Node) -> void:
	# This function prevents us from trying to raycast against our preview item.
	if instance is PhysicsBody3D:
		preview_instance_rid_array.append(instance.get_rid())
	elif instance is CSGShape3D and instance.has_method("_get_root_collision_instance"):
		# There is no public method for this. Invalid when it has no collision.
		var rid: RID = instance._get_root_collision_instance()
		if rid.is_valid():
			preview_instance_rid_array.append(rid)
	
	for child in instance.get_children():
		populate_preview_instance_rid_array(child)


func refresh_collection_names() -> void:
	print("[SceneBuilderDock] Refreshing collection names")
	
	var _names: CollectionNames = null
	
	if ResourceLoader.exists(path_to_collection_names):
		_names = load(path_to_collection_names) as CollectionNames
		if _names == null:
			printerr("[SceneBuilderDock] An unknown file exists at location %s. A resource of type CollectionNames should exist here." % path_to_collection_names)
			_names = CollectionNames.new()
	else:
		_names = CollectionNames.new()
		DirAccess.make_dir_recursive_absolute(path_to_collection_names.get_base_dir())
		if ResourceSaver.save(_names, path_to_collection_names) == OK:
			print("[SceneBuilderDock] A CollectionNames resource has been created at location: ", path_to_collection_names)
		else:
			printerr("[SceneBuilderDock] We were unable to create a CollectionNames resource at location: ", path_to_collection_names)
	
	var palette_container: TabContainer = scene_builder_dock.get_node("%PaletteContainer")
	all_collection_names.clear()
	all_collection_colors.clear()
	
	for palette_idx in range(num_palettes):
		palette_container.set_tab_title(palette_idx, _names.get("palette_name_%d" % (palette_idx + 1)))
		
		# Properties in the first palette have no prefix: name_01, p2_name_01, p3_name_01..
		var prefix: String = "" if palette_idx == 0 else "p%d_" % (palette_idx + 1)
		var palette_names: Array[String] = []
		var palette_colors: Array[Color] = []
		for i in range(1, num_collections + 1):
			palette_names.append(_names.get("%sname_%02d" % [prefix, i]))
			palette_colors.append(_names.get("%sfont_color_%02d" % [prefix, i]))
		all_collection_names.append(palette_names)
		all_collection_colors.append(palette_colors)
	
	_update_collection_buttons()


func _update_grid_columns(grid: GridContainer) -> void:
	var separation: int = grid.get_theme_constant("h_separation")
	var width: float = grid.get_parent().size.x
	grid.columns = maxi(MIN_GRID_COLUMNS, floori((width + separation) / (ITEM_BUTTON_SIZE + separation)))


# ---- Tiling ------------------------------------------------------------------


## Starts a line or an area of items, which grows until the mouse button is released.
func start_tiling(is_area: bool) -> void:
	var surface: Dictionary = _find_surface_under_mouse()
	if surface.is_empty():
		print("[SceneBuilderDock] Raycast missed, items must be instantiated on a StaticBody with a CollisionShape")
		return
	
	_put_on_surface(preview_instance, surface, random_offset_y)
	if absf(surface["normal"].y) < 0.7 and not btn_use_surface_normal.button_pressed:
		# On a wall, looking for the surface below each tile would find the floor instead
		surface["is_collider"] = false
	tile_anchor = surface
	
	var normal: Vector3 = _get_tiling_normal()
	var start: Variant = _intersect_mouse_with_tiling_plane()
	if start == null:
		return
	tile_drag_start = start
	
	_set_tile_directions(normal)
	tiles = {Vector2i.ZERO: {"node": preview_instance, "surface": surface}}
	tile_rolls = {}
	is_tiling_area = is_area
	is_tile_limit_reported = false
	is_tiling = true


func cancel_tiling() -> void:
	is_tiling = false
	_set_tile_count(Vector2i.ZERO)
	tiles = {}
	tile_rolls = {}


func place_tiles() -> void:
	var global_transforms: Array[Transform3D] = []
	for coordinates: Vector2i in tiles:
		global_transforms.append(tiles[coordinates]["node"].global_transform)
	cancel_tiling()
	_instantiate_selected_item(global_transforms, "Tile selected item")
	reroll_random_settings()


func _get_tiling_normal() -> Vector3:
	return tile_anchor["normal"] if btn_use_surface_normal.button_pressed else Vector3.UP


func _intersect_mouse_with_tiling_plane() -> Variant:
	var mouse_position: Vector2 = viewport.get_mouse_position()
	var plane := Plane(_get_tiling_normal(), tile_anchor["position"])
	return plane.intersects_ray(camera.project_ray_origin(mouse_position), camera.project_ray_normal(mouse_position))


## Tiles follow the sides of the item, so that rotated items still line up.
func _set_tile_directions(normal: Vector3) -> void:
	var has_random_rotation: bool = selected_item_data["use_random_rotation"]
	
	# Each tile gets its own rotation in that case, so there are no sides to follow
	var axes: Basis = Basis.IDENTITY if has_random_rotation else preview_instance.global_basis.orthonormalized()
	
	# Use the two axes that are the most parallel to the surface
	var candidates: Array[Vector3] = [axes.x, axes.z, axes.y]
	candidates.sort_custom(func(a: Vector3, b: Vector3) -> bool: return absf(a.dot(normal)) < absf(b.dot(normal)) - 0.001)
	var first: Vector3 = candidates[0].slide(normal).normalized()
	tile_directions = [first, normal.cross(first).normalized()]
	
	var size: Vector3 = SceneBuilderToolbox.get_scene_dimensions(selected_item_data["uid"])
	if size == Vector3.ZERO:
		print("[SceneBuilderDock] '", selected_item_name, "' has no visible meshes to measure, using a size of 1 m")
		size = Vector3.ONE
	var scale: Vector3 = preview_instance.global_basis.get_scale()
	if selected_item_data["use_random_scale"]:
		# Enough room for the largest ones
		scale = scale.max(Vector3.ONE * selected_item_data["random_scale_max"])
	size *= scale
	
	tile_clearance = clampf(_get_extent(size, axes, normal), MIN_CLEARANCE, MAX_CLEARANCE)
	for i in 2:
		var extent: float = maxf(size.x, size.z) if has_random_rotation else _get_extent(size, axes, tile_directions[i])
		extent += spinbox_tile_gap.value
		if is_position_snapped():
			# Round up, but models are rarely exact: a wall of 4.02 m should follow a grid of 1 m
			var snap: float = spinbox_translate_snap.value
			extent = maxf(1, ceilf(extent / snap - 0.25)) * snap
		tile_spacing[i] = maxf(MIN_TILE_SPACING, extent)


## The length of a rotated box, measured along the given direction.
func _get_extent(size: Vector3, axes: Basis, direction: Vector3) -> float:
	return (direction * axes).abs().dot(size)


func _update_tiles() -> void:
	# Null when looking away from the plane, keep what we have
	var position: Variant = _intersect_mouse_with_tiling_plane()
	if position == null:
		return
	
	var drag: Vector3 = position - tile_drag_start
	var distances := Vector2(drag.dot(tile_directions[0]), drag.dot(tile_directions[1]))
	if not is_tiling_area:
		# Otherwise a thin fence would get a second row with the slightest movement
		distances[distances.abs().min_axis_index()] = 0
	
	# Clamped first, the horizon is very far away
	var count := Vector2i((distances / tile_spacing).clampf(-MAX_TILES, MAX_TILES).round())
	var size: Vector2i = count.abs() + Vector2i.ONE
	if size.x * size.y > MAX_TILES:
		# Shorten the long side first, so that a path doesn't lose its width
		var short: int = size.min_axis_index()
		size[short] = mini(size[short], floori(sqrt(MAX_TILES)))
		size[1 - short] = mini(size[1 - short], MAX_TILES / size[short])
		count = (size - Vector2i.ONE) * count.sign()
		if not is_tile_limit_reported:
			is_tile_limit_reported = true
			_notify("At most %d items can be placed at once." % MAX_TILES, EditorToaster.SEVERITY_WARNING)
	_set_tile_count(count)


## Shows the tiles from (0, 0) to the given coordinates, which may be negative.
func _set_tile_count(last: Vector2i) -> void:
	for coordinates: Vector2i in tiles.keys():
		if not Rect2i(Vector2i.ZERO, last).abs().grow_individual(0, 0, 1, 1).has_point(coordinates):
			var node: Node = tiles[coordinates]["node"]
			node.get_parent().remove_child(node)
			node.queue_free()
			tiles.erase(coordinates)
	
	refresh_preview_instance_rid_array()
	var step: Vector2i = last.sign()
	for y in absi(last.y) + 1:
		for x in absi(last.x) + 1:
			var coordinates: Vector2i = Vector2i(x, y) * step
			if tiles.has(coordinates):
				continue
			# Its neighbor is one step closer to the first tile, and always exists already
			var neighbor: Vector2i = coordinates - (Vector2i(step.x, 0) if x > 0 else Vector2i(0, step.y))
			if not _add_tile(coordinates, neighbor):
				return


func _add_tile(coordinates: Vector2i, neighbor: Vector2i) -> bool:
	var node: Node3D = get_instance_from_path(selected_item_data["uid"])
	if node == null:
		return false
	
	if not tile_rolls.has(coordinates):
		tile_rolls[coordinates] = {"basis": _roll_basis(preview_instance.basis), "offset_y": _roll_vertical_offset()}
	
	# Walk along the surface from the neighbor, so that rows can follow hills
	var difference: Vector2i = coordinates - neighbor
	var step: Vector3 = tile_directions[0] * difference.x * tile_spacing.x + tile_directions[1] * difference.y * tile_spacing.y
	var from: Dictionary = tiles[neighbor]["surface"]
	var up: Vector3 = _get_tiling_normal()
	if not btn_use_surface_normal.button_pressed and tile_anchor["normal"].y < -0.7:
		up = Vector3.DOWN # Below a ceiling
	var surface: Dictionary = _follow_surface(from, from["position"] + step, up, step.length(), tile_clearance)
	
	scene_builder_temp.add_child(node)
	node.basis = tile_rolls[coordinates]["basis"]
	_put_on_surface(node, surface, tile_rolls[coordinates]["offset_y"])
	populate_preview_instance_rid_array(node)
	tiles[coordinates] = {"node": node, "surface": surface}
	return true


# ---- Adding and removing items -----------------------------------------------


func _can_drop_scenes(_at_position: Vector2, data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY or not data.get("type", "") in ["files", "files_and_dirs"]:
		return false
	return Array(data["files"]).any(func(path: String) -> bool: return path.ends_with("/") or SceneBuilderToolbox.is_scene_file(path))


func _drop_scenes_on_selected_collection(_at_position: Vector2, data: Variant) -> void:
	add_scenes_to_collection(selected_collection_name, data["files"])


func _drop_scenes_on_collection_button(_at_position: Vector2, data: Variant, palette_idx: int, collection_idx: int) -> void:
	if not all_collection_names.is_empty():
		add_scenes_to_collection(all_collection_names[palette_idx][collection_idx], data["files"])


## Adds scenes with default settings. Folders are searched, but not their subfolders.
func add_scenes_to_collection(collection_name: String, paths: PackedStringArray) -> void:
	if collection_name.strip_edges() == "":
		_notify("Give this collection a name in %s before adding items to it." % path_to_collection_names, EditorToaster.SEVERITY_WARNING)
		return
	
	load_database_from_disk()
	if database == null:
		_notify("Nothing was added, the item database can't be read: %s" % database_path, EditorToaster.SEVERITY_ERROR)
		return
	
	var result: Dictionary = database.add_scenes(collection_name, SceneBuilderToolbox.find_scene_files(paths))
	
	if result["added"] > 0:
		var err: Error = database.save_database(database_path)
		if err != OK:
			_notify("Failed to save the item database: %s" % error_string(err), EditorToaster.SEVERITY_ERROR)
			return
	
	_notify("%s: %s" % [collection_name, SceneBuilderDatabase.describe_result(result)],
			EditorToaster.SEVERITY_INFO if result["skipped"].is_empty() else EditorToaster.SEVERITY_WARNING)
	
	if result["added"] > 0:
		await refresh_collection(collection_name)


func confirm_remove_item(collection_name: String, item_name: String) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Remove item"
	dialog.dialog_text = "Remove '%s' from the collection '%s'?\nThe scene file is not deleted." % [item_name, collection_name]
	dialog.confirmed.connect(remove_item.bind(collection_name, item_name))
	dialog.visibility_changed.connect(func() -> void: if not dialog.visible: dialog.queue_free())
	base_control.add_child(dialog)
	dialog.popup_centered()


func remove_item(collection_name: String, item_name: String) -> void:
	load_database_from_disk()
	if database == null or not database.remove_item(collection_name, item_name):
		return
	
	var err: Error = database.save_database(database_path)
	if err != OK:
		_notify("Failed to save the item database: %s" % error_string(err), EditorToaster.SEVERITY_ERROR)
		return
	
	print("[SceneBuilderDock] Removed item: ", collection_name, "/", item_name)
	await refresh_collection(collection_name)


func _notify(message: String, severity: EditorToaster.Severity) -> void:
	print("[SceneBuilderDock] ", message)
	EditorInterface.get_editor_toaster().push_toast("Scene Builder: " + message, severity)


# ---- Shortcut ----------------------------------------------------------------


func place_fence() -> void:
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected_nodes: Array[Node] = selection.get_selected_nodes()
	
	if not update_world_3d():
		printerr("[SceneBuilderDock] Scene root is null")
		return
	
	if selected_nodes.size() != 1:
		printerr("[SceneBuilderDock] Exactly one node should be selected in the scene")
		return
	
	if not selected_nodes[0] is Path3D:
		printerr("[SceneBuilderDock] The selected node should be of type Path3D")
		return
		
	if selected_collection_name == "" or not ordered_keys_by_collection.has(selected_collection_name):
		printerr("[SceneBuilderDock] No collection selected")
		return
	
	var fence_piece_names: Array = ordered_keys_by_collection[selected_collection_name]
	
	if fence_piece_names.is_empty():
		printerr("[SceneBuilderDock] Selected collection is empty")
		return
	
	# Get parameters
	var path: Path3D = selected_nodes[0]
	var curve: Curve3D = path.curve
	
	if curve == null:
		printerr("[SceneBuilderDock] Path3D has no curve")
		return
	
	# Pre-filter collection to only include pieces with measurable geometry
	var valid_pieces: Array[Dictionary] = []
	for piece_name in fence_piece_names:
		var piece: Dictionary = items_by_collection[selected_collection_name][piece_name]
		var dimensions := SceneBuilderToolbox.get_scene_dimensions(piece["uid"])
		# The length decides the distance to the next piece
		if maxf(dimensions.x, dimensions.z) > 0:
			valid_pieces.append({"name": piece_name, "data": piece, "dimensions": dimensions})
		else:
			printerr("[SceneBuilderDock] Skipping '", piece_name, "' - no measurable geometry")
	
	if valid_pieces.is_empty():
		printerr("[SceneBuilderDock] No pieces in collection have measurable geometry")
		return
	
	print("[SceneBuilderDock] Found ", valid_pieces.size(), " valid fence pieces (out of ", fence_piece_names.size(), ")")
	
	var path_length: float = curve.get_baked_length()
	var spacing_multiplier: float = spinbox_spacing_multiplier.value
	var forward_axis: ForwardAxis = option_forward_axis.selected

	# Beware infinite loops
	if spacing_multiplier <= 0.0:
		printerr("[SceneBuilderDock] Spacing multiplier must be greater than 0")
		return
	
	# Jitter parameters
	var pos_jitter := Vector3(
		spinbox_position_jitter_x.value,
		spinbox_position_jitter_y.value,
		spinbox_position_jitter_z.value
	)
	var rot_jitter := Vector3(
		spinbox_rotation_jitter_x.value,
		spinbox_rotation_jitter_y.value,
		spinbox_rotation_jitter_z.value
	)
	
	print("[SceneBuilderDock] Placing fence along path (length: ", path_length, ")")
	
	var existing_names: Array = []
	for child in path.get_children():
		existing_names.append(child.name)
	
	undo_redo.create_action("Place Fence", UndoRedo.MERGE_DISABLE, scene_root)
	
	var current_distance: float = 0.0
	var pieces_placed: int = 0
	
	while current_distance < path_length:
		# Pick random valid fence piece
		var chosen_piece_dict: Dictionary = valid_pieces[randi() % valid_pieces.size()]
		var chosen_piece_name: String = chosen_piece_dict["name"]
		var chosen_piece: Dictionary = chosen_piece_dict["data"]
		var dimensions: Vector3 = chosen_piece_dict["dimensions"]
	
		# Calculate step distance based on largest horizontal dimension
		var piece_length: float = max(dimensions.x, dimensions.z)
		var step_distance: float = piece_length * spacing_multiplier
	
		# Sample curve at current position
		var transform: Transform3D = curve.sample_baked_with_rotation(current_distance)
	
		# Create instance
		var instance := get_instance_from_path(chosen_piece["uid"])
		if instance == null:
			printerr("[SceneBuilderDock] Failed to instantiate '", chosen_piece_name, "'")
			current_distance += step_distance
			continue
	
		# Set unique name
		instance.name = SceneBuilderToolbox.increment_name_until_unique(chosen_piece_name, existing_names)
		existing_names.append(instance.name)
	
		# Apply forward axis rotation
		var axis_rotation := SceneBuilderToolbox.get_forward_axis_rotation(forward_axis)
		transform.basis = transform.basis * axis_rotation
	
		# Apply jitter in local space
		var jitter_transform := Transform3D.IDENTITY
	
		# Position jitter
		if pos_jitter != Vector3.ZERO:
			var random_pos_offset := Vector3(
				randf_range(-pos_jitter.x, pos_jitter.x),
				randf_range(-pos_jitter.y, pos_jitter.y),
				randf_range(-pos_jitter.z, pos_jitter.z)
			)
			jitter_transform.origin = random_pos_offset
	
		# Rotation jitter
		if rot_jitter != Vector3.ZERO:
			var random_rot := Vector3(
				randf_range(-rot_jitter.x, rot_jitter.x),
				randf_range(-rot_jitter.y, rot_jitter.y),
				randf_range(-rot_jitter.z, rot_jitter.z)
			)
			jitter_transform.basis = jitter_transform.basis.rotated(Vector3(1, 0, 0), deg_to_rad(random_rot.x))
			jitter_transform.basis = jitter_transform.basis.rotated(Vector3(0, 1, 0), deg_to_rad(random_rot.y))
			jitter_transform.basis = jitter_transform.basis.rotated(Vector3(0, 0, 1), deg_to_rad(random_rot.z))
	
		# Combine transforms: curve transform * jitter (in local space)
		var final_transform := transform * jitter_transform
	
		instance.transform = final_transform
		
		# Add to undo/redo
		undo_redo.add_do_method(path, "add_child", instance)
		undo_redo.add_do_method(instance, "set_owner", scene_root)
		undo_redo.add_undo_method(path, "remove_child", instance)
		undo_redo.add_do_reference(instance)
	
		pieces_placed += 1
		current_distance += step_distance
	
	undo_redo.commit_action()
	
	print("[SceneBuilderDock] Placed ", pieces_placed, " fence pieces")


func _roll_vertical_offset() -> float:
	return rng.randf_range(selected_item_data["random_offset_y_min"], selected_item_data["random_offset_y_max"])


## Replaces the rotation and scale with random ones, if the item uses those.
func _roll_basis(basis: Basis) -> Basis:
	var rotation: Basis = basis.orthonormalized()
	var scale: Vector3 = basis.get_scale()
	
	if selected_item_data["use_random_rotation"]:
		rotation = Basis.from_euler(Vector3(
			deg_to_rad(rng.randf_range(0, selected_item_data["random_rot_x"])),
			deg_to_rad(rng.randf_range(0, selected_item_data["random_rot_y"])),
			deg_to_rad(rng.randf_range(0, selected_item_data["random_rot_z"]))
		))
	if selected_item_data["use_random_scale"]:
		scale = Vector3.ONE * rng.randf_range(selected_item_data["random_scale_min"], selected_item_data["random_scale_max"])
	
	return rotation * Basis.from_scale(scale)


## Changes what is random about the item, and keeps what the user has set by hand.
func reroll_random_settings() -> void:
	if not is_instance_valid(preview_instance):
		return
	random_offset_y = _roll_vertical_offset()
	preview_instance.basis = _roll_basis(preview_instance.basis)
	original_preview_basis = preview_instance.basis
	original_preview_scale = preview_instance.scale


## Also resets the rotation, scale, and offset that the user has set by hand.
func reroll_preview_instance_transform() -> void:
	if preview_instance == null:
		printerr("[SceneBuilderDock] preview_instance is null inside reroll_preview_instance_transform()")
		return
	
	preview_instance.basis = Basis.IDENTITY
	reroll_random_settings()
	
	pos_offset = Vector3.ZERO
	rot_offset = 0
	scale_offset = 0


func select_item(collection_name: String, item_name: String) -> void:
	end_placement_mode()
	selected_item_name = item_name
	selected_item_data = items_by_collection[collection_name][item_name]
	placement_mode_enabled = true
	_set_item_highlight(collection_name, item_name, Color.GREEN)
	create_preview_instance()


func select_first_item() -> void:
	if (!ordered_keys_by_collection.has(selected_collection_name)):
		printerr("[SceneBuilderDock] Trying to select the first item, but the selected collection name does not exist: ", selected_collection_name)
		return
	var keys: Array = ordered_keys_by_collection[selected_collection_name]
	if keys.is_empty():
		printerr("[SceneBuilderDock] Trying to select the first item, but there are no items to select in this collection: ", selected_collection_name)
		return
	var _first_item: String = ordered_keys_by_collection[selected_collection_name][0]
	select_item(selected_collection_name, _first_item)


func select_next_collection() -> void:
	end_placement_mode()
	for idx in range(selected_collection_index + 1, selected_collection_index + num_collections + 1):
		var next_idx = idx % num_collections
		if is_collection_populated(next_idx):
			select_collection(next_idx)
			select_first_item()
			break
		else:
			print("[SceneBuilderDock] Collection is not populated: ", collection_names[next_idx])


func select_next_item() -> void:
	var ordered_keys: Array = ordered_keys_by_collection[selected_collection_name]
	var idx = ordered_keys.find(selected_item_name)
	if idx >= 0:
		var next_idx = (idx + 1) % ordered_keys.size()
		var next_name = ordered_keys[next_idx]
		select_item(selected_collection_name, next_name)
	else:
		printerr("[SceneBuilderDock] Next item not found? Current index: ", idx)


func select_previous_item() -> void:
	var ordered_keys: Array = ordered_keys_by_collection[selected_collection_name]
	var idx = ordered_keys.find(selected_item_name)
	if idx >= 0:
		select_item(selected_collection_name, ordered_keys[(idx - 1) % ordered_keys.size()])
	else:
		printerr("[SceneBuilderDock] Previous item not found")


func select_previous_collection() -> void:
	end_placement_mode()
	for idx in range(selected_collection_index - 1, selected_collection_index - num_collections - 1, -1):
		var prev_idx = (idx + num_collections) % num_collections
		if is_collection_populated(prev_idx):
			select_collection(prev_idx)
			select_first_item()
			break
		else:
			print("[SceneBuilderDock] Collection is not populated: ", collection_names[prev_idx])


func start_transform_mode(mode: TransformMode) -> void:
	original_mouse_position = viewport.get_mouse_position()
	transform_before_mode = preview_instance.global_transform
	pos_offset_before_mode = pos_offset
	current_transform_mode = mode
	
	match mode:
		TransformMode.POSITION_X, TransformMode.POSITION_Y, TransformMode.POSITION_Z:
			original_preview_position = preview_instance.global_position
		TransformMode.ROTATION_X, TransformMode.ROTATION_Y, TransformMode.ROTATION_Z:
			if checkbox_snap_enabled.button_pressed:
				var current_rotation = preview_instance.basis.get_euler()
				var snapped_rotation = snap_rotation_to_grid(current_rotation)
				preview_instance.rotation = snapped_rotation
				original_preview_basis = preview_instance.basis
			else:
				original_preview_basis = preview_instance.basis
			rot_offset = 0
		TransformMode.SCALE:
			original_preview_scale = preview_instance.scale
			scale_offset = 0
	
	reset_indicators()
	
	match mode:
		TransformMode.POSITION_X, TransformMode.ROTATION_X:
			lbl_indicator_x.self_modulate = Color.GREEN
		TransformMode.POSITION_Y, TransformMode.ROTATION_Y:
			lbl_indicator_y.self_modulate = Color.GREEN
		TransformMode.POSITION_Z, TransformMode.ROTATION_Z:
			lbl_indicator_z.self_modulate = Color.GREEN
		TransformMode.SCALE:
			lbl_indicator_scale.self_modulate = Color.GREEN


func get_instance_from_path(_uid: String) -> Node3D:
	var path: String = _get_item_scene_path({"uid": _uid})
	if path == "" or not ResourceLoader.exists(path):
		printerr("[SceneBuilderDock] No scene found for uid: ", _uid)
		return null
	
	var loaded: PackedScene = load(path) as PackedScene
	if loaded == null:
		printerr("[SceneBuilderDock] Loaded resource is not a PackedScene: ", path)
		return null
	
	var instance: Node = loaded.instantiate()
	if instance is Node3D:
		return instance
	
	printerr("[SceneBuilderDock] The instantiated scene's root is not a Node3D: ", path)
	if instance:
		instance.free()
	return null


# --


func update_config(_config: SceneBuilderConfig) -> void:
	config = _config


func reset_indicators() -> void:
	lbl_indicator_x.self_modulate = Color.WHITE
	lbl_indicator_y.self_modulate = Color.WHITE
	lbl_indicator_z.self_modulate = Color.WHITE
	lbl_indicator_scale.self_modulate = Color.WHITE


## Items don't snap when they follow the surface normal, or in local space.
func is_position_snapped() -> bool:
	return checkbox_snap_enabled.button_pressed and not btn_use_local_space.button_pressed and not btn_use_surface_normal.button_pressed


## Offsets snap by themselves, so that they can raise an item by exact steps from any height.
func _get_snapped_offset(offset: Vector3) -> Vector3:
	return snap_position_to_grid(offset) if is_position_snapped() else offset


func snap_position_to_grid(position: Vector3) -> Vector3:
	if !checkbox_snap_enabled.button_pressed:
		return position
	if btn_use_local_space.button_pressed:
		return position
	var snap_size = spinbox_translate_snap.value
	return Vector3(
		round(position.x / snap_size) * snap_size,
		round(position.y / snap_size) * snap_size,
		round(position.z / snap_size) * snap_size
	)


func snap_rotation_to_grid(rotation: Vector3) -> Vector3:
	if !checkbox_snap_enabled.button_pressed:
		return rotation
	if btn_use_local_space.button_pressed:
		return rotation
	var snap_radians = deg_to_rad(spinbox_rotate_snap.value)
	return Vector3(
		round(rotation.x / snap_radians) * snap_radians,
		round(rotation.y / snap_radians) * snap_radians,
		round(rotation.z / snap_radians) * snap_radians
	)


func snap_scale_to_grid(scale: Vector3) -> Vector3:
	if !checkbox_snap_enabled.button_pressed:
		return scale
	if btn_use_local_space.button_pressed:
		return scale
	var snap_amount = spinbox_scale_snap.value / 100.0
	return Vector3(
		round(scale.x / snap_amount) * snap_amount,
		round(scale.y / snap_amount) * snap_amount,
		round(scale.z / snap_amount) * snap_amount
	)


func clear_items() -> void:
	if _is_reloading:
		print("[SceneBuilderDock] A reload is in progress, not clearing the items")
		return
	
	# Clear thumbnail cache
	var count = thumbnail_generator.thumbnail_cache.size()
	thumbnail_generator.thumbnail_cache.clear()
	print("[SceneBuilderDock] Thumbnail cache cleared (%d entries)" % count)
	
	# The same collection stays open, since scenes may still be dropped on it.
	# Never clear the dictionary itself.
	end_placement_mode()
	selected_collection = {}
	
	# Clear loaded collections
	items_by_collection.clear()
	ordered_keys_by_collection.clear()
	_free_item_buttons()
	
	print("[SceneBuilderDock] All items cleared")
