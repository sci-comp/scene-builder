@tool
extends Node
class_name SceneBuilderUpdater
## Replaces the addon with the newest commit of a branch on GitHub.
##
## Nothing is requested from GitHub until the update tab is opened, and nothing is
## changed until the user confirms it.

const REPOSITORY: String = "sci-comp/scene-builder"
const DEFAULT_BRANCH: String = "main"
const TIMEOUT_SECONDS: float = 60.0

const ADDON_DIR: String = SceneBuilderToolbox.ADDON_DIR
const BACKUP_DIR: String = "res://.godot/scene_builder_backup/"
# In the backup folder while the addon is being changed. If it's still there later, then
# the addon may be incomplete, and must not replace the backup.
const UNFINISHED_FILE: String = "unfinished_update"
const DOWNLOAD_PATH: String = "res://.godot/scene_builder_update.zip"

# Written after an update, there is none if the addon was installed in another way
const VERSION_FILE: String = "installed_version.cfg"
# These belong to the user
const CONFIG_FILE: String = "scene_builder_config.tres"
const ICON_STUDIO_FILE: String = "icon_studio.tscn"
# A download without these is not the addon
const REQUIRED_FILES: Array[String] = ["plugin.cfg", "scene_builder_plugin.gd", "scene_builder_dock.gd"]
const UPDATER_FILE: String = "scene_builder_updater.gd"

var option_branch: OptionButton
var btn_update: Button
var lbl_installed: Label

var _has_branches: bool = false
var _is_busy: bool = false


func set_up(tab: Control, _option_branch: OptionButton, _btn_update: Button, _lbl_installed: Label) -> void:
	option_branch = _option_branch
	btn_update = _btn_update
	lbl_installed = _lbl_installed
	
	_show_installed_version()
	_show_branches([])
	btn_update.pressed.connect(update_to_selected_branch)
	tab.visibility_changed.connect(func() -> void:
		if tab.is_visible_in_tree() and not _has_branches:
			refresh_branches())


# ---- Interface ---------------------------------------------------------------


func _show_installed_version() -> void:
	var version: Dictionary = get_installed_version()
	if version.is_empty():
		lbl_installed.text = "Installed: by hand"
		lbl_installed.tooltip_text = "The branch is only known after the first update"
	else:
		lbl_installed.text = "Installed: %s (%s)" % [version["branch"], version["commit"].left(7)]
		lbl_installed.tooltip_text = "%s\n%s" % [version["branch"], version["commit"]]


## Selects the installed branch if it still exists, and the default branch otherwise.
func _show_branches(branches: Array[String]) -> void:
	var names: Array[String] = branches.duplicate()
	names.sort()
	names.erase(DEFAULT_BRANCH)
	names.push_front(DEFAULT_BRANCH)
	
	option_branch.clear()
	for branch in names:
		option_branch.add_item(branch)
	option_branch.select(maxi(0, names.find(get_installed_version().get("branch", DEFAULT_BRANCH))))


func refresh_branches() -> void:
	if _is_busy:
		return
	_set_busy(true)
	var response: Dictionary = await _request("https://api.github.com/repos/%s/branches?per_page=100" % REPOSITORY)
	_set_busy(false)
	
	var branches: Array[String] = []
	var data: Variant = JSON.parse_string(response["body"].get_string_from_utf8()) if response["error"] == "" else null
	if data is Array:
		for branch: Variant in data:
			branches.append(str(branch["name"]))
	
	if branches.is_empty():
		_notify("Unable to list the branches: %s" % (response["error"] if response["error"] != "" else "unexpected answer"), EditorToaster.SEVERITY_WARNING)
		return
	_has_branches = true
	_show_branches(branches)


