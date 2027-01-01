#!/usr/bin/env python3
#
#::                                       A D M I N   T O O L
#::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::::::::::::::::::::::::::::::::::::// RTD OEM GNOME Tweaks GTK Frontend //::::::::::::::::::::::// Linux //:::::::::
#:: Author(s):    RTD
#:: Version:      1.15
#::
#:: Purpose:      Provide a GTK frontend for the RTD OEM GNOME Tweaks backend.
#::               Review pending changes and apply in the background without blocking GTK.
#::
#:: Value:        Makes the OEM tweak workflow easier to scan and operate than a
#::               terminal checklist while keeping the Bash backend as the source
#::               of truth for applying settings and reporting status.
#::
#:: Usage:        Run the frontend to open the graphical tweak manager.
#::               Select tweaks or profiles, then apply them through the interface.
#::
#:: Examples:
#::               rtd-oem-tweaks-gtk.py
#::               ./rtd-oem-tweaks-gtk.py
#:: Dependencies: Python 3, GTK 3 and the Bash backend. Interactive, no sudo.
#::               Review package prompts before making changes to this account.
#::
#::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

"""GTK 3 desktop frontend. Requires PyGObject and the adjacent rtd-oem-tweaks backend."""

from pathlib import Path
import os
import subprocess
import sys
import tempfile
import threading

try:
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import GLib, Gtk
except (ImportError, ValueError) as error:
    raise SystemExit(
        "RTD OEM Tweaks requires GTK 3 Python bindings (python3-gi): "
        f"{error}"
    )


APP_DIR = Path(__file__).resolve().parent
BACKEND = APP_DIR / "rtd-oem-tweaks"
PROFILE_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "rtd" / "oem-tweak-profiles"
ADVANCED_CATEGORIES = {"Advanced"}


# These commands perform a one-time action rather than setting a boolean.
ACTIONS = {"reset_theme", "reload_shell", "buttons_custom", "gtk4_custom"}


class Tweak:
    def __init__(self, tweak_id, category, status, title, description):
        """Record the backend used by the desktop picker."""
        self.id = tweak_id
        self.category = category
        self.status = status
        self.title = title
        self.description = description


