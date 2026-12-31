{ pkgs, lib, ... }:
let
  gst = pkgs.gst_all_1;
  plugins = [
    gst.gstreamer.out
    pkgs.pipewire
    gst.gst-plugins-base
    gst.gst-plugins-good
    gst.gst-plugins-ugly
  ];
  python = pkgs.python3.withPackages (p: [
    p.dbus-python
    p.pygobject3
  ]);
  backend = pkgs.writeShellApplication {
    name = "capture-backend";
    runtimeInputs = with pkgs; [
      grim
      wl-clipboard
      libnotify
      satty
      pulseaudio
      xdg-user-dirs
    ];
    text = ''
      export GI_TYPELIB_PATH="${
        lib.makeSearchPath "lib/girepository-1.0" [
          gst.gstreamer.out
          pkgs.glib.out
        ]
      }"
      export GST_PLUGIN_SYSTEM_PATH_1_0="${lib.makeSearchPath "lib/gstreamer-1.0" plugins}"
      exec ${python}/bin/python ${./capture/backend.py} "$@"
    '';
  };
  capture = pkgs.writeShellApplication {
    name = "niri-capture";
    runtimeInputs = [
      pkgs.quickshell
      backend
    ];
    text = ''
      panel=${./capture}/shell.qml
      qs -p "$panel" ipc call capture toggle 2>/dev/null || exec qs -n -p "$panel"
    '';
  };
in
{
  home.packages = [ capture ];
  local.niri_config.niri_capture = [
    {
      binds = [ "Mod+S repeat=false { spawn \"niri-capture\"; }" ];
      layer_rules = [
        ''
          layer-rule {
              match namespace="^capture-status$"
              block-out-from "screencast" kind="hide"
          }''
      ];
    }
  ];
}
