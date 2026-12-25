@tool
extends "test_case.gd"
## Nothing here uses the network. The updates are installed into a separate folder.

const TARGET: String = "res://.godot/update_test/addon/"
const BACKUP: String = "res://.godot/update_test/backup/"
const ZIP: String = "res://.godot/update_test/update.zip"

var updater: GDScript


func reset() -> void:
	updater = load(addon + "scene_builder_updater.gd")
	for dir: String in [TARGET, BACKUP]:
		updater._delete_files(dir, updater._list_files(dir))
		DirAccess.make_dir_recursive_absolute(dir)


func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute((TARGET + path).get_base_dir())
	var file := FileAccess.open(TARGET + path, FileAccess.WRITE)
	file.store_string(text)


func read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"


func make_update(files: Dictionary, commit: String = "abc") -> Dictionary:
	var update: Dictionary = {"branch": "test/branch", "commit": commit, "files": {}}
	for path: String in files:
		update["files"][path] = files[path].to_utf8_buffer()
	return update


func test_install() -> void:
	reset()
	write("plugin.cfg", "old")
	write("removed.gd", "old")
	write("Commands/removed.gd", "old")
	write("Old/removed.gd", "old")
	write("Commands/kept.gd", "old")
	write("scene_builder_config.tres", "user")
	write("icon_studio.tscn", "user")
	var error: String = updater.install(make_update({
		"plugin.cfg": "new", "Commands/kept.gd": "new", "New/added.gd": "new", "empty.txt": "",
		"scene_builder_config.tres": "new", "icon_studio.tscn": "new"}), TARGET, BACKUP)
	check_equal(error, "", "error")
	check_equal(read(TARGET + "plugin.cfg"), "new", "changed file")
	check_equal(read(TARGET + "Commands/kept.gd"), "new", "changed file in a folder")
	check_equal(read(TARGET + "New/added.gd"), "new", "added file")
	check_equal(read(TARGET + "removed.gd"), "<missing>", "removed file")
	check_equal(read(TARGET + "Commands/removed.gd"), "<missing>", "removed file in a folder")
	check(not DirAccess.dir_exists_absolute(TARGET + "Old"), "an empty folder was left")
	check_equal(read(TARGET + "scene_builder_config.tres"), "user", "config")
	check_equal(read(TARGET + "icon_studio.tscn"), "user", "icon studio")
	check_equal(read(BACKUP + "Commands/removed.gd"), "old", "backup")
	var version: Dictionary = updater.get_installed_version(TARGET)
	check_equal([version["branch"], version["commit"]], ["test/branch", "abc"], "installed version")


func test_failed_install_is_undone() -> void:
	reset()
	write("plugin.cfg", "old")
	write("Commands/a.gd", "old")
	write("installed_version.cfg", "old")
	# Nothing can be written there
	DirAccess.make_dir_recursive_absolute(TARGET + "blocked.gd")
	var error: String = updater.install(make_update({"plugin.cfg": "new", "New/added.gd": "new", "blocked.gd": "new"}), TARGET, BACKUP)
	check(error.contains("blocked.gd") and error.contains("was restored"), "message: " + error)
	check_equal(Array(updater._list_files(TARGET)), ["installed_version.cfg", "plugin.cfg", "Commands/a.gd"], "files")
	check_equal(read(TARGET + "plugin.cfg"), "old", "changed file")
	check_equal(read(TARGET + "installed_version.cfg"), "old", "installed version")
	DirAccess.remove_absolute(TARGET + "blocked.gd")
	check_equal(updater.install(make_update({"plugin.cfg": "new"}), TARGET, BACKUP), "", "error of the next update")
	check_equal(read(BACKUP + "plugin.cfg"), "old", "backup")