func update_to_selected_branch() -> void:
	if _is_busy or option_branch.selected < 0:
		return
	var branch: String = option_branch.get_item_text(option_branch.selected)
	
	# Also checked by install(), but there is no need to download anything
	var problem: String = find_folder_problem()
	if problem != "":
		_notify("Nothing was changed. %s" % problem, EditorToaster.SEVERITY_ERROR)
		return
	
	_set_busy(true)
	var update: Dictionary = await download(branch)
	_set_busy(false)
	
	if update["error"] != "":
		_notify("Nothing was changed. %s" % update["error"], EditorToaster.SEVERITY_ERROR)
		return
	
	var dialog := ConfirmationDialog.new()
	dialog.title = "Update Scene Builder"
	dialog.dialog_text = _describe_update(update)
	dialog.dialog_autowrap = true
	dialog.ok_button_text = "Install and restart"
	dialog.confirmed.connect(_install_and_restart.bind(update))
	dialog.visibility_changed.connect(func() -> void: if not dialog.visible: dialog.queue_free())
	EditorInterface.get_base_control().add_child(dialog)
	dialog.popup_centered(Vector2i(560, 0))


func _describe_update(update: Dictionary) -> String:
	var lines: PackedStringArray = []
	lines.append("%s (%s)\n%s\n%s" % [update["branch"], update["commit"].left(7), update["date"], update["message"]])
	if get_installed_version().get("commit", "") == update["commit"]:
		lines.append("This version is already installed.")
	if not update["files"].has(UPDATER_FILE):
		lines.append("WARNING: this version has no update button. To switch back, you will have to install Scene Builder by hand.")
	lines.append("Everything in %s is replaced, except for your settings. The current files are copied to %s first. Your items and collections are not touched." % [ADDON_DIR, BACKUP_DIR])
	lines.append("All open scenes are saved, then the editor restarts. A new scene that was never saved to a file is lost.")
	return "\n\n".join(lines)


func _install_and_restart(update: Dictionary) -> void:
	var error: String = install(update)
	if error != "":
		_notify(error, EditorToaster.SEVERITY_ERROR)
		return
	EditorInterface.restart_editor(true)


func _set_busy(is_busy: bool) -> void:
	_is_busy = is_busy
	btn_update.disabled = is_busy
	btn_update.text = "Wait..." if is_busy else "Update"


func _notify(message: String, severity: EditorToaster.Severity) -> void:
	print("[SceneBuilderUpdater] ", message)
	EditorInterface.get_editor_toaster().push_toast("Scene Builder: " + message, severity)


# ---- Download ----------------------------------------------------------------


## Returns {error, branch, commit, date, message, files}. The files are
## {path inside of the addon: contents}.
func download(branch: String) -> Dictionary:
	var response: Dictionary = await _request("https://api.github.com/repos/%s/commits/%s" % [REPOSITORY, branch.uri_encode()])
	if response["error"] != "":
		return {"error": "Unable to find the branch '%s': %s" % [branch, response["error"]]}
	
	var data: Variant = JSON.parse_string(response["body"].get_string_from_utf8())
	if not data is Dictionary or not data.get("sha", "") is String or not data.get("sha", "").is_valid_hex_number():
		return {"error": "GitHub sent an unexpected answer."}
	
	# By commit, so that we install exactly what the dialog describes
	response = await _request("https://codeload.github.com/%s/zip/%s" % [REPOSITORY, data["sha"]])
	if response["error"] != "":
		return {"error": "The download failed: %s" % response["error"]}
	
	var file := FileAccess.open(DOWNLOAD_PATH, FileAccess.WRITE)
	if file == null:
		return {"error": "Unable to write %s: %s" % [DOWNLOAD_PATH, error_string(FileAccess.get_open_error())]}
	file.store_buffer(response["body"])
	file.close()
	
	var update: Dictionary = read_zip(DOWNLOAD_PATH)
	DirAccess.remove_absolute(DOWNLOAD_PATH)
	update["branch"] = branch
	update["commit"] = data["sha"]
	update["date"] = str(data["commit"]["committer"]["date"]).replace("T", " ").replace("Z", " UTC")
	update["message"] = str(data["commit"]["message"]).get_slice("\n", 0)
	return update


## Returns {error, files}
static func read_zip(path: String) -> Dictionary:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return {"error": "The download is not a zip file.", "files": {}}
	
	var files: Dictionary = {}
	for zip_path in zip.get_files():
		# GitHub puts everything in one folder: scene-builder-<commit>/addons/scene_builder/..
		var parts: PackedStringArray = zip_path.split("/", true, 3)
		if parts.size() < 4 or parts[1] != "addons" or parts[2] != "scene_builder" or zip_path.ends_with("/"):
			continue
		if ".." in parts[3].split("/"):
			zip.close()
			return {"error": "The download has an invalid path: %s" % zip_path, "files": {}}
		files[parts[3]] = zip.read_file(zip_path)
	zip.close()
	
	for required in REQUIRED_FILES:
		if not files.has(required) or files[required].is_empty():
			return {"error": "The download has no %s." % required, "files": {}}
	return {"error": "", "files": files}


