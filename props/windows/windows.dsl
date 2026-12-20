connect_to_ss <= {
  @system.unsafe ```nix
    import ./connect_to_ss.nixos.nix
  ```,
  windows_vm_gui, network_manager
}
windows_vm <= {
  @system.unsafe ```nix
    import ./windows_vm.nixos.nix
  ```,
  "libvirtd" in @account.extraGroups,
  windows_vm_images
}
windows_vm_gui <= {
  @hm.unsafe ```nix
    import ./windows_vm_gui.home.nix
  ```,
  windows_vm, gui
}
windows_vm_images <= {
  @system.unsafe ```nix
    import ./windows_vm_images.nixos.nix
  ```
}
windows_start_menu <= {
  @system.wsl.startMenuLaunchers = true
}
write_doc_with_windows <= { windows_vm_gui, use_ai_agents }
