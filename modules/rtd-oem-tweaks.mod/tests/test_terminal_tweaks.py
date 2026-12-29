"""Verify the Terminal switches and repair handoff without changing a desktop.

Run python3 -B -m unittest discover -s modules/rtd-oem-tweaks.mod/tests.
Requires Bash and Python 3. Private stand-ins replace authorization, package
installation and Theme Studio so unattended tests never touch user settings.
"""
from pathlib import Path
import subprocess
import tempfile
import unittest


BACKEND = Path(__file__).resolve().parents[1] / "rtd-oem-tweaks"


class TerminalTweaks(unittest.TestCase):
    def setUp(self):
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
        setup = """
source "$HOME/backend"
SCRIPT_DIR="$HOME/modules/tweaks"
# Hide standalone installations while testing the managed location.
PATH="$HOME/empty"
rtd_ui::desktop_prompt() { echo ask; [[ $CONSENT == yes ]]; }
rtd_ui::during_repair() { shift 2; "$@"; }
oem::deploy_themes() {
    echo repair
    /usr/bin/mkdir -p "$HOME/modules/Theme-Studio"
    /usr/bin/cp "$HOME/studio" "$HOME/modules/Theme-Studio/rtd-theme-studio"
}
rtd_login::terminal_motd() { echo "greeting $1"; }
"""
        result = subprocess.run(["bash", "-c", setup + command],
                                env=dict(HOME=str(self.home), PATH="/usr/bin:/bin", **env),
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, code, result.stderr)
        self.assertEqual(result.stdout.splitlines(), expected)

    def test_greeting_is_independent_of_theme_studio(self):
        self.check("set_tweak_state_cli motd on; set_tweak_state_cli motd off",
                   ["greeting on", "greeting off"])

    def test_missing_studio_prompts_only_on_request_and_resumes_after_repair(self):
        self.check("tweak_is_applied terminal_theme", [], 1)
        self.check("set_tweak_state_cli terminal_theme on", ["ask"], 130)
        self.check("set_tweak_state_cli terminal_theme on",
                   ["ask", "repair", "studio on"], CONSENT="yes")
        self.check("set_tweak_state_cli terminal_theme on", ["studio on"], 130, RESULT="125")
        self.check("set_tweak_state_cli terminal_theme on", [], 1, PROBE="1")


if __name__ == "__main__":
    unittest.main()
