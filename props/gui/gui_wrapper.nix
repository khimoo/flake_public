{ lib, pkgs }:
{
  app,
  guiGpu,
  imeOnX11 ? false,
}:
let
  inherit (app) pkg;
  isChromium = app.chromium || app.wayland;
  paths = map (output: "${pkg.${output}}") pkg.meta.outputsToInstall;
  gpuArgs = lib.optionals (guiGpu != null) (
    if app.gpu == "compositor" then
      [
        "--unset"
        "DRI_PRIME"
      ]
    else
      [
        "--set"
        "DRI_PRIME"
        # ! は、Vulkan のアプリからほかの GPU を隠す。
        "${guiGpu.mainGpuId}!"
      ]
  );
  # Chromium は DRI_PRIME を見ずに、コンポジタと同じ GPU を選ぶ。
  renderNode = if app.gpu == "compositor" then guiGpu.compositorRenderNode else guiGpu.mainRenderNode;
  chromiumFlags =
    lib.optional app.wayland (
      if imeOnX11 then
        "--ozone-platform=x11"
      else
        "--enable-features=UseOzonePlatform --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3"
    )
    ++ lib.optional (guiGpu != null && isChromium) "--render-node-override=${renderNode}";
  chromiumArgs =
    lib.concatMap (flags: [
      "--add-flags"
      flags
    ]) chromiumFlags
    # Windows のスタートメニューから起動したアプリは、Home Manager の環境変数を受け取らない。
    ++ lib.optionals (app.wayland && imeOnX11) [
      "--set-default"
      "XMODIFIERS"
      "@im=fcitx"
    ];
in
pkgs.symlinkJoin {
  inherit (pkg) name;
  inherit paths;
  nativeBuildInputs = [ pkgs.makeWrapper ];
  meta = removeAttrs pkg.meta [ "outputsToInstall" ];
  postBuild =
    lib.optionalString (!isChromium) ''
      for path in "''${paths[@]}"; do
        leak=$(find -L "$path" \( -name v8_context_snapshot.bin -o -name chrome_crashpad_handler -o -name app.asar \) -print -quit)
        if [ -d "$path/bin" ]; then
          leak+=$(find -L "$path/bin" -type f -exec grep -lE '/electron|CHROME_WRAPPER|\.brave-wrapped' {} +) || true
        fi
        if [ -n "$leak" ]; then
          echo "gui_apps: ${pkg.name} contains a Chromium/Electron launcher; set chromium = true and bin = \"...\"" >&2
          echo "$leak" >&2
          exit 1
        fi
      done
    ''
    + ''
      for path in "''${paths[@]}"; do
        for program in "$path"/bin/*; do
          [[ -f $program && -x $program ]] || continue
          name=''${program##*/}
          if [ -L "$program" ]; then
            target=$(readlink "$program")
            [[ $target == /* ]] || target=$path/bin/$target
            target=$(realpath -ms "$target")
            if [[ ''${target%/*} == "$path/bin" && ''${target##*/} != .* ]]; then
              ln -sfn "''${target##*/}" "$out/bin/$name"
              continue
            fi
          fi
          args=(${lib.escapeShellArgs gpuArgs})
          if [ "$name" = ${lib.escapeShellArg (toString app.bin)} ]; then
            args+=(${lib.escapeShellArgs chromiumArgs})
          fi
          [ "''${#args[@]}" -gt 0 ] || continue
          rm "$out/bin/$name"
          makeWrapper "$program" "$out/bin/$name" --inherit-argv0 "''${args[@]}"
        done
        for file in "$out"/share/applications/*.desktop "$out"/share/dbus-1/services/*.service; do
          if [ -e "$file" ] && grep -qF "$path/" "$file"; then
            sed -i "s|$path/|$out/|g" "$file"
          fi
        done
      done
    ''
    + lib.optionalString (chromiumFlags != [ ]) ''
      if [ ! -f "$out/bin/${app.bin}" ] || [ -L "$out/bin/${app.bin}" ]; then
        echo "gui_apps: ${pkg.name} has no launcher bin/${app.bin}" >&2
        exit 1
      fi
    '';
}
