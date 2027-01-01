#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::  test_extension_installer.py // Linux
#:: Author(s):    RTD team
#:: Version:      Repository revision
#::
#:: Purpose:      Install sample GNOME extensions offline and verify failed updates are safe.
#:: Value:        Catch regressions in extension installer before deployment.
#:: Usage:        Run from the checkout as a normal user, without sudo.
#:: Examples:     python3 -B -m unittest discover -s modules/gnome-shell-extension-installer.mod/tests -p test_extension_installer.py
#:: Dependencies: Python 3 unittest and the local RTD checkout; Bash for shell fixtures.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

"""Install sample GNOME extensions offline and verify failed updates are safe.

Run python3 -B -m unittest discover -s modules/gnome-shell-extension-installer.mod/tests.
Uses Bash, Python, GLib and private download/session fixtures. No elevated
access, real Shell changes or HTTP calls are made.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile


APP = Path(__file__).resolve().parents[1] / 'rtd-gnome-shell-extension-installer'


@unittest.skipIf(os.geteuid() == 0, 'test only the user-local destination')
class InstallerTests(unittest.TestCase):
    def test_selected_id_and_archive_must_agree(self):
        # Reject a bundle that identifies a different extension before replacing the installed copy.
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            uuid = 'example@local'
            info = {'name': 'Example', 'uuid': uuid, 'pk': 307, 'creator': 'Test',
                    'shell_version_map': {'50': {'pk': 321, 'version': 2}}}
            (root / 'info').write_text(json.dumps(info))

            for tool, body in {
                    'gnome-shell': 'echo "GNOME Shell 50.1"',
                    'gnome-extensions': 'exit 0',
                    'curl': '''while (( $# )); do
    if [[ $1 == -o ]]; then cp "$HOME/data.zip" "$2"; exit $?; fi
    shift
done
cat "$HOME/info"'''}.items():
                command = root / tool
                command.write_text('#!/bin/bash\n' + body + '\n')
                command.chmod(0o755)

            temp = root / 'work'
            temp.mkdir()
            env = dict(os.environ, HOME=work, XDG_DATA_HOME=work + '/.local/share',
                       TMPDIR=str(temp), PATH=work + ':/usr/bin:/bin')
            installed = root / '.local/share/gnome-shell/extensions' / uuid

            for case in ('first', 'wrong-uuid', 'unsafe-path', 'upgrade'):
                with self.subTest(case=case):
                    with zipfile.ZipFile(root / 'data.zip', 'w') as archive:
                        archive.writestr('metadata.json', json.dumps({
                            'uuid': 'other@test' if case == 'wrong-uuid' else uuid, 'version': 1}, indent=2))
                        archive.writestr('extension.js', case)
                        if case == 'unsafe-path':
                            archive.writestr('../outside', '')
                    result = subprocess.run(['bash', APP, '307', '--yes'], env=env, cwd=work,
                                            capture_output=True, text=True, timeout=6)
                    ok = case in ('first', 'upgrade')
                    self.assertEqual(result.returncode == 0, ok, result.stderr + result.stdout)
                    self.assertEqual((installed / 'extension.js').read_text(), 'upgrade' if case == 'upgrade' else 'first')
                    self.assertFalse(list(temp.iterdir()))
