{ pkgs }:
{
  home =
    { windows_vm }:
    if windows_vm.domain == null then
      builtins.throw "windows_vm_gui: set windows_vm_domain in the host file"
    else
      let
        timeout = windows_vm.boot_timeout;
      in
      if !builtins.isInt timeout || timeout <= 0 then
        builtins.throw "windows_vm: boot timeout must be positive"
      else
        let
          launcher = pkgs.writeShellApplication {
            name = "windows-vm";
            runtimeInputs = [
              pkgs.coreutils
              (pkgs.callPackage ../../packages/freerdp-grab-once { })
              pkgs.libnotify
              pkgs.libsecret
              pkgs.libvirt
              pkgs.util-linux
              pkgs.virt-manager
            ];
            runtimeEnv = {
              WINDOWS_VM_DOMAIN = windows_vm.domain;
              WINDOWS_VM_BOOT_TIMEOUT = toString timeout;
              # SDL3 はコンポジタが fifo-v1 等を出さないと XWayland (xwayland-satellite) 側を選び、
              # Wayland の keyboard-shortcuts-inhibit が Niri へ届かないため Wayland を優先する。
              SDL_VIDEO_DRIVER = "wayland,x11";
            };
            text = (builtins.readFile ../../modules/home-manager/windows-vm.sh);
          };
          executable = "${launcher}/bin/windows-vm";
        in
        {
          home.packages = [ launcher ];
          # AltGr では SDL が KMOD_RALT ではなく KMOD_MODE を立てる（docs/architecture/windows-vm.md）。
          xdg.configFile."freerdp/sdl-freerdp.json".text = builtins.toJSON {
            SDL_KeyModMask = [ "KMOD_MODE" ];
            SDL_Grab = "SDL_SCANCODE_RALT";
          };
          xdg.desktopEntries.windows-vm = {
            name = "Windows";
            comment = "VM の Windows を起動して FreeRDP で接続する";
            exec = "${executable} connect";
            icon = "computer";
            terminal = false;
            categories = [ "System" ];
            actions = {
              shutdown = {
                name = "シャットダウン";
                exec = "${executable} shutdown";
              };
              console = {
                name = "SPICE で開く";
                exec = "${executable} console";
              };
            };
          };
        };
}
