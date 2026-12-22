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
  nixos.wsl.startMenuLaunchers(m) = true
}
write_doc_with_windows(m, u) <= { windows_vm_gui(m, u), use_ai_agents(m, u) }
