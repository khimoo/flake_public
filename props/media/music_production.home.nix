{
  config,
  lib,
  pkgs,
  ...
}:
let
  # services.pipewire.jack.enable はセッション全体の LD_LIBRARY_PATH を書き換えるので、
  # JACK を使うアプリだけが PipeWire の libjack を読むように包む。
  jackApps = pkgs.symlinkJoin {
    name = "music-apps-pipewire-jack";
    paths = [
      (pkgs.callPackage ./jjazzlab { })
      pkgs.ardour
      pkgs.surge-xt
      pkgs.vital
      pkgs.helm
      pkgs.zynaddsubfx
      pkgs.odin2
      pkgs.dexed
      pkgs.geonkick
      pkgs.drumgizmo
      pkgs.x42-avldrums
      pkgs.synthv1
      pkgs.drumkv1
      pkgs.musescore
    ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for program in "$out"/bin/*; do
        wrapProgram "$program" --prefix LD_LIBRARY_PATH : ${pkgs.pipewire.jack}/lib
      done
    '';
  };
in
{
  home.packages = [
    pkgs.pipewire.jack
    pkgs.lilypond
  ];
  local.gui_apps.music_production = [
    {
      pkg = jackApps;
      gpu = "main";
    }
    {
      pkg = pkgs.qpwgraph;
      gpu = "main";
    }
    {
      pkg = pkgs.pavucontrol;
      gpu = "main";
    }
  ];
  home.file = lib.genAttrs [ ".lv2" ".vst3" ".clap" ".vst" ".lxvst" ] (link: {
    source = config.lib.file.mkOutOfStoreSymlink "/etc/profiles/per-user/${config.home.username}/lib/${lib.removePrefix "." link}";
  });
}