func test_backup_survives_a_failed_restore() -> void:
	reset()
	write("plugin.cfg", "good")
	write("a.gd", "good")
	var update: Dictionary = make_update({"plugin.cfg": "new", "blocked.gd": "new"})
	DirAccess.make_dir_recursive_absolute(TARGET + "blocked.gd")
	updater.install(update, TARGET, BACKUP)
	# As if the editor had been closed halfway, with a file that can't be restored
	write("plugin.cfg", "damaged")
	DirAccess.remove_absolute(TARGET + "a.gd")
	DirAccess.make_dir_recursive_absolute(TARGET + "a.gd")
	FileAccess.open(BACKUP + "unfinished_update", FileAccess.WRITE).close()
	var error: String = updater.install(update, TARGET, BACKUP)
	check(error.contains("could not be restored either (a.gd)"), "message: " + error)
	check_equal(read(BACKUP + "plugin.cfg"), "good", "backup after two failed updates")
	DirAccess.remove_absolute(TARGET + "a.gd")
	error = updater.install(update, TARGET, BACKUP)
	check(error.contains("was restored"), "message: " + error)
	check_equal([read(TARGET + "plugin.cfg"), read(TARGET + "a.gd")], ["good", "good"], "restored files")
	check(not FileAccess.file_exists(BACKUP + "unfinished_update"), "still marked as unfinished")
	DirAccess.remove_absolute(TARGET + "blocked.gd")


func test_repositories_and_links_are_not_updated() -> void:
	reset()
	var update: Dictionary = make_update({"plugin.cfg": "new"})
	write("plugin.cfg", "old")
	check_equal(updater.find_folder_problem(TARGET), "", "problem with a normal folder")
	var link: String = "res://.godot/update_test/link"
	check_equal(DirAccess.open("res://").create_link(ProjectSettings.globalize_path(TARGET), link), OK, "creating a link")
	check(updater.install(update, link + "/", BACKUP).contains("is a link"), "updated a link")
	DirAccess.remove_absolute(link)
	write(".git/HEAD", "ref")
	check(updater.install(update, TARGET, BACKUP).contains("git repository"), "updated a repository")
	check_equal(read(TARGET + ".git/HEAD"), "ref", ".git")
	check_equal(read(TARGET + "plugin.cfg"), "old", "file")


func test_icon_studio_is_updated_until_the_user_changes_it() -> void:
	reset()
	write("plugin.cfg", "old")
	updater.install(make_update({"plugin.cfg": "a", "icon_studio.tscn": "first"}), TARGET, BACKUP)
	updater.install(make_update({"plugin.cfg": "b", "icon_studio.tscn": "second"}), TARGET, BACKUP)
	check_equal(read(TARGET + "icon_studio.tscn"), "second", "unchanged by the user")
	write("icon_studio.tscn", "user")
	updater.install(make_update({"plugin.cfg": "c", "icon_studio.tscn": "third"}), TARGET, BACKUP)
	check_equal(read(TARGET + "icon_studio.tscn"), "user", "changed by the user")


func write_zip(files: Dictionary) -> Dictionary:
	var packer := ZIPPacker.new()
	packer.open(ZIP)
	for path: String in files:
		packer.start_file(path)
		packer.write_file(files[path].to_utf8_buffer())
		packer.close_file()
	packer.close()
	return updater.read_zip(ZIP)


func test_read_zip() -> void:
	reset()
	var files: Dictionary = {"r-abc/README.md": "x", "r-abc/addons/other/a.gd": "x", "r-abc/addons/scene_builder/Commands/a.gd": "x"}
	check(write_zip(files)["error"] != "", "accepted a zip without the plugin")
	for path: String in ["plugin.cfg", "scene_builder_plugin.gd", "scene_builder_dock.gd"]:
		files["r-abc/addons/scene_builder/" + path] = "x"
	var result: Dictionary = write_zip(files)
	check_equal(result["error"], "", "error")
	var paths: Array = result["files"].keys()
	paths.sort()
	check_equal(paths, ["Commands/a.gd", "plugin.cfg", "scene_builder_dock.gd", "scene_builder_plugin.gd"], "files")
	files["r-abc/addons/scene_builder/../../evil.gd"] = "x"
	check(write_zip(files)["error"] != "", "accepted a path outside of the addon")


func test_interface() -> void:
	reset()
	var node: Node = dock.updater
	check_equal(node.option_branch.get_item_text(node.option_branch.selected), "main", "selected branch")
	node._show_branches(["b", "main", "a"] as Array[String])
	var names: Array = range(node.option_branch.item_count).map(func(i: int) -> String: return node.option_branch.get_item_text(i))
	check_equal(names, ["main", "a", "b"], "branches")
	var update: Dictionary = make_update({"plugin.cfg": "x"})
	update.merge({"date": "today", "message": "Fix"})
	check(node._describe_update(update).contains("no update button"), "no warning about the missing updater")
	update["files"]["scene_builder_updater.gd"] = PackedByteArray()
	check(not node._describe_update(update).contains("no update button"), "a warning about the updater")
