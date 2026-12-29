# Steam World of Warships Utility

< [Back](https://github.com/vonschutter/RTD-Setup/blob/main/README.md) |

![Media Header](Media_files/swow-header.png "Executing the Script")
Watching your own World of Warships replays and getting the latest GE-Proton on Ubuntu or any other Linux distribution has never been easier! Just launch the script and pick your battle or Proton version!

## Startup and permissions

Run `rtd-steam-world-of-warships-utility` as your desktop user. The utility checks for YAD or Zenity, then looks for native Steam and per-user or system Flatpak Steam. It uses the same client for game launches, replays and the location of GE-Proton files.

If Steam is missing, RTD offers a system installation to administrators, using a native package when available or Flathub otherwise. For other users, RTD offers the Steam Flatpak for the current account only. The prompt includes adding Flathub if needed. No user-only install changes the system remote. Host packages such as Flatpak itself require an administrator.

Use `--auto` or `--noninteractive` for unattended dependency preparation. Neither option opens Steam, installs a game or launches the interface. A failure returns a nonzero status with a diagnostic. The standalone launcher needs network access to fetch missing RTD Core and replay code from the current main branches.

## Overview:

The purpose of this script is to simplify some tasks with your World of Warships game. It makes it easy to watch your replays, add the latest version of GE-Proton for Steam games, and some other tasks. As of this writing World of Warships automatically stores the last 30 replays on your system. There have been many posts asking how to watch them on Steam and Linux, so this script helps facilitate watching your WoW (installed via Steam) replays on Linux.

Usage:	Simply execute this script to accomplish this task. No parameters required.
Source: [Information at Valve (Steam)](https://developer.valvesoftware.com/wiki/Command_Line_Options#Command-Line_Parameters_2 "List of parameters ")

Main Window:
![Screenshot](Media_files/Screenshot2.png "Main window")

Select Replay:
![Screenshot](Media_files/screenshot.png "Executing the Script")

Select GE-Proton Versions to install:
![Screenshot](Media_files/Screenshot3.png "Main window")

Installing Proton:
![Screenshot](Media_files/Screenshot4.png "Main window")

## First launch

Start **RTD World of Warships Utility** from the RTD menu. Review any missing software prompt and approve the proposed scope to continue. **Install / launch game** opens World of Warships through the detected Steam client. After playing a battle, choose **Watch replay** and select a compatible file. If you have not yet played, the utility offers to open the game.
