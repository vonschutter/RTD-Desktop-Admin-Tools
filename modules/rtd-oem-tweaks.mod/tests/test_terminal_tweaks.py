#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::  test_terminal_tweaks.py // Linux
#:: Author(s):    RTD team
#:: Version:      Repository revision
#::
#:: Purpose:      Verify the Terminal switches and repair handoff without changing a desktop.
#:: Value:        Catch regressions in terminal tweaks before deployment.
#:: Usage:        Run from the checkout as a normal user, without sudo.
#:: Examples:     python3 -B -m unittest discover -s modules/rtd-oem-tweaks.mod/tests -p test_terminal_tweaks.py
#:: Dependencies: Python 3 unittest and the local RTD checkout; Bash for shell fixtures.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

"""Verify the Terminal switches and repair handoff without changing a desktop.

Run python3 -B -m unittest discover -s modules/rtd-oem-tweaks.mod/tests.
Requires Bash and Python 3. Private stand-ins replace authorization, package
installation and Theme Studio so unattended tests never touch user settings.
"""
from pathlib import Path
import os
import subprocess
import tempfile
import unittest


BACKEND = Path(__file__).resolve().parents[1] / "rtd-oem-tweaks"


class TerminalTweaks(unittest.TestCase):
    def setUp(self):
        # Stage the tweaks launcher and terminal settings.
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        (self.home / "modules/tweaks").mkdir(parents=True)
        # Source the real dispatcher without entering GNOME or the main menu.
        self.backend = self.home / "backend"
        self.backend.write_text(BACKEND.read_text().rsplit('main "$@"', 1)[0])
        self.studio = self.home / "studio"
        self.studio.write_text("""#!/bin/bash
[[ $1 == oem-terminal ]] || exit 99
case $2 in
    status) echo off; exit "${PROBE:-0}" ;;
    on|off) echo "studio $2"; exit "${RESULT:-0}" ;;
esac
""")
        self.studio.chmod(0o700)

    def check(self, command, expected, code=0, **env):
        # Check a terminal operation against the staged frontend.
        setup = """
source "$HOME/backend"
SCRIPT_DIR="$HOME/modules/tweaks"
# Hide standalone installations while testing the managed location.
PATH="$HOME/empty"
rtd_ui::desktop_prompt() { echo ask; [[ $CONSENT == yes ]]; }
rtd_ui::during_repair() { shift 2; "$@"; }
oem::deploy_themes() {
    echo repair
    /usr/bin/mkdir -p "$HOME/themes/modules/Theme-Studio"
    /usr/bin/cp "$HOME/studio" "$HOME/themes/modules/Theme-Studio/rtd-theme-studio"
}
rtd_login::terminal_motd() { echo "greeting $1"; }
"""
        result = subprocess.run(["bash", "-c", setup + command],
                                env=dict(HOME=str(self.home), PATH="/usr/bin:/bin", **env),
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, code, result.stderr)
        self.assertEqual(result.stdout.splitlines(), expected)

    @unittest.skipUnless(os.getenv('DISPLAY') or os.getenv('WAYLAND_DISPLAY'), 'needs a display')
    def test_gtk_queue_survives_search_and_partial_failure(self):
        # Retain hidden selections and keep failed changes available for retry.
        # Keep the real GTK event loop but stub all desktop operations.
        code = """
import runpy, subprocess, sys
app = runpy.run_path(sys.argv[1], run_name="tweaks")
from gi.repository import GLib
window = app["TweakWindow"]
calls = []
def backend(*args):
    calls.append(args)
    if args[0] == "--list-tweaks":
        rows = ["one", "two", "reload_shell"]
        text = "".join(f"{key}\\tTest\\tNot applied\\t{key}\\tDetails\\n" for key in rows)
        return subprocess.CompletedProcess(args, 0, text, "")
    return subprocess.CompletedProcess(args, int(args[1] == "two"), "", "fixture error")
window.refresh_tweaks.__globals__["run_backend"] = backend
w = window()
def drain():
    while w.busy:
        GLib.MainContext.default().iteration(True)
drain()
assert not w.apply.get_sensitive()
w.switches["one"].set_active(True)
w.switches["two"].set_active(True)
w.search_text = "no matches"
w.rebuild_pages()
assert w.stack.get_visible_child_name() == "empty"
assert len(w.pending_changes()) == 2
w.confirm = lambda *_: True
errors = []
w.show_error = lambda *args: errors.append(args)
w.apply_changes(None)
drain()
assert len(errors) == 1 and "fixture error" in errors[0][1]
assert [t.id for t, _ in w.pending_changes()] == ["two"]
assert calls.count(("--list-tweaks",)) == 2
"""
        subprocess.run(["python3", "-B", "-c", code, BACKEND.with_name("rtd-oem-tweaks-gtk.py")],
                       check=True, timeout=15, env=dict(os.environ, XDG_CONFIG_HOME=str(self.home)))

    def test_invalid_batch_cannot_partially_apply(self):
        # Validate every key before modifying the first setting.
        self.check('write_error() { :; }; apply_tweaks_cli motd unknown', [], 64)

    def test_profile_validation_and_unterminated_last_line(self):
        # Parse the final profile entry even if the file lacks a trailing newline.
        profile = self.home / "demo.profile"
        profile.write_text("motd\nunknown")
        cmd = 'PROFILE_DIR=$HOME; write_error() { :; }; apply_profile_cli demo'
        self.check(cmd, [], 64)
        profile.write_text("# test\nmotd")
        self.check(cmd, ["greeting on"])

    def test_greeting_is_independent_of_theme_studio(self):
        # Exercise the login message without installing a terminal theme.
        self.check("set_tweak_state_cli motd on; set_tweak_state_cli motd off",
                   ["greeting on", "greeting off"])

    def test_missing_studio_prompts_only_on_request_and_resumes_after_repair(self):
        # Continue with the original terminal selection after an approved repair.
        self.check("tweak_is_applied terminal_theme", [], 1)
        self.check("set_tweak_state_cli terminal_theme on", ["ask"], 130)
        self.check("set_tweak_state_cli terminal_theme on",
                   ["ask", "repair", "studio on"], CONSENT="yes")
        self.check("set_tweak_state_cli terminal_theme on", ["studio on"], 130, RESULT="125")
        self.check("set_tweak_state_cli terminal_theme on", [], 1, PROBE="1")


if __name__ == "__main__":
    unittest.main()
