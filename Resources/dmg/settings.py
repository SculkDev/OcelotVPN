# dmgbuild settings for the Ocelot disk image.
#
# dmgbuild writes the .DS_Store itself rather than asking Finder to, which is
# the only way to style an image reproducibly: Finder on recent macOS often
# writes nothing at all when driven by AppleScript, and it is unreachable from a
# CI runner with no login session.
#
# Invoked as: dmgbuild -s settings.py -D app=... -D background=... -D icon=...
import os.path

app = defines.get("app", "Ocelot.app")  # noqa: F821 — dmgbuild injects `defines`
app_name = os.path.basename(app)

# Matches Scripts/make-dmg-background.swift; the artwork and the icon positions
# have to agree or the arrow points at nothing.
WINDOW_WIDTH = 640
WINDOW_HEIGHT = 400

format = "UDZO"
compression_level = 9

files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {
    app_name: (160, 230),
    "Applications": (480, 230),
}

background = defines.get("background", "builtin-arrow")  # noqa: F821
badge_icon = defines.get("icon", None)  # noqa: F821

window_rect = ((200, 120), (WINDOW_WIDTH, WINDOW_HEIGHT))
default_view = "icon-view"
icon_size = 104
text_size = 13

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

# Nothing in the image should be hidden from the person installing it.
hide_extension = []
