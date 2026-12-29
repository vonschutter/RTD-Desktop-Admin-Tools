# RTD OEM Tweaks

`rtd-oem-tweaks` is a polished GTK tool for GNOME desktops. It presents
individual GNOME tweaks as stateful toggle rows, shows live applied/not-applied
state, can apply or reset supported tweaks from those toggles, and can save reusable tweak profiles under
`~/.config/rtd/oem-tweak-profiles/`.

It exposes useful GNOME tweak functions from `core/_rtd_library`, including:

- Individual usability and desktop settings such as mouse acceleration, window
  buttons, workspace behavior, clock details, battery percentage, hot corners,
  sleep behavior, and Tracker battery behavior.
- Nautilus and Overview application category tuning (`configure_nautilus`, `organize_overlay_menu`)
- Extension and panel/dock tuning (`set_basic_extensions_enabled`, `configure_dash_to_dock`, `configure_dash_to_panel`)
- Terminal and Tilix preferences (`set_tilix_ui_tweaks_for_user`, `_apply_terminal_preferences`)
- An optional greeting and a separate RTD prompt and terminal theme
- Theme maintenance helpers (`_reset_ui_theme_settings`, `_reload_shell_theme`, `ensure_window_buttons_visible`, `_apply_gtk4_theme`)
- Startup sound control (`set_startup_sound`)

Full visual style presets such as Windows, macOS, Corporate Crisp, and Moca are
intentionally handled by the separate theme tooling, not this tweak tool.

## Screenshot

<img src="Media_files/Screenshot.png" alt="RTD OEM Tweaks GTK interface showing stateful GNOME tweak toggles" width="100%" />

## Usage

Run the graphical interface:

```bash
rtd-oem-tweaks
```

The launcher opens the Python GTK interface when the GTK bindings are available.
If they are not available, it falls back to a Zenity checklist where checked
rows are enabled and unchecked applied rows are reset.

Print live tweak status:

```bash
rtd-oem-tweaks --status
```

Force the fallback checklist:

```bash
rtd-oem-tweaks --zenity
```

Apply selected tweaks from the command line:

```bash
rtd-oem-tweaks --apply app_folders battery_percent clock_details
```

## Terminal greeting and theme

Open **Terminal**, switch on either or both options, then choose **Apply Changes**. Open a new terminal to see the result. Run as your normal GNOME user, not with sudo.

![Terminal controls in OEM Tweaks](Media_files/Terminal.png)

- **Show a message of the day (MOTD)** displays the system message from `/etc/motd` if present, plus a random RTD quote before the first interactive Bash or Zsh prompt. It does not change your prompt, the system MOTD, SSH server settings or other accounts. Nested shells, scripts and accounts with `~/.hushlogin` stay quiet. Customize the quotes in `~/.config/rtd/kens_quotes.txt` (or your XDG configuration directory), one per line.
- **Use the RTD prompt and terminal theme** asks [Theme Studio](https://github.com/vonschutter/RTD-Themes/tree/main/modules/Theme-Studio#terminal) to apply GNOME Dark and Starship **Titus Rounded**. On a supported native profile it also selects DroidSansM Nerd Font at 10 pt. Other terminals use shell colors; select a Nerd Font in the terminal if needed. If Studio is missing, review the offer to install it through Setup. System changes require administrator authorization; the appearance belongs to this account.

The switches are independent. Turning the greeting off removes the managed block, not your quote file. Turning the theme off restores its previous settings if you haven't since changed the preset or applied a different terminal look. If a startup file is a symlink or a managed block is malformed, inspect it before trying again.

```bash
# Enable both, or set just one switch using on or off
rtd-oem-tweaks --apply motd terminal_theme
rtd-oem-tweaks --set motd off
rtd-oem-tweaks --set terminal_theme off
```

## Profiles

Use the `Profiles` page in the GTK interface, or the `SAVE PROFILE`,
`LOAD PROFILE`, and `DELETE PROFILE` buttons in the fallback checklist.
Profiles are simple text files stored in:

```text
~/.config/rtd/oem-tweak-profiles/
```

Each profile contains one enabled tweak ID per line, making it easy to inspect
or copy profiles between systems. Loading a profile adds its choices without resetting unrelated settings. Unknown or empty profiles are rejected before any changes. In GTK, search across categories, review all pending enables, resets and one-time actions, then apply. Refresh keeps edits; Discard edits reloads the desktop state.

## Notes

- Must be run as the regular desktop user (not `root`) so `gsettings` updates the correct GNOME profile.
- Use elevated privileges only for separate package installation actions, such as installing missing GTK or Zenity dependencies.
- Requires a GNOME Shell based session, such as GNOME, Ubuntu GNOME, or Pop sessions that expose GNOME Shell.
- KDE Plasma, XFCE, Cinnamon, MATE, COSMIC, and other non-GNOME desktops are not supported because this tool applies GNOME `gsettings`, Nautilus, GNOME Shell extension, and GNOME interface settings.
- Uses Python GTK for the polished interface and `zenity` for fallback.
- Some advanced items prompt for extra input (for example custom GTK4 theme values or startup sound file).
