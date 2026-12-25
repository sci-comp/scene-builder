extends RefCounted
class_name SceneBuilderToolbox

## The only supported location. Paths inside of it are the same in every project.
const ADDON_DIR: String = "res://addons/scene_builder/"

enum TransformMode {
	NONE,
	POSITION_X,
	POSITION_Y, 
	POSITION_Z,
	ROTATION_X,
	ROTATION_Y,
	ROTATION_Z,
	SCALE
}

enum ForwardAxis {
	POSITIVE_X,
	POSITIVE_Y,
	POSITIVE_Z,
	NEGATIVE_X,
	NEGATIVE_Y,
	NEGATIVE_Z
}

static func replace_first(s: String, pattern: String, replacement: String) -> String:
	var index = s.find(pattern)
	if index == -1:
		return s
	return s.substr(0, index) + replacement + s.substr(index + pattern.length())

static func replace_last(s: String, pattern: String, replacement: String) -> String:
	var index = s.rfind(pattern)
	if index == -1:
		return s
	return s.substr(0, index) + replacement + s.substr(index + pattern.length())

static func get_all_node_names(_node : Node) -> Array:
	var _all_node_names : Array = []
	for _child in _node.get_children():
		_all_node_names.append(_child.name)
		_all_node_names.append_array(get_all_node_names(_child))
	return _all_node_names

## Appends -n1, -n2, and so on, if the name is already taken. The names may be an
## Array, or a Dictionary with the names as keys, which is faster for many names.
static func increment_name_until_unique(new_name : String, all_names : Variant) -> String:
	var unique_name: String = new_name
	var suffix_counter: int = 1
	while unique_name in all_names:
		unique_name = new_name + "-n" + str(suffix_counter)
		suffix_counter += 1
	return unique_name

## True for anything that loads as a PackedScene, including imported models.
static func is_scene_file(path: String) -> bool:
	return path.get_extension().to_lower() in ResourceLoader.get_recognized_extensions_for_type("PackedScene")

## Replaces folders (paths ending with a slash) with the scenes inside of them, but not
## the ones in their subfolders.
static func find_scene_files(paths: PackedStringArray) -> PackedStringArray:
	var scene_paths: PackedStringArray = []
	for path in paths:
		if path.ends_with("/"):
			for file_name in DirAccess.get_files_at(path):
				# By type, since a .res or .glb file may also be a mesh or an animation
				if EditorInterface.get_resource_filesystem().get_file_type(path.path_join(file_name)) == "PackedScene":
					scene_paths.append(path.path_join(file_name))
		else:
			scene_paths.append(path)
	return scene_paths

## Returns a rotation basis to align the chosen forward axis with -Z (Godot's forward).
## Useful for placing objects along splines where models may have different forward axes.
static func get_forward_axis_rotation(axis: ForwardAxis) -> Basis:
	match axis:
		ForwardAxis.POSITIVE_X: # +X forward -> rotate -90° around Y
			return Basis(Quaternion(Vector3.UP, deg_to_rad(-90)))
		ForwardAxis.POSITIVE_Y: # +Y forward -> rotate 90° around X
			return Basis(Quaternion(Vector3.RIGHT, deg_to_rad(90)))
		ForwardAxis.POSITIVE_Z: # +Z forward -> rotate 180° around Y
			return Basis(Quaternion(Vector3.UP, deg_to_rad(180)))
		ForwardAxis.NEGATIVE_X: # -X forward -> rotate 90° around Y
			return Basis(Quaternion(Vector3.UP, deg_to_rad(90)))
		ForwardAxis.NEGATIVE_Y: # -Y forward -> rotate -90° around X
			return Basis(Quaternion(Vector3.RIGHT, deg_to_rad(-90)))
		ForwardAxis.NEGATIVE_Z: # -Z forward -> no rotation (Godot default)
			return Basis.IDENTITY
		_:
			printerr("[SceneBuilderToolbox] Invalid ForwardAxis value: ", axis)
			return Basis.IDENTITY

## Gets the dimensions of a scene by instantiating it temporarily and calculating AABB.
## Returns Vector3.ZERO if the scene has no measurable geometry. Hidden nodes are ignored.
static func get_scene_dimensions(uid: String) -> Vector3:
	var uid_int: int = ResourceUID.text_to_id(uid)
	
	if not ResourceUID.has_id(uid_int):
		printerr("[SceneBuilderToolbox] Invalid UID: ", uid)
		return Vector3.ZERO
	
	var path: String = ResourceUID.get_id_path(uid_int)
	
	if not ResourceLoader.exists(path):
		printerr("[SceneBuilderToolbox] Path does not exist: ", path)
		return Vector3.ZERO
	
	var loaded = load(path)
	if not loaded is PackedScene:
		printerr("[SceneBuilderToolbox] Resource is not a PackedScene: ", path)
		return Vector3.ZERO
	
	var instance = loaded.instantiate()
	if not instance is Node3D:
		instance.free()
		printerr("[SceneBuilderToolbox] Scene root is not Node3D: ", path)
		return Vector3.ZERO
	
	# The root's own transform is left out, since it is replaced when the scene is placed
	var aabbs: Array[AABB] = []
	_collect_aabbs(instance, Transform3D.IDENTITY, aabbs)
	instance.free()
	
	if aabbs.is_empty():
		return Vector3.ZERO
	
	var combined_aabb := aabbs[0]
	for aabb in aabbs:
		combined_aabb = combined_aabb.merge(aabb)
	
	return combined_aabb.size

## The scene isn't inside the tree, so global transforms are not available here.
static func _collect_aabbs(node: Node, transform: Transform3D, aabbs: Array[AABB]) -> void:
	if node is Node3D and not node.visible:
		return
	
	# Lights and particles have bounds too, but those are not the size of the item.
	var is_geometry: bool = node is GeometryInstance3D and not node is GPUParticles3D and not node is CPUParticles3D
	if node is CSGShape3D:
		# The root shape includes the others, which may also be holes. It has no bounds
		# until the next frame, unless we update it. There is no public method for this.
		is_geometry = node.is_root_shape()
		if is_geometry and node.has_method("_update_shape"):
			node._update_shape()
	
	# Flat meshes have a surface, but no volume
	if is_geometry and node.get_aabb().has_surface():
		aabbs.append(transform * node.get_aabb())
	
	for child in node.get_children():
		_collect_aabbs(child, transform * child.transform if child is Node3D else transform, aabbs)