## Returns {error, body}
func _request(url: String) -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = TIMEOUT_SECONDS
	request.use_threads = true
	
	# The same proxy as the editor's own Asset Library
	var settings: EditorSettings = EditorInterface.get_editor_settings()
	if settings.has_setting("network/http_proxy/host") and settings.get_setting("network/http_proxy/host") != "":
		request.set_https_proxy(settings.get_setting("network/http_proxy/host"), settings.get_setting("network/http_proxy/port"))
	add_child(request)
	
	var error: Error = request.request(url)
	if error != OK:
		request.queue_free()
		return {"error": error_string(error), "body": PackedByteArray()}
	
	var response: Array = await request.request_completed
	request.queue_free()
	
	var message: String = ""
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		message = "no connection to GitHub (error %d)" % response[0]
	elif response[1] == 403 or response[1] == 429:
		message = "GitHub allows a limited number of requests per hour, try again later"
	elif response[1] != 200:
		message = "GitHub answered with code %d" % response[1]
	return {"error": message, "body": response[3]}


# ---- Install -----------------------------------------------------------------


static func get_installed_version(addon_dir: String = ADDON_DIR) -> Dictionary:
	var file := ConfigFile.new()
	if file.load(addon_dir + VERSION_FILE) != OK:
		return {}
	return {
		"branch": str(file.get_value("installed", "branch", "")),
		"commit": str(file.get_value("installed", "commit", "")),
		"icon_studio_md5": str(file.get_value("installed", "icon_studio_md5", "")),
	}


## An update would delete the history of a git repository, or change files outside of the
## project. Returns an empty string if there is no such problem.
static func find_folder_problem(addon_dir: String = ADDON_DIR) -> String:
	if FileAccess.file_exists(addon_dir + ".git") or DirAccess.dir_exists_absolute(addon_dir + ".git"):
		return "%s is a git repository, use git to switch to another branch." % addon_dir
	var folder: String = addon_dir.trim_suffix("/")
	var parent := DirAccess.open(folder.get_base_dir())
	if parent != null and parent.is_link(folder.get_file()):
		return "%s is a link to another folder. Update that folder by hand instead." % addon_dir
	return ""


## Makes the folder equal to the files of the update, apart from the user's own files.
## Returns an empty string, or a description of what went wrong.
static func install(update: Dictionary, addon_dir: String = ADDON_DIR, backup_dir: String = BACKUP_DIR) -> String:
	var problem: String = find_folder_problem(addon_dir)
	if problem != "":
		return "Nothing was changed. %s" % problem
	
	var files: Dictionary = update["files"].duplicate()
	var old_files: PackedStringArray = _list_files(addon_dir)
	
	if old_files.has(CONFIG_FILE):
		files.erase(CONFIG_FILE)
	
	var new_studio: PackedByteArray = files.get(ICON_STUDIO_FILE, PackedByteArray())
	if old_files.has(ICON_STUDIO_FILE) and not new_studio.is_empty():
		# Without a version file, we can't tell whether the user has changed it
		var current_md5: String = FileAccess.get_md5(addon_dir + ICON_STUDIO_FILE)
		if current_md5 != get_installed_version(addon_dir).get("icon_studio_md5", "") and current_md5 != _get_md5(new_studio):
			files.erase(ICON_STUDIO_FILE)
			print("[SceneBuilderUpdater] Kept your %s. Delete it before updating to get the new one." % ICON_STUDIO_FILE)
	
	var version := ConfigFile.new()
	version.set_value("installed", "branch", update["branch"])
	version.set_value("installed", "commit", update["commit"])
	version.set_value("installed", "icon_studio_md5", _get_md5(new_studio))
	files[VERSION_FILE] = version.encode_to_text().to_utf8_buffer()
	
	# Make sure that we can go back before changing anything
	if FileAccess.file_exists(backup_dir + UNFINISHED_FILE):
		print("[SceneBuilderUpdater] The last update did not finish, keeping the backup from before it")
	else:
		_delete_files(backup_dir, _list_files(backup_dir))
		for path in old_files:
			var contents: PackedByteArray = FileAccess.get_file_as_bytes(addon_dir + path)
			var was_read: bool = not contents.is_empty() or FileAccess.get_open_error() == OK
			if not was_read or not _write_file(backup_dir + path, contents):
				return "Nothing was changed. Unable to copy %s to %s" % [path, backup_dir]
		if not _write_file(backup_dir + UNFINISHED_FILE, PackedByteArray()):
			return "Nothing was changed. Unable to write to %s" % backup_dir
	
	var error: String = _replace_files(addon_dir, files, old_files)
	if error != "":
		var not_restored: PackedStringArray = _restore(addon_dir, backup_dir)
		if not not_restored.is_empty():
			return "%s. The previous version could not be restored either (%s). Close Godot, then copy the files in %s to %s by hand." % [
					error, ", ".join(not_restored), ProjectSettings.globalize_path(backup_dir), ProjectSettings.globalize_path(addon_dir)]
	DirAccess.remove_absolute(backup_dir + UNFINISHED_FILE)
	if error != "":
		return "%s. The previous version was restored." % error
	
	print("[SceneBuilderUpdater] Installed %s (%s)" % [update["branch"], update["commit"]])
	return ""


