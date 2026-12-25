#!/usr/bin/env bash
# Runs the tests inside a real Godot editor, in a temporary project, for both
# places the addon can be installed: res://addons/scene_builder/ (Asset Library)
# and res://addons/scene_builder/addons/scene_builder/ (clone or submodule).
#
# Usage: tests/run_tests.sh <godot binary> [<godot binary>...]
#
#   ADDON=<dir>    Test another copy of addons/scene_builder
#   SCREEN=1       Run the tests for rendering, layout, and dragging instead. These need
#                  a window that nothing else touches, so xvfb-run is used if installed.
#   KEEP=<dir>     Keep the temporary projects and logs in this folder
set -u

here="$(cd "$(dirname "$0")" && pwd)"
addon="${ADDON:-$here/../addons/scene_builder}"
work="${KEEP:-$(mktemp -d)}"
[ $# -gt 0 ] || { sed -n '2,14p' "$0"; exit 2; }
mkdir -p "$work"

run() { # <godot> <layout> <directory>
	local godot="$1" layout="$2" dir="$3" target log="$3.log"
	rm -rf "$dir"; mkdir -p "$dir/xdg"
	cp -r "$here/project" "$dir/project"
	target="addons/scene_builder"
	[ "$layout" = nested ] && target="addons/scene_builder/addons/scene_builder"
	mkdir -p "$dir/project/$target"
	cp -r "$addon/." "$dir/project/$target/"
	sed -i.bak "s#@ADDON@#res://$target#" "$dir/project/project.godot" && rm "$dir/project/project.godot.bak"

	local args=(--headless) display=()
	if [ -n "${SCREEN:-}" ]; then
		args=(--rendering-driver opengl3 --audio-driver Dummy --resolution 1920x1080)
		command -v xvfb-run >/dev/null && display=(xvfb-run -a -s "-screen 0 1920x1080x24")
	fi
	# A new project, so this also tests the very first launch
	XDG_CONFIG_HOME="$dir/xdg" XDG_DATA_HOME="$dir/xdg" XDG_CACHE_HOME="$dir/xdg" \
		timeout 300 ${display[@]+"${display[@]}"} "$godot" "${args[@]}" --editor --path "$dir/project" >"$log" 2>&1

	local result="ok"
	grep -q "^TESTS DONE" "$log" || { result="failed"; echo "TEST FAIL: the editor stopped before the tests were done" >>"$log"; }
	grep -q "^TEST FAIL" "$log" && result="failed"
	# Errors raised by the addon, or by the tests
	grep -A3 "SCRIPT ERROR" "$log" | grep -q "scene_builder" && result="failed"
	echo "== $(basename "$dir"): $result, $(grep -c '^TEST PASS' "$log") passed"
	if [ "$result" = failed ]; then
		grep "^TEST FAIL" "$log"
		grep -A2 "SCRIPT ERROR" "$log" | head -30
		return 1
	fi
}

pids=(); failed=0; n=0
for godot in "$@"; do
	n=$((n + 1))
	for layout in flat nested; do
		run "$godot" "$layout" "$work/$n-$(basename "$godot")-$layout" & pids+=($!)
	done
done
for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
[ -n "${KEEP:-}" ] || rm -rf "$work"
exit $failed
