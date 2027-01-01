#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::  test_replay_launch.py // Linux
#:: Author(s):    RTD team
#:: Version:      Repository revision
#::
#:: Purpose:      Verify both RTD replay utilities with fake launchers and Steam clients.
#:: Value:        Catch regressions in replay launch before deployment.
#:: Usage:        Run from the checkout as a normal user, without sudo.
#:: Examples:     python3 -B -m unittest discover -s modules/steam-world-of-warships-utility.mod/tests -p test_replay_launch.py
#:: Dependencies: Python 3 unittest and the local RTD checkout; Bash for shell fixtures.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

"""Verify both RTD replay utilities with fake launchers and Steam clients.

Run python3 -B -m unittest discover -s modules/steam-world-of-warships-utility.mod/tests
from Desktop Admin. Requires Python 3 and Bash; no network, display, installed
games, administrator rights or system changes. All choices use a private HOME.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

MODULES = Path(__file__).resolve().parents[2]


class ReplayLaunchTests(unittest.TestCase):
    def setUp(self):
        # Create test Steam commands and sample replay paths.
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.tools = self.root / 'bin'
        self.tools.mkdir()
        (self.root / 'core').mkdir()
        (self.root / 'modules').mkdir()
        # A local fixture library makes any attempted package install impossible.
        (self.root / 'core/_rtd_library').write_text("""
library::is_ready() { return 0; }
rtd_ui::unattended() { [[ ${RTD_NONINTERACTIVE:-0} == 1 ]]; }
software::desktop_require() { :; }
software::desktop_app() {
    echo "$*" >> "$HOME/checks"
    [[ -z ${CANCEL:-} ]] || return 125
    RTD_APP_COMMAND=(flatpak run --user "$3")
    RTD_APP_SCOPE=user
}
rtd_ui::failure() { echo "$*" >&2; return 1; }
""")
        shutil.copy(MODULES / 'steam-replays.bash', self.root / 'modules')

        for name, body in [('flatpak', 'printf "%s\\n" "$@" > "$HOME/launch"'),
                           ('yad', '''
echo "$*" >> "$HOME/ui"
if [[ $* == *--file* ]]; then echo "$REPLAY"; exit 0; fi
if [[ -f $HOME/seen ]]; then exit 1; fi
touch "$HOME/seen"
exit "${ACTION:-2}"''')]:
            tool = self.tools / name
            tool.write_text('#!/bin/bash\n' + body + '\n')
            tool.chmod(0o755)

    def start(self, game, *options, status=0, **env):
        # Launch a replay through the isolated game wrapper.
        name = f'steam-world-of-{game}-utility'
        folder = self.root / 'modules' / (name + '.mod')
        folder.mkdir(exist_ok=True)
        app = folder / ('rtd-' + name)
        shutil.copy(MODULES / folder.name / app.name, app)
        result = subprocess.run([app, *options], cwd=self.root, text=True, capture_output=True, timeout=6,
                                env=dict(PATH=f'{self.tools}:/usr/bin:/bin', HOME=str(self.root),
                                         DISPLAY=':test', **env))
        self.assertEqual(result.returncode, status, result.stderr)
        self.assertNotIn('Permission denied', result.stderr)

    def test_both_games_use_the_resolved_flatpak(self):
        # Use the resolved user installation and the correct Steam ID for each game.

        for game, app_id in [('warships', '552990'), ('tanks', '1407200')]:
            self.start(game)
            self.assertEqual((self.root / 'launch').read_text().splitlines(),
                             ['run', '--user', 'com.valvesoftware.Steam', '-applaunch', app_id])
            (self.root / 'seen').unlink()

    def test_replay_filename_with_spaces_is_one_argument(self):
        # Preserve a path containing spaces across the shell and Steam argument boundary.
        replay = self.root / '.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/World of Warships/replays/my battle.wowsreplay'
        replay.parent.mkdir(parents=True)
        replay.touch()
        self.start('warships', ACTION='0', REPLAY=str(replay))
        self.assertEqual((self.root / 'launch').read_text().splitlines()[-1], './replays/my battle.wowsreplay')

    def test_unattended_and_declined_requests_never_launch_the_game(self):
        # Keep dependency checks separate from interactive gameplay.

        for flag in ('--auto', '--noninteractive'):
            self.start('tanks', flag)

        self.start('warships', CANCEL='1', status=125)
        self.assertEqual(len((self.root / 'checks').read_text().splitlines()), 3)
        self.assertFalse((self.root / 'ui').exists())
        self.assertFalse((self.root / 'launch').exists())
