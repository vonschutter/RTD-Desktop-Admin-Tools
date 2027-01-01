# RTD Desktop Admin Tools

Install using [RTD-Setup](https://github.com/vonschutter/RTD-Setup) with `--profile desktop` or `--profile vdi`. Select `--components core,desktop` for Desktop Admin without Themes. Both profiles default to Core, Desktop and Themes. The components share `/opt/rtd`. Do not copy this checkout over Core.

Read the [illustrated desktop guide](docs/DESKTOP.md) and [module list](modules/README.md). Core retains terminal tools and their optional GUI frontends. [Theme Studio](https://github.com/vonschutter/RTD-Themes) lives with its packs in RTD-Themes. The **RTD** application group is generated from module descriptors across all three components, including for GNOME and Plasma. GNOME-only tools require a GNOME session. Terminal commands are available through links in `/usr/local/bin`.

[Recognize the RTD applications](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/ICON_DESIGN.md). Each graphical command ships its own SVG, including the two commands in the shared system administration module.

## Installation ownership

```mermaid
flowchart LR
    Setup["Setup: verified checkout"] --> Layout["Desktop install.json"]
    Layout --> Commands["Module tools.json, icons and GUI companions"]
    Commands --> Core["Core: stage, verify and publish"]
    Core --> Desktop["Command links and desktop entries"]
    Core --> Undo["Receipt and rollback journal"]
```

The [Desktop installer manifest](install.json) maps the payload and declares required resources and commands. No separate program is needed for a file-only installation. Add commands to their module descriptors and change layout here, not in Setup. Core supplies registration, the GNOME login action and recovery. Themes owns Studio and its assets. See the [installation contract](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/DEPLOYMENT.md#component-installation-interface).

For development, check out Core alongside this repository. From Core run `python3 core/sync-module-bootstraps.py --check --modules ../RTD-Desktop-Admin-Tools/modules`. Keep tests and assets with their modules. The progress frontend, macOS setup and Windows splash here are used by the installer, not registered as applications.

[Configuration files and command registration](docs/CONFIGURATION_FILES.md)
