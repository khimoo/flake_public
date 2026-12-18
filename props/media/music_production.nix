{
  config,
  lib,
  pkgs,
  inputs,
}:
let
  # services.pipewire.jack.enable はセッション全体の LD_LIBRARY_PATH を書き換えるので、
  # JACK を使うアプリだけが PipeWire の libjack を読むように包む。
  jackApps = pkgs.symlinkJoin {
    name = "music-apps-pipewire-jack";
    paths = [
      (pkgs.callPackage ../../packages/jjazzlab { })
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
  nixos =
    { }:
    {
      imports = [ inputs.musnix.nixosModules.musnix ];
      services.pipewire.extraConfig.pipewire."92-low-latency" = {
        "context.properties" = {
          "default.clock.rate" = 48000;
          "default.clock.quantum" = 128;
          "default.clock.min-quantum" = 32;
          "default.clock.max-quantum" = 2048;
        };
      };
    };
  user_nixos =
    { user }:
    {
      users.users.${user.name}.extraGroups = [ "audio" ];
    };
  home =
    { user }:
    {
      home.packages = [
        jackApps
        pkgs.pipewire.jack
        pkgs.lilypond
        pkgs.qpwgraph
        pkgs.pavucontrol
      ];
      home.file = lib.genAttrs [ ".lv2" ".vst3" ".clap" ".vst" ".lxvst" ] (link: {
        source = config.lib.file.mkOutOfStoreSymlink "/etc/profiles/per-user/${user.name}/lib/${lib.removePrefix "." link}";
      });
    };
}
