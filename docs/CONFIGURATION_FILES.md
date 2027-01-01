# RTD-Desktop-Admin-Tools configuration files

Read the documentation at the top of each JSON file for its purpose, consumers and an example. JSON does not support comments. In command descriptors, Core reserves only the top-level `_documentation` object for explanatory text. All other keys must name public commands.

## Deployment plan

[install.json](../install.json) tells Core where to publish this checkout. `prefix` is the fallback destination; `mounts` maps specific checkout paths to installed paths. `required` names files that must be present, and `commands` lists public entry points expected after registration. Paths are relative to the component or installation tree, not the current user's home. Test changes with a redirected Setup root before a live deployment.

The system administration module shares a destination with Core. Its [desktop-tools.json](../modules/oem-system-admin.mod/desktop-tools.json) supplements Core's descriptor rather than replacing it.

## Command registration

Each command key in a module descriptor names a command in the same directory. An empty object registers a command without supplying desktop metadata. Graphical entries can specify a display name, argument list and module-relative icon. Keep arguments as separate array elements. Check any companion file (`requires`), runtime capabilities (`needs`) and desktop restriction (`only`) before changing a launcher.

| Descriptor | Registered commands |
| --- | --- |
| [gnome-shell-extension-installer.mod/tools.json](../modules/gnome-shell-extension-installer.mod/tools.json) | `rtd-gnome-shell-extension-installer` |
| [light-weight-office-games.mod/tools.json](../modules/light-weight-office-games.mod/tools.json) | `rtd-light-weight-office-games` |
| [oem-app-runner.mod/tools.json](../modules/oem-app-runner.mod/tools.json) | `rtd-oem-app-runner` |
| [oem-system-admin.mod/desktop-tools.json](../modules/oem-system-admin.mod/desktop-tools.json) | `rtd-configure-huion`, `rtd-script-menu`, `rtd-tracker-force-update`, `rtd-xterm-sysconsole` |
| [rtd-oem-tweaks.mod/tools.json](../modules/rtd-oem-tweaks.mod/tools.json) | `rtd-oem-tweaks` |
| [steam-world-of-tanks-utility.mod/tools.json](../modules/steam-world-of-tanks-utility.mod/tools.json) | `rtd-steam-world-of-tanks-utility` |
| [steam-world-of-warships-utility.mod/tools.json](../modules/steam-world-of-warships-utility.mod/tools.json) | `rtd-steam-world-of-warships-utility` |
| [system-hardware-information.mod/tools.json](../modules/system-hardware-information.mod/tools.json) | `rtd-system-hardware-information` |
