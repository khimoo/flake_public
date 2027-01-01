{ pkgs }:
let
  wine = import ./wine.nix { inherit pkgs; };
  japanese = import ../../gui/wine-ja.nix { inherit pkgs; };
  desktop = pkgs.makeDesktopItem {
    name = "musa";
    desktopName = "MUSA Studio";
    exec = "musa";
    icon = "audio-x-generic";
    categories = [
      "AudioVideo"
      "Audio"
      "Midi"
    ];
    startupWMClass = "musa studio.exe";
  };
  launcher = pkgs.writeShellApplication {
    name = "musa";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.diffutils
      pkgs.gnugrep
      pkgs.libnotify
    ];
    text = ''
      export WINEPREFIX="''${XDG_DATA_HOME:-$HOME/.local/share}/musa/prefix"
      export WINEDEBUG="''${WINEDEBUG:-fixme-all}"
      export WINEDLLOVERRIDES="winemenubuilder.exe=d"
      app="$WINEPREFIX/drive_c/Musa/musa-desktop/MUSA Studio.exe"
      if [[ ''${1:-} == --install ]]; then
        if [[ $# != 2 || ! -f $2 ]]; then
          echo 'usage: musa --install FILE.exe' >&2
          exit 2
        fi
        # The portable installer uses Electron and needs neither Mono nor Gecko.
        export WINEDLLOVERRIDES="winemenubuilder.exe,mscoree,mshtml=d"
        set -- "$(realpath -- "$2")"
      elif [[ -f "$app" ]]; then
        # fcitx5 の UseOnTheSpot（japanese_input.home.nix）に合わせると、MUSA の Electron は未確定の文字を入力欄に出せず、
        # Wine が別の小窓に出す。この prefix だけ、fcitx5 のポップアップに出す方式にする。
        if ! grep -qxF '"InputStyle"="overthespot"' "$WINEPREFIX/user.reg"; then
          ${japanese.run}/bin/wine-ja-run ${wine}/bin/wine reg add 'HKCU\Software\Wine\X11 Driver' \
            /v InputStyle /d overthespot /f </dev/null >>"$WINEPREFIX/musa.log" 2>&1 ||
            echo 'musa: could not set InputStyle, continuing' >&2
        fi
        cd "$(dirname "$app")"
        set -- 'C:\Musa\musa-desktop\MUSA Studio.exe' --disable-gpu "$@"
      else
        message='musa --install FILE.exe を実行し、Portable install で C:\Musa を選択してください。'
        echo "$message" >&2
        notify-send 'MUSA Studio' "$message" || true
        exit 1
      fi

      umask 077
      dll="$WINEPREFIX/drive_c/windows/system32/musacompat.dll"
      if ! cmp -s "${wine}/share/musacompat.dll" "$dll"; then
        install -Dm644 "${wine}/share/musacompat.dll" "$dll.new.$$"
        mv -f "$dll.new.$$" "$dll"
      fi
      # Electron cannot use the journal socket as a writable Node stream.
      exec ${japanese.run}/bin/wine-ja-run ${wine}/bin/wine "$@" </dev/null >>"$WINEPREFIX/musa.log" 2>&1
    '';
  };
in
pkgs.symlinkJoin {
  name = "musa";
  paths = [
    launcher
    desktop
  ];
}
