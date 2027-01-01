#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::  test_gallery.py // Linux
#:: Author(s):    RTD team
#:: Version:      Repository revision
#::
#:: Purpose:      Check Office Games cards and refresh behavior without installing games.
#:: Value:        Catch regressions in gallery before deployment.
#:: Usage:        Run from the checkout as a normal user, without sudo.
#:: Examples:     python3 -B -m unittest discover -s modules/light-weight-office-games.mod/tests -p test_gallery.py
#:: Dependencies: Python 3 unittest and the local RTD checkout; Bash for shell fixtures.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

"""Check Office Games cards and refresh behavior without installing games.

Run python3 -B -m unittest discover -s tests from this module. Requires Bash
and Python 3; GTK 3 and a display enable the interactive picker smoke test.
No package, desktop or network changes are made.
"""
import os
from pathlib import Path
import re
import subprocess
import sys
import unittest

MODULE = Path(__file__).resolve().parents[1]
SCRIPT = (MODULE / "rtd-light-weight-office-games").read_text()
ROWS = re.findall(r'\n\s*"([\w.]+\|[^"]+)"', SCRIPT)


class Gallery(unittest.TestCase):
    def test_artwork(self):
        # Verify the gallery has usable artwork for each listed game.
        self.assertEqual(len(ROWS), 16)

        for row in ROWS:
            app = row.split('|')[0]

            for kind in ('screen', 'icon'):
                path = MODULE / 'Media_files/games' / f'{app}-{kind}.png'
                self.assertEqual(path.read_bytes()[:8], b'\x89PNG\r\n\x1a\n')

    @unittest.skipUnless(os.getenv('DISPLAY') or os.getenv('WAYLAND_DISPLAY'), 'needs a display')
    def test_filtered_selection_and_scope(self):
        # Keep checked titles and the installation scope when the search hides a card.
        source = SCRIPT.split("<<'PY'\n", 1)[1].split('\nPY\n')[0]
        source = source.replace('if window.run()', """
choose(None, False)
assert not install.get_sensitive()
search.set_text('chess')
filter_games()
choose(None, True)
assert install.get_sensitive()
scope.set_active(1)
GLib.timeout_add(100, lambda: window.response(Gtk.ResponseType.OK))
if window.run()""")
        result = subprocess.check_output([sys.executable, '-I', '-c', source,
                                          MODULE / 'Media_files', *ROWS], text=True, timeout=10)
        self.assertEqual(result.splitlines(), ['system', 'org.gnome.Chess', 'org.kde.knights'])

    def test_refresh_only_after_new_installs_including_partial_success(self):
        # Refresh launchers for successful additions even if another game fails.
        source = SCRIPT.split('main() {')[0]

        for rows, expected in [('failed', ''), ('already-installed', ''), ('installed', '--menus-only'),
                               ('installed failed installed', '--menus-only')]:
            code = source + """
software::refresh_flatpak_desktop_registration() { echo "$*"; }
_install_summary_file=$(mktemp)
for result in $1; do printf '%s\\tExample\\n' "$result" >> "$_install_summary_file"; done
build_install_summary
exit 0
"""
            output = subprocess.check_output(['bash', '-c', code, 'test', rows], text=True)
            self.assertEqual(output.strip(), expected)
