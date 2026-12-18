connect_to_ss <= { unsafe("connect_to_ss.nix"), windows_vm_gui, network_manager }
windows_vm <= { unsafe("windows_vm.nix"), windows_vm_images }
windows_vm_gui <= { unsafe("windows_vm_gui.nix"), windows_vm, gui }
windows_vm_images <= { unsafe("windows_vm_images.nix") }
write_doc_with_windows <= { windows_vm_gui, use_ai_agents }
