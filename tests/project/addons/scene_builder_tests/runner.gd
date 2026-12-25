@tool
extends EditorPlugin
## Runs every method that starts with test_ in the scripts below, then quits.
## The first word of each line is read by run_tests.sh.

const TEST_SCRIPTS: Array[String] = ["test_startup.gd", "test_data.gd", "test_placement.gd", "test_tiling.gd", "test_updater.gd", "test_commands.gd", "test_drop.gd"]
# These run instead of the others when there is a screen. Drawing makes everything slow.
const SCREEN_TEST_SCRIPTS: Array[String] = ["test_screen.gd"]
const TIMEOUT_SECONDS: float = 20.0


func _enter_tree() -> void:
	run.call_deferred()


func run() -> void:
	# The dock loads its items in the background
	await get_tree().create_timer(3.0).timeout
	
	for file_name in TEST_SCRIPTS if DisplayServer.get_name() == "headless" else SCREEN_TEST_SCRIPTS:
		var tests: Node = load(get_script().resource_path.get_base_dir().path_join(file_name)).new()
		add_child(tests)
		for method in tests.get_script().get_script_method_list():
			if method["name"].begins_with("test_"):
				await run_test(tests, method["name"])
		tests.queue_free()
	
	print("TESTS DONE")
	get_tree().quit()


func run_test(tests: Node, method: String) -> void:
	tests.failures.clear()
	# Not awaited, because a script error in the test would leave us waiting forever
	var state: Dictionary = {"done": false}
	start_test(tests, method, state)
	var end: int = Time.get_ticks_msec() + int(TIMEOUT_SECONDS * 1000)
	while not state["done"]:
		if Time.get_ticks_msec() > end:
			tests.failures.append("did not finish")
			break
		await get_tree().process_frame
	
	if tests.failures.is_empty():
		print("TEST PASS %s" % method)
	for failure: String in tests.failures:
		print("TEST FAIL %s: %s" % [method, failure])


func start_test(tests: Node, method: String, state: Dictionary) -> void:
	await tests.before_each()
	await tests.call(method)
	state["done"] = true