def run_backend(*args):
    """Invoke the tweak command with the selected arguments."""
    return subprocess.run(
        [str(BACKEND), *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )


def safe_profile_name(name):
    """Normalize a profile name before passing it to the backend."""
    return "".join(char if char.isalnum() or char in "_.-" else "_" for char in name).strip("_")


class TweakWindow(Gtk.Window):
    def __init__(self):
        """Initialize the tweak catalog and pending selection."""
        GLib.set_prgname("rtd-oem-tweaks")
        super().__init__(title="RTD OEM Tweaks")
        self.set_default_size(1100, 720)
        Gtk.IconTheme.get_default().prepend_search_path(str(APP_DIR / "Media_files"))
        self.set_icon_name(GLib.get_prgname())
        self.set_position(Gtk.WindowPosition.CENTER)
        self.connect("destroy", Gtk.main_quit)

        self.tweaks = []
        self.rows = {}
        self.switches = {}
        self.category_buttons = {}
        self.selected_ids = set()
        self.profile_list = None
        self.search_text = ""

        self.load_css()
        self.add(self.build_window())
        self.busy = False
        self.connect("delete-event", lambda *_: self.busy)
        self.show_all()
        self.refresh_tweaks()

    def load_css(self):
        """Load styles for the preference editor."""
        css = b"""
        .header { padding: 14px 18px; background: linear-gradient(110deg, #12334c, #175664); }
        .app-title { color: white; font-size: 23px; font-weight: bold; }
        .app-subtitle { color: #dcf4ff; }
        .section-title { font-size: 18px; font-weight: bold; }
        .status-applied { color: @theme_selected_bg_color; font-weight: bold; }
        .status-pending, .muted { opacity: .76; }
        .change { background-color: alpha(@theme_selected_bg_color,.12); }
        .choice { font-weight: bold; }
        .sidebar button { border-radius: 8px; padding: 8px; }
        .tweak-list { border: 1px solid alpha(currentColor,.15); border-radius: 10px; }
        .tweak-list row { border-bottom: 1px solid alpha(currentColor,.08); }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            self.get_screen(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

    def build_window(self):
        """Build the main customization window."""
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.pack_start(self.build_header(), False, False, 0)

        body = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        self.body = body
        body.pack_start(self.build_sidebar(), False, False, 0)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        self.stack.set_transition_duration(180)
        self.stack.connect("notify::visible-child-name", self.highlight_category)
        body.pack_start(self.stack, True, True, 0)
        outer.pack_start(body, True, True, 0)

        outer.pack_end(self.build_footer(), False, False, 0)
        return outer

    def build_header(self):
        """Create the heading and search controls."""
        header = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        header.get_style_context().add_class("header")

        title = Gtk.Label(label="OEM Tweaks   ·   RunTime Data")
        title.set_halign(Gtk.Align.START)
        title.get_style_context().add_class("app-title")
        header.pack_start(title, False, False, 0)

        subtitle = Gtk.Label(
            label="Review changes across all categories before applying them to this account."
        )
        subtitle.set_halign(Gtk.Align.START)
        subtitle.set_line_wrap(True)
        subtitle.get_style_context().add_class("app-subtitle")
        header.pack_start(subtitle, False, False, 0)
        return header

    def build_sidebar(self):
        """Build category navigation."""
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.set_border_width(14)
        box.set_size_request(230, -1)

        label = Gtk.Label(label="Categories")
        label.set_halign(Gtk.Align.START)
        label.get_style_context().add_class("section-title")
        box.pack_start(label, False, False, 4)

        self.category_list = Gtk.ListBox()
        self.category_list.get_style_context().add_class("sidebar")
        self.category_list.set_selection_mode(Gtk.SelectionMode.NONE)

        search = Gtk.SearchEntry()
        search.set_placeholder_text("Search tweaks")
        search.connect("search-changed", self.on_search_changed)
        box.pack_start(search, False, False, 6)
        # Keep Apply Changes reachable even on a short VM console.
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.add(self.category_list)
        box.pack_start(scroll, True, True, 0)
        return box

    def build_footer(self):
        """Create the pending changes and action area."""
        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        footer.set_border_width(14)

        self.summary = Gtk.Label(label="Ready.")
        self.summary.set_halign(Gtk.Align.START)
        self.summary.set_line_wrap(True)
        self.summary.set_max_width_chars(42)
        footer.pack_start(self.summary, True, True, 0)

        self.refresh = Gtk.Button(label="Refresh")
        self.refresh.connect("clicked", lambda *_: self.refresh_tweaks())
        footer.pack_end(self.refresh, False, False, 0)
        self.discard = Gtk.Button(label="Discard edits")
        self.discard.connect("clicked", lambda *_: self.refresh_tweaks(False))
        footer.pack_end(self.discard, False, False, 0)
        self.apply = Gtk.Button(label="Review changes")
        self.apply.get_style_context().add_class("suggested-action")
        self.apply.connect("clicked", self.apply_changes)
        footer.pack_end(self.apply, False, False, 0)
        return footer

    def refresh_tweaks(self, preserve_desired=True, changes=()):
        """Request a fresh view of applied settings."""
        if self.busy:
            return
        self.busy = True
        self.body.set_sensitive(False)
        self.refresh.set_sensitive(False)
        self.apply.set_sensitive(False)
        self.discard.set_sensitive(False)
        self.summary.set_text("Reading desktop settings…")
        pending = {t.id: state for t, state in self.pending_changes()} if preserve_desired else {}

        def worker():
            """Read backend state outside the GTK event loop."""
            errors = []
            try:

                for index, (tweak, state) in enumerate(changes, 1):
                    GLib.idle_add(self.summary.set_text, f"{index}/{len(changes)}   ·   {tweak.title}")
                    result = run_backend("--set", tweak.id, state)
                    if result.returncode == 130:
                        errors.append("Cancelled. Remaining changes are still pending.")
                        break
                    if result.returncode:
                        detail = result.stderr.strip() or result.stdout.strip() or "Not applied"
                        errors.append(f"{tweak.title}: {detail[-300:]}")
                    else:
                        pending.pop(tweak.id, None)

                result = run_backend("--list-tweaks")
                rows = [line.split("\t", 4) for line in result.stdout.splitlines() if line.count("\t") == 4]
                if result.returncode or not rows or len({row[0] for row in rows}) != len(rows):
                    raise ValueError(result.stderr.strip() or "No valid tweak catalog returned.")
                tweaks = [Tweak(*row) for row in rows]
            except (OSError, ValueError) as error:
                errors.append(str(error))
                tweaks = None
            GLib.idle_add(self.finish_refresh, tweaks, pending, errors)

        threading.Thread(target=worker, daemon=True).start()

    def finish_refresh(self, tweaks, pending, errors):
        """Apply the refreshed catalog to the view."""
        self.busy = False
        self.refresh.set_sensitive(True)
        self.body.set_sensitive(True)
        if tweaks is not None:
            self.tweaks = tweaks
            self.selected_ids = {t.id for t in tweaks if pending.get(t.id, "on" if self.applied(t) else "off") == "on"}
            self.rebuild_pages()
        self.update_summary()
        if errors:
            self.show_error("Check desktop changes", "\n".join(errors))

    @staticmethod
    def applied(tweak):
        """Check the recorded state of a tweak."""
        return tweak.id not in ACTIONS and tweak.status == "Applied"

    def update_summary(self):
        """Update the pending selection count."""
        changes = {t.id: state for t, state in self.pending_changes()}
        self.summary.set_text(f"{len(changes)} pending   ·   {sum(self.applied(t) for t in self.tweaks)} active")
        self.apply.set_sensitive(bool(changes) and not self.busy)
        self.discard.set_sensitive(bool(changes) and not self.busy)

        for key, (row, label, original) in self.rows.items():
            state = changes.get(key)
            label.set_text(("Queued" if key in ACTIONS else "Enable" if state == "on" else "Reset") if state else original)
            context = row.get_style_context()
            (context.add_class if state else context.remove_class)("change")

    def rebuild_pages(self):
        """Rebuild category views from the catalog."""
        previous = self.stack.get_visible_child_name()
        self.rows.clear()
        self.switches.clear()
        self.category_buttons.clear()

        for child in self.category_list.get_children():
            self.category_list.remove(child)

        for child in self.stack.get_children():
            self.stack.remove(child)

        categories = []

        for tweak in self.tweaks:
            if not self.tweak_matches_search(tweak):
                continue
            if tweak.category not in categories:
                categories.append(tweak.category)

        categories = [category for category in categories if category not in ADVANCED_CATEGORIES] + [
            category for category in categories if category in ADVANCED_CATEGORIES
        ]

        for index, category in enumerate(categories):
            self.add_category_page(category)
            button = Gtk.Button(label=category)
            button.set_halign(Gtk.Align.FILL)
            button.connect("clicked", self.show_category, category)
            row = Gtk.ListBoxRow()
            row.add(button)
            self.category_list.add(row)
            self.category_buttons[category] = button
            if index == 0:
                self.stack.set_visible_child_name(category)

        if not categories:
            self.stack.add_named(Gtk.Label(label="No matching tweaks. Try another search."), "empty")
        self.add_profiles_page()
        profile_button = Gtk.Button(label="Profiles")
        profile_button.set_halign(Gtk.Align.FILL)
        profile_button.connect("clicked", self.show_category, "Profiles")
        row = Gtk.ListBoxRow()
        row.add(profile_button)
        self.category_list.add(row)
        self.category_buttons["Profiles"] = profile_button

        self.category_list.show_all()
        self.stack.show_all()
        if not categories:
            self.stack.set_visible_child_name("empty")
        elif previous in categories:
            self.stack.set_visible_child_name(previous)
        self.highlight_category()
        self.update_summary()

    def highlight_category(self, *_):
        """Mark the current category in the sidebar."""

        for name, button in self.category_buttons.items():
            context = button.get_style_context()
            if name == self.stack.get_visible_child_name():
                context.add_class("suggested-action")
            else:
                context.remove_class("suggested-action")

    def add_category_page(self, category):
        """Populate a category with tweak switches."""
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        page.set_border_width(22)

        title = Gtk.Label(label=category)
        title.set_halign(Gtk.Align.START)
        title.get_style_context().add_class("section-title")
        page.pack_start(title, False, False, 0)

        description = Gtk.Label(label=self.category_description(category))
        description.set_halign(Gtk.Align.START)
        description.set_line_wrap(True)
        description.get_style_context().add_class("muted")
        page.pack_start(description, False, False, 0)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        listbox = Gtk.ListBox()
        listbox.get_style_context().add_class("tweak-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        scroll.add(listbox)
        page.pack_start(scroll, True, True, 0)

        for tweak in [item for item in self.tweaks if item.category == category]:
            if not self.tweak_matches_search(tweak):
                continue
            row = self.build_tweak_row(tweak, tweak.id in self.selected_ids)
            listbox.add(row)

        self.stack.add_named(page, category)

    def on_search_changed(self, entry):
        """Refilter the list when search text changes."""
        self.search_text = entry.get_text().strip().casefold()
        self.rebuild_pages()

    def tweak_matches_search(self, tweak):
        """Match a preference against the search query."""
        if not self.search_text:
            return True
        haystack = " ".join(
            (tweak.id, tweak.category, tweak.title, tweak.description, tweak.status)
        ).casefold()
        return self.search_text in haystack

    def category_description(self, category):
        """Provide explanatory text for a category."""
        descriptions = {
            "Usability": "Small changes that make GNOME easier to operate day to day.",
            "Files": "File manager and file chooser behavior.",
            "Overview": "Application overview organization and app categories.",
            "Extensions": "Baseline GNOME Shell extension choices.",
            "Power": "Laptop and workstation power behavior.",
            "Panel": "Top bar, clock, battery, and panel defaults.",
            "Fonts": "Text rendering and smoothing.",
            "Terminal": "Choose a greeting and prompt independently. Open a new terminal to see changes.",
            "Dock": "Dock positioning, indicators, and behavior.",
            "Startup": "Login sound behavior.",
            "Advanced": "Special-purpose maintenance and custom values.",
        }
        return descriptions.get(category, "Desktop tweak options.")

    def build_tweak_row(self, tweak, active):
        """Build a labeled switch for one preference."""
        row = Gtk.ListBoxRow()
        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        box.set_border_width(12)

        switch = Gtk.Switch()
        switch.set_valign(Gtk.Align.CENTER)
        switch.set_active(active)
        switch.connect("notify::active", self.on_tweak_switch_changed, tweak.id)
        self.switches[tweak.id] = switch
        box.pack_start(switch, False, False, 0)

        copy = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        title = Gtk.Label(label=tweak.title)
        title.get_style_context().add_class("choice")
        title.set_halign(Gtk.Align.START)
        title.set_line_wrap(True)
        copy.pack_start(title, False, False, 0)

        description = Gtk.Label(label=tweak.description)
        description.set_halign(Gtk.Align.START)
        description.set_line_wrap(True)
        description.get_style_context().add_class("muted")
        copy.pack_start(description, False, False, 0)
        box.pack_start(copy, True, True, 0)

        status = Gtk.Label(label=tweak.status)
        status.set_valign(Gtk.Align.CENTER)
        status.get_style_context().add_class(
            "status-applied" if tweak.status == "Applied" else "status-pending"
        )
        box.pack_end(status, False, False, 0)

        self.rows[tweak.id] = (row, status, "Run once" if tweak.id in ACTIONS else tweak.status)
        row.add(box)
        return row

    def add_profiles_page(self):
        """Add saved profile management controls."""
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        page.set_border_width(22)

        title = Gtk.Label(label="Profiles")
        title.set_halign(Gtk.Align.START)
        title.get_style_context().add_class("section-title")
        page.pack_start(title, False, False, 0)

        copy = Gtk.Label(
            label=(
                "Loading adds these tweaks without resetting other settings. Profiles are stored "
                f"in {PROFILE_DIR}."
            )
        )
        copy.set_halign(Gtk.Align.START)
        copy.set_line_wrap(True)
        copy.get_style_context().add_class("muted")
        page.pack_start(copy, False, False, 0)

        self.profile_list = Gtk.ListBox()
        self.profile_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.add(self.profile_list)
        page.pack_start(scroll, True, True, 0)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        save = Gtk.Button(label="Save Enabled as Profile")
        save.connect("clicked", self.save_profile)
        actions.pack_start(save, False, False, 0)
        load = Gtk.Button(label="Load Profile")
        load.connect("clicked", self.load_profile)
        actions.pack_start(load, False, False, 0)
        apply = Gtk.Button(label="Apply Profile")
        apply.connect("clicked", self.apply_profile)
        actions.pack_start(apply, False, False, 0)
        delete = Gtk.Button(label="Delete Profile")
        delete.connect("clicked", self.delete_profile)
        actions.pack_start(delete, False, False, 0)
        page.pack_start(actions, False, False, 0)

        self.stack.add_named(page, "Profiles")
        self.refresh_profiles()

    def refresh_profiles(self):
        """Reload available profile names."""
        if self.profile_list is None:
            return

        for child in self.profile_list.get_children():
            self.profile_list.remove(child)

        try:
            profiles = [(p.stem, str(p)) for p in sorted(PROFILE_DIR.glob("*.profile"))
                        if not p.is_symlink() and p.is_file()]
        except OSError as error:
            self.show_error("Cannot list profiles", str(error))
            return

        if not profiles:
            row = Gtk.ListBoxRow()
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            box.set_border_width(12)
            label = Gtk.Label(label="No profiles saved yet.")
            label.set_halign(Gtk.Align.START)
            box.pack_start(label, False, False, 0)
            row.add(box)
            row.profile_name = None
            self.profile_list.add(row)
        else:

            for name, path in profiles:
                row = Gtk.ListBoxRow()
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
                box.set_border_width(12)
                label = Gtk.Label(label=name)
                label.set_halign(Gtk.Align.START)
                detail = Gtk.Label(label=path)
                detail.set_halign(Gtk.Align.START)
                detail.get_style_context().add_class("muted")
                box.pack_start(label, False, False, 0)
                box.pack_start(detail, False, False, 0)
                row.add(box)
                row.profile_name = name
                self.profile_list.add(row)

        self.profile_list.show_all()

    def selected_profile(self):
        """Read the current profile selection."""
        row = self.profile_list.get_selected_row() if self.profile_list else None
        return getattr(row, "profile_name", None)

    def selected_tweak_ids(self):
        """Collect identifiers for enabled switches."""
        return [tweak.id for tweak in self.tweaks if tweak.id in self.selected_ids]

    def on_tweak_switch_changed(self, switch, _param, tweak_id):
        """Update pending changes after a switch is toggled."""
        if switch.get_active():
            self.selected_ids.add(tweak_id)
        else:
            self.selected_ids.discard(tweak_id)
        self.update_summary()

    def show_category(self, _button, category):
        """Navigate to the requested preference category."""
        self.stack.set_visible_child_name(category)

    def pending_changes(self):
        """Compare desired switch states with applied settings."""
        changes = []

        for tweak in self.tweaks:
            desired = tweak.id in self.selected_ids
            applied = self.applied(tweak)
            if desired != applied:
                changes.append((tweak, "on" if desired else "off"))

        return changes

    def apply_changes(self, _button):
        """Submit confirmed preference changes to the backend."""
        changes = self.pending_changes()
        if not changes:
            self.show_info("No changes", "All toggles already match the current tweak status.")
            return
        lines = [("Run" if t.id in ACTIONS else "Enable" if state == "on" else "Reset") + " · " + t.title
                 for t, state in changes]
        if self.confirm("Apply these changes?", "\n".join(lines), "Apply"):
            self.refresh_tweaks(changes=changes)

    def confirm(self, title, detail, action):
        """Request confirmation for the selected operation."""
        dialog = Gtk.Dialog(title=title, transient_for=self, modal=True)
        dialog.add_button("Cancel", Gtk.ResponseType.CANCEL)
        dialog.add_button(action, Gtk.ResponseType.OK)
        scroll = Gtk.ScrolledWindow(min_content_width=400, max_content_height=360, propagate_natural_height=True)
        scroll.add(Gtk.Label(label=detail, xalign=0, margin=18, selectable=True))
        dialog.get_content_area().add(scroll)
        dialog.show_all()
        accepted = dialog.run() == Gtk.ResponseType.OK
        dialog.destroy()
        return accepted

    def save_profile(self, _button):
        """Save the current choices under a profile name."""
        selected = self.selected_tweak_ids()
        if not selected:
            self.show_info("Nothing enabled", "Turn on one or more toggles before saving a profile.")
            return
        dialog = Gtk.Dialog(title="Save Profile", transient_for=self, modal=True)
        dialog.add_button("Cancel", Gtk.ResponseType.CANCEL)
        dialog.add_button("Save", Gtk.ResponseType.OK)
        box = dialog.get_content_area()
        box.set_border_width(14)
        entry = Gtk.Entry()
        entry.set_text("workstation-default")
        box.pack_start(Gtk.Label(label="Profile name"), False, False, 4)
        box.pack_start(entry, False, False, 4)
        dialog.show_all()
        response = dialog.run()
        name = safe_profile_name(entry.get_text())
        dialog.destroy()
        if response != Gtk.ResponseType.OK:
            return
        if not name:
            self.show_error("Invalid profile name", "Profile name cannot be empty.")
            return
        profile_file = PROFILE_DIR / f"{name}.profile"
        if profile_file.exists() and not self.confirm("Replace saved profile?", name, "Replace"):
            return
        try:
            PROFILE_DIR.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=PROFILE_DIR) as tmp:
                stage = Path(tmp) / "selection"
                stage.write_text(f"# RTD OEM Tweaks profile\n# name={name}\n" + "\n".join(selected) + "\n", encoding="utf-8")
                stage.replace(profile_file)
        except OSError as error:
            self.show_error("Cannot save profile", str(error))
            return
        self.refresh_profiles()
        self.show_info("Profile saved", f"Saved {name} with {len(selected)} tweak(s).")

    def load_profile(self, _button):
        """Load a profile into the editor."""
        name = self.selected_profile()
        if not name:
            self.show_info("No profile selected", "Select a profile first.")
            return
        profile_file = PROFILE_DIR / f"{name}.profile"
        try:
            keys = [
                line.strip()
                for line in profile_file.read_text(encoding="utf-8").splitlines()
                if line.strip() and not line.startswith("#")
            ]
        except (OSError, UnicodeError) as error:
            self.show_error("Unable to load profile", str(error))
            return
        valid_ids = {tweak.id for tweak in self.tweaks}
        if not keys or set(keys) - valid_ids:
            self.show_error("Invalid profile", "No changes made. Check for empty or unknown tweak IDs.")
            return False
        # A profile is a list of enables, not a request to reset unrelated settings.
        self.selected_ids.update(keys)
        self.rebuild_pages()
        self.update_summary()
        return True

    def apply_profile(self, _button):
        """Apply a saved profile to the desktop."""
        if self.load_profile(_button):
            self.apply_changes(_button)

    def delete_profile(self, _button):
        """Remove the selected profile after confirmation."""
        name = self.selected_profile()
        if not name:
            self.show_info("No profile selected", "Select a profile first.")
            return
        profile_file = PROFILE_DIR / f"{name}.profile"
        try:
            if not self.confirm("Delete profile?", name, "Delete"):
                return
            profile_file.unlink()
        except OSError as error:
            self.show_error("Unable to delete profile", str(error))
            return
        self.refresh_profiles()
        self.summary.set_text(f"Deleted profile {name}.")

    def show_info(self, title, message):
        """Show an informational dialog."""
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=Gtk.MessageType.INFO,
            buttons=Gtk.ButtonsType.OK,
            text=title,
        )
        dialog.format_secondary_text(message)
        dialog.run()
        dialog.destroy()

    def show_error(self, title, message):
        """Show backend failure details."""
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=Gtk.MessageType.ERROR,
            buttons=Gtk.ButtonsType.OK,
            text=title,
        )
        dialog.format_secondary_text(message or "No details were provided.")
        dialog.run()
        dialog.destroy()


def main():
    """Start the GTK tweak manager."""
    if not BACKEND.exists():
        print(f"Backend not found: {BACKEND}", file=sys.stderr)
        return 1
    app = TweakWindow()
    Gtk.main()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
