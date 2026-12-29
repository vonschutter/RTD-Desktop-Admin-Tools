# Set up software and the desktop

[Task guide](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/USE_CASES.md) · [Maintenance](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/MAINTENANCE.md) · [Troubleshooting](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/TROUBLESHOOTING.md)

Desktop Admin and Theme Studio are independent Setup choices. Select both for all tasks below. Desktop Tweaks uses Core’s GNOME functions; Studio and its icon packs, backgrounds and layout dependencies come from [RTD Themes](https://github.com/vonschutter/RTD-Themes).

## When a desktop application needs software

RTD checks what is installed before offering a repair. Review the proposed packages and installation scope. A system repair requests administrator authentication. After a successful check, the original tool opens. If setup fails, the dialog explains what to check. Cancelling leaves the requested application unopened.

The Warships and Tanks utilities can use an existing native or Flatpak Steam installation. If Steam is missing, a non-admin can install it from Flathub for their account when Flatpak is available. If Flatpak itself is missing, an administrator must first install the host runtime. **Software Bundles** and **Office Games** are dedicated installers: they require sudo access and do not silently substitute a personal installation.

## Configure a fresh Linux workstation

Run `rtd-oem-bundle-manager` or open **RTD → RTD Software Bundles**. Use **Esc** for a window or **F11** to toggle full screen. On the left, **1/4** means one of four applications is installed for the system.

![Software bundles and installed application counts](images/main.png)

1. Choose **Add software**. Browse the capabilities on the left or press **Ctrl+F** to search for a task or application.
2. Click **Add bundle** to select all missing titles, or choose individual applications on the right. You can deselect titles from a bundle and combine selections across bundles. The RTD library handles dependencies.
3. Choose **Review changes**, check the sources and select **Install**. Authorize the requested changes. Watch the log and use **Retry failed** after correcting a problem.

![Individual application selections in a browser bundle](images/install.png)

### Remove an unwanted bundle

Choose **Remove software**. Select **Remove bundle** or click just the installed titles you no longer want. Check **Review changes** before choosing **Remove**. This affects system packages for all users, even if they weren't installed through RTD. Back up your data and keep shared tools you still need. One-way OEM configuration actions are not uninstallable software.

![Choosing a media bundle for removal](images/remove.png)

See the [Bundle Manager guide](https://github.com/vonschutter/RTD-Core-Admin-Tools/tree/main/modules/oem-bundle-manager.mod) for troubleshooting and unattended use, or [individual package administration](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/MAINTENANCE.md#find-or-remove-a-package) for other packages.

## Change and save GNOME tweaks

Run these commands **as the logged-in GNOME user**, not with sudo. For KDE, use Plasma's settings instead. Do not apply a GNOME tweak profile to another desktop.

1. Run `rtd-oem-tweaks --status` and note the current state of the setting you want to change. Launch `rtd-oem-tweaks`. The alternative checklist is `rtd-oem-tweaks --zenity`.
2. Open **Profiles → Save Enabled as Profile** and name the current set, for example `before-lab`. A profile records enabled tweak IDs; it is not a full desktop backup.
3. Pick one category, change a visible setting such as battery percentage or clock details, and choose **Apply Changes**. Use **Refresh Status** and check the actual desktop. Some settings require signing out and in.
4. Save the new set with a different name. To reuse it, inspect the text file in `~/.config/rtd/oem-tweak-profiles/`, copy the desired profile to the same location on the other account, then **Load Profile** and review before **Apply Profile**.
5. To revert, load and apply the earlier set. Applying a profile matches toggles to the saved set, including settings that should be off. Check the results rather than assuming it only enables new options.

![OEM Tweaks showing categories, individual controls and Apply Changes](../modules/rtd-oem-tweaks.mod/Media_files/Screenshot.png)

For a greeting without a new prompt, open **Terminal → Show a message of the day (MOTD)**. To change the prompt and colors too, enable **Use the RTD prompt and terminal theme**. Choose **Apply Changes** and open a new terminal. The [terminal controls](../modules/rtd-oem-tweaks.mod/README.md#terminal-greeting-and-theme) can also be used separately from the command line.

## Try a look and revert it

Use [RTD Theme Studio](https://github.com/vonschutter/RTD-Themes/tree/main/modules/Theme-Studio) to apply a desktop layout with **OS Look** or change colors and wallpaper with **Plus!**.

1. Start `rtd-theme-studio` in your GNOME session or run `rtd-theme-studio --terminal`. Review dependency prompts. Do not run the whole program as root.
2. Before experimenting, save a named look with `rtd-theme-studio save-look before-lab` or the saved-look controls. Record the current wallpaper and whether you use a GTK 4 override.
3. Browse **Looks** and choose one preview. Review the missing families and downloads before applying. A preview is an illustration, not a live capture of your desktop.

4. Use **Customize** to change one component at a time. Try icons without changing the Shell or GTK 4 CSS first. Reopen an application to inspect it. Sandboxed applications may keep their own styles.
5. Use **Library & Recovery** or `rtd-theme-studio undo` to reverse the last appearance change. Reapply the saved combination with `rtd-theme-studio apply-look before-lab`. If an operation was interrupted, use `rtd-theme-studio recover` before applying another look.
6. A rollback does not uninstall downloaded themes. Use `rtd-theme-studio list installed`, switch away from the family, then remove only an inactive managed family. A distribution reset is not the same as restoring your own preferences.

### Install a GNOME Shell extension

1. Check your Shell version with `gnome-shell --version`. Run `rtd-gnome-shell-extension-installer --search` with a search term. Review the publisher, requested functionality and compatible Shell version.
2. Choose a matching result. If you only want the files, review `--no-install` in the [extension guide](../modules/gnome-shell-extension-installer.mod/README.md). Do not skip prompts on the first attempt.
3. After installation, sign out and back in if required. Inspect `gnome-extensions list` and the Extensions application. Enable one extension at a time. If the panel misbehaves, disable that extension before changing unrelated settings.

[Theme Studio reference](https://github.com/vonschutter/RTD-Themes/blob/main/modules/Theme-Studio/README.md) · [GNOME tweaks reference](../modules/rtd-oem-tweaks.mod/README.md) · [Back to tasks](https://github.com/vonschutter/RTD-Core-Admin-Tools/blob/main/docs/USE_CASES.md)