## Returns an empty string, or a description of what went wrong.
static func _replace_files(addon_dir: String, files: Dictionary, old_files: PackedStringArray) -> String:
	for path: String in files:
		if not _write_file(addon_dir + path, files[path]):
			return "Unable to write %s" % path
	
	# Scripts that were removed or renamed would otherwise clash with the new ones
	var leftovers: PackedStringArray = []
	for path in old_files:
		if not files.has(path) and not path in [CONFIG_FILE, ICON_STUDIO_FILE]:
			leftovers.append(path)
	_delete_files(addon_dir, leftovers)
	for path in leftovers:
		if FileAccess.file_exists(addon_dir + path):
			return "Unable to delete %s" % path
	return ""


## Makes the folder equal to the backup. Returns the files for which that failed.
static func _restore(addon_dir: String, backup_dir: String) -> PackedStringArray:
	var failed: PackedStringArray = []
	var paths: PackedStringArray = _list_files(backup_dir)
	paths.remove_at(paths.find(UNFINISHED_FILE))
	for path in paths:
		var contents: PackedByteArray = FileAccess.get_file_as_bytes(backup_dir + path)
		# Most files are often unchanged, and writing to them could only do harm
		if not _has_contents(addon_dir + path, contents) and not _write_file(addon_dir + path, contents):
			failed.append(path)
	
	for path in _list_files(addon_dir):
		if not paths.has(path):
			_delete_files(addon_dir, [path])
			if FileAccess.file_exists(addon_dir + path):
				failed.append(path)
	return failed


static func _list_files(dir: String, sub_dir: String = "") -> PackedStringArray:
	var paths: PackedStringArray = []
	var access := DirAccess.open(dir + sub_dir)
	if access == null:
		return paths
	access.include_hidden = true
	for file_name in access.get_files():
		paths.append(sub_dir + file_name)
	for dir_name in access.get_directories():
		if not access.is_link(dir_name):
			paths.append_array(_list_files(dir, sub_dir + dir_name + "/"))
	return paths


static func _write_file(path: String, contents: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(contents)
	file.close()
	# A full disk is often not reported as an error
	return _has_contents(path, contents)


static func _has_contents(path: String, contents: PackedByteArray) -> bool:
	return FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == contents


static func _delete_files(dir: String, paths: PackedStringArray) -> void:
	for path in paths:
		DirAccess.remove_absolute(dir + path)
		# Fails for folders that still have files, which is what we want
		if path.contains("/"):
			DirAccess.remove_absolute((dir + path).get_base_dir())


static func _get_md5(contents: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_MD5)
	if not contents.is_empty():
		context.update(contents)
	return context.finish().hex_encode()
