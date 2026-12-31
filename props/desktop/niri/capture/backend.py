import json
import os
import signal
import subprocess as sp
import sys
import time
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory


def output(*args):
    return sp.check_output(args, text=True).strip()


def notify(title, body):
    sp.run(["notify-send", "-a", "画面キャプチャ", title, str(body)], check=False)


def destination(video):
    directory = output("xdg-user-dir", "VIDEOS" if video else "PICTURES")
    folder = Path(directory) / ("Screencasts" if video else "Screenshots")
    folder.mkdir(parents=True, exist_ok=True)
    suffix = ".mkv" if video else ".png"
    return folder / (datetime.now().strftime("%Y-%m-%d_%H-%M-%S_%f") + suffix)


def screenshot(mode, monitor, area, window):
    with TemporaryDirectory(dir=os.environ["XDG_RUNTIME_DIR"]) as tmp:
        image = Path(tmp) / "capture.png"
        if window != "-":
            sp.run(
                [
                    "niri",
                    "msg",
                    "action",
                    "screenshot-window",
                    "--id",
                    window,
                    "--path",
                    image,
                ],
                check=True,
            )
            # Niri acknowledges the request before its PNG writer finishes.
            for _ in range(200):
                if image.exists() and image.read_bytes().endswith(b"IEND\xaeB`\x82"):
                    break
                time.sleep(0.025)
            else:
                raise RuntimeError("ウィンドウを保存できませんでした")
        else:
            target = ["-o", monitor] if area == "full" else ["-g", area]
            sp.run(["grim", *target, image], check=True)

        if mode == "edit":
            sp.run(
                [
                    "satty",
                    "-f",
                    image,
                    "-o",
                    destination(False),
                    "--actions-on-enter",
                    "save-to-file,save-to-clipboard,exit",
                ],
                check=True,
            )
        else:
            path = destination(False)
            data = image.read_bytes()
            path.write_bytes(data)
            sp.run(["wl-copy", "--type", "image/png"], input=data, check=True)
            notify("画像をコピーしました", path)


def crop(monitor, area):
    if area == "full":
        return ""
    screen = json.loads(output("niri", "msg", "-j", "outputs"))[monitor]["logical"]
    pos, size = area.split()
    x, y = map(int, pos.split(","))
    w, h = map(int, size.split("x"))
    left, top = x - screen["x"], y - screen["y"]
    right, bottom = screen["width"] - left - w, screen["height"] - top - h
    if min(left, top, right, bottom) < 0:
        raise RuntimeError("録画範囲が画面の外にあります")
    l, t, r, b = [round(v * screen["scale"]) for v in (left, top, right, bottom)]
    return f"videocrop left={l} top={t} right={r} bottom={b} ! "


def record(monitor, area, window, audio):
    import dbus
    import gi
    from dbus.mainloop.glib import DBusGMainLoop

    gi.require_version("Gst", "1.0")
    from gi.repository import GLib, GLibUnix, Gst

    Gst.init(None)
    bus = dbus.SessionBus(mainloop=DBusGMainLoop())
    service = "org.gnome.Mutter.ScreenCast"

    def interface(path, suffix):
        return dbus.Interface(bus.get_object(service, path), service + suffix)

    cast = interface("/org/gnome/Mutter/ScreenCast", "")
    session = interface(cast.CreateSession({}), ".Session")
    loop = GLib.MainLoop()
    nodes = []

    def ready(node):
        nodes.append(int(node))
        loop.quit()

    try:
        options = {"cursor-mode": dbus.UInt32(1)}
        if window == "-":
            stream = session.RecordMonitor(monitor, options)
            clip = crop(monitor, area)
        else:
            options["window-id"] = dbus.UInt64(window)
            stream = session.RecordWindow(options)
            clip = ""
        interface(stream, ".Stream").connect_to_signal("PipeWireStreamAdded", ready)
        closed = session.connect_to_signal("Closed", loop.quit)
        session.Start()
        timeout = GLib.timeout_add_seconds(8, loop.quit)
        loop.run()
        if not nodes:
            raise RuntimeError("Niri から録画映像を取得できませんでした")
        closed.remove()
        GLib.source_remove(timeout)
        path = destination(True)
        pipeline = Gst.parse_launch(
            f"pipewiresrc path={nodes[0]} keepalive-time=100 resend-last=true do-timestamp=true ! video/x-raw ! {clip}"
            "videoconvert ! videorate ! video/x-raw,framerate=30/1 ! "
            "x264enc speed-preset=veryfast tune=zerolatency ! identity name=frames ! queue ! "
            "matroskamux name=mux ! filesink name=file " + sound(audio)
        )
        pipeline.get_by_name("file").set_property("location", str(path))
        if audio in ("both", "system"):
            pipeline.get_by_name("desktop").set_property(
                "device", output("pactl", "get-default-sink") + ".monitor"
            )
        errors = []

        def message(bus, msg):
            if msg.type == Gst.MessageType.STATE_CHANGED and msg.src == pipeline:
                if msg.parse_state_changed()[1] == Gst.State.PLAYING:
                    print("recording", flush=True)
            elif msg.type == Gst.MessageType.ERROR:
                errors.append(msg.parse_error()[0])
                loop.quit()
            elif msg.type == Gst.MessageType.EOS:
                loop.quit()

        def timed_out():
            errors.append(RuntimeError("録画の終了処理が完了しませんでした"))
            loop.quit()

        def stop():
            pipeline.send_event(Gst.Event.new_eos())
            GLib.timeout_add_seconds(5, timed_out)
            return False

        events = pipeline.get_bus()
        events.add_signal_watch()
        events.connect("message", message)
        session.connect_to_signal("Closed", stop)
        for sig in (signal.SIGINT, signal.SIGTERM):
            GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, stop)
        try:
            pipeline.set_state(Gst.State.PLAYING)
            loop.run()
            stats = pipeline.get_by_name("frames").get_property("stats")
            frames = stats.get_value("num-buffers")
        finally:
            pipeline.set_state(Gst.State.NULL)
        if not frames:
            path.unlink(missing_ok=True)
            raise errors[0] if errors else RuntimeError("映像を取得できませんでした")
        if errors:
            raise errors[0]
        notify("録画を保存しました", path)
    finally:
        try:
            session.Stop()
        except dbus.DBusException:
            pass


def sound(audio):
    if audio == "none":
        return ""
    sources = {"system": ["desktop"], "mic": ["mic"], "both": ["desktop", "mic"]}
    return "audiomixer name=mix ! audioconvert ! opusenc ! queue ! mux. " + "".join(
        f"pulsesrc name={name} ! queue ! audioconvert ! audioresample ! mix. "
        for name in sources[audio]
    )


if __name__ == "__main__":
    os.umask(0o077)
    mode, monitor, area, window, audio = sys.argv[1:]
    try:
        if mode == "video":
            record(monitor, area, window, audio)
        else:
            screenshot(mode, monitor, area, window)
    except Exception as exc:
        notify("キャプチャに失敗しました", str(exc))
        raise
