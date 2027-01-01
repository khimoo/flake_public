connect_to_ss(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./connect_to_ss.nixos.nix
  ```,
  windows_vm_gui(m, u), network_manager(m)
}
windows_vm(m, u) <= {
  nixos.unsafe(m) ```nix
    import ./windows_vm.nixos.nix
  ```,
  "libvirtd" in account.extraGroups(m, u),
  windows_vm_images(m)
}
windows_vm_gui(m, u) <= {
  home.unsafe(m, u, windows_vm_domain(m)) ```nix
    import ./windows_vm_gui.home.nix
  ```,
  windows_vm(m, u), gui(m, u)
}
windows_vm_images(m) <= {
  nixos.unsafe(m, data_device(m), windows_vm_images_subvolume(m)) ```nix
    import ./windows_vm_images.nixos.nix
  ```
}
windows_start_menu(m) <= {
  nixos.wsl.startMenuLaunchers(m) = true,
  # NixOS-WSL の copy-launchers は /etc/profiles から写すのに、/etc を更新する etc を待たない。待たせないと、
  # 足したアプリが、次の switch か WSL の再起動までスタートメニューに出ない。
  "etc" in nixos.system.activationScripts.copy-launchers.deps(m)
}
write_doc_with_windows(m, u) <= { windows_vm_gui(m, u), use_ai_agents(m, u) }
