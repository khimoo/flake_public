connect_to_ss <= { unsafe("connect_to_ss.nixos.nix"), windows_vm_gui, network_manager, assume("nixos_system") }
windows_vm <= { unsafe("windows_vm.nixos.nix"), unsafe("windows_vm.user.nix"), windows_vm_images, assume("nixos_system"), assume("local_kvm") }
windows_vm_gui <= { unsafe("windows_vm_gui.home.nix"), windows_vm, gui }
windows_vm_images <= { unsafe("windows_vm_images.nixos.nix") }
write_doc_with_windows <= { windows_vm_gui, use_ai_agents }
