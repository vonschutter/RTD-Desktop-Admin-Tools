# RTD Desktop Admin Tools

Install using [RTD-Setup](https://github.com/vonschutter/RTD-Setup) with `--profile desktop` or `--profile vdi`. The installer combines this release with [Core](https://github.com/vonschutter/RTD-Core-Admin-Tools) and [Themes](https://github.com/vonschutter/RTD-Themes) at `/opt/rtd`. Do not copy this checkout over Core.

Read the [illustrated desktop guide](docs/DESKTOP.md) and [module list](modules/README.md). Core retains terminal tools and their optional GUI frontends. [Theme Manager and Theme Studio](https://github.com/vonschutter/RTD-Themes) live with their packs in RTD-Themes. The **RTD** application group is generated from module descriptors across all three components, including for GNOME and Plasma. GNOME-only tools require a GNOME session. Terminal commands are available through links in `/usr/local/bin`.

For development, check out Core alongside this repository. From Core run `python3 core/sync-module-bootstraps.py --check --modules ../RTD-Desktop-Admin-Tools/modules`. Keep tests and assets with their modules. The progress frontend, macOS setup and Windows splash here are used by the installer, not registered as applications.
