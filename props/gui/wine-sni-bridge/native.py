import os
from pathlib import Path
import subprocess

import dbus
import dbus.service
from gi.repository import GLib
from Xlib import Xatom

MENU = "com.canonical.dbusmenu"


class TrayMenu(dbus.service.Object):
    def __init__(self, bus, item):
        super().__init__(bus, "/Menu")
        self.item = item

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return {"Version": dbus.UInt32(3), "TextDirection": "ltr",
                "Status": "normal", "IconThemePath": dbus.Array([], signature="s")}

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="ss", out_signature="v")
    def Get(self, iface, prop):
        return self.GetAll(iface)[prop]

    @dbus.service.method(MENU, in_signature="iias", out_signature="u(ia{sv}av)")
    def GetLayout(self, parent, depth, names):
        rows = [
            dbus.Struct((i, dbus.Dictionary({"label": label}, signature="sv"), dbus.Array([], signature="v")),
                        signature="ia{sv}av", variant_level=1)
            for i, label in [(1, "開く"), (3, "トレイメニューを表示")]
        ]
        return 1, (0, {"children-display": "submenu"}, dbus.Array(rows, signature="v"))

    @dbus.service.method(MENU, in_signature="i", out_signature="b")
    def AboutToShow(self, ident):
        return False

    @dbus.service.method(MENU, in_signature="isvu")
    def Event(self, ident, event, data, timestamp):
        if event == "clicked":
            if ident == 1:
                self.item.Activate(0, 0)
            elif ident == 3:
                self.item.ContextMenu(0, 0)


def wine_click(window, button):
    # XWayland cannot deliver pointer input to an unmapped tray parent.
    if (window.get_wm_class() or ("", ""))[1] != "explorer.exe":
        return False
    pid = window.get_full_property(window.display.get_atom("_NET_WM_PID"), Xatom.CARDINAL)
    if not pid or len(pid.value) != 1:
        return False
    proc = Path("/proc") / str(pid.value[0])
    exe = (proc / "exe").resolve(strict=True)
    if not exe.is_relative_to("/nix/store") or exe.name not in ("wine", "wine64", "wine-preloader", "wine64-preloader"):
        return False
    root = Path("/nix/store") / exe.parts[3]
    loader = root / "bin" / exe.name.removesuffix("-preloader")
    if not loader.exists():
        return False
    prefix = next((v[11:] for v in (proc / "environ").read_bytes().split(b"\0")
                   if v.startswith(b"WINEPREFIX=")), None)
    env = os.environ.copy()
    if prefix:
        env["WINEPREFIX"] = os.fsdecode(prefix)
    env["WINEDEBUG"] = "-all"
    child = subprocess.Popen([loader, Path(__file__).with_name("click.exe"),
                              str(window.id), str(button)], env=env)
    def finished(pid, status):
        child.returncode = os.waitstatus_to_exitcode(status)
        if child.returncode:
            print("Wine tray click failed", child.returncode, flush=True)
    GLib.child_watch_add(GLib.PRIORITY_DEFAULT, child.pid, finished)
    return True
