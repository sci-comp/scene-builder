#!/usr/bin/env bash
# Runs the tests inside a real Godot editor, in a temporary project.
#
# Usage: tests/run_tests.sh <godot binary> [<godot binary>...]
#
#   ADDON=<dir>    Test another copy of addons/scene_builder
#   SCREEN=1       Run the tests for rendering, layout, and dragging instead. These need
#                  a window that nothing else touches, so xvfb-run is used if installed.
#   JOLT=1         Use Jolt Physics, which newer Godot versions use in new projects
#   KEEP=<dir>     Keep the temporary projects and logs in this folder
set -u

here="$(cd "$(dirname "$0")" && pwd)"
addon="${ADDON:-$here/../addons/scene_builder}"
work="${KEEP:-$(mktemp -d)}"
[ $# -gt 0 ] || { sed -n '2,13p' "$0"; exit 2; }
mkdir -p "$work"

run() { # <godot> <directory>
	local godot="$1" dir="$2" log="$2.log"
	rm -rf "$dir"; mkdir -p "$dir/xdg"
	cp -r "$here/project" "$dir/project"
	mkdir -p "$dir/project/addons/scene_builder"
	cp -r "$addon/." "$dir/project/addons/scene_builder/"
	[ -z "${JOLT:-}" ] || printf '\n[physics]\n\n3d/physics_engine="Jolt Physics"\n' >>"$dir/project/project.godot"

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
	run "$godot" "$work/$n-$(basename "$godot")" & pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
[ -n "${KEEP:-}" ] || rm -rf "$work"
exit $failed
