# Blender を Vulkan、HIP の GPU、起動中だけの GameMode で動かす。設計: docs/howtouse/blender.md
{
  lib,
  bash,
  blender,
  gamemode,
  replaceVars,
  symlinkJoin,
  util-linux,
}:
let
  launcher = replaceVars ./blender.sh {
    bash = lib.getExe bash;
    blender = lib.getExe' blender "blender";
    gamemoded = lib.getExe' gamemode "gamemoded";
    setpriv = lib.getExe' util-linux "setpriv";
    scripts = ./scripts;
  };
in
symlinkJoin {
  name = "blender-gpu-defaults-${blender.version}";
  paths = [ blender ];
  inherit (blender) meta;
  postBuild = ''
    rm "$out/bin/blender"
    install -m 755 ${launcher} "$out/bin/blender"

    desktop="$out/share/applications/blender.desktop"
    grep -qx 'Exec=blender %f' "$desktop"
    sed "s|^Exec=blender %f$|Exec=$out/bin/blender %f|" "$(readlink "$desktop")" > desktop.tmp
    rm "$desktop"
    cat desktop.tmp - > "$desktop" <<EOF
    Actions=opengl;

    [Desktop Action opengl]
    Name=Open with OpenGL
    Name[ja]=OpenGL で開く
    Exec=$out/bin/blender --gpu-backend opengl %f
    EOF
  '';
}
