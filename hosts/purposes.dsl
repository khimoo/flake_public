# 環境全体の事実と利用目的の選択。
# 単一母艦を持つ自分用サービスの所在はここに 1 度だけ書き、利用側の規則はここから引く。

service_host(builds) = nixos-desktop
service_user(builds) = pomu

service_host(workspace) = nixos-desktop
service_user(workspace) = pomu

service_host(remote_desktop) = nixos-desktop
service_user(remote_desktop) = pomu

reading_node(nixos-desktop, pomu) = "desktop"
reading_node(nixos-spin713, pomu) = "spin713"
reading_repository(pomu) = "rclone:gdrive:Memex-v1"

service_host(alook) = nixos-desktop
service_user(alook) = pomu

service_host(aiboard) = nixos-oci
service_user(aiboard) = pomu

service_host(hermes) = nixos-oci
service_user(hermes) = pomu

service_host(local_llm) = nixos-desktop
service_user(local_llm) = pomu

service_host(xsaved) = nixos-oci
service_user(xsaved) = pomu

service_host(outbound_proxy) = nixos-oci
service_user(outbound_proxy) = pomu

xsaved_database(nixos-oci, pomu) = "xsaved"
xsaved_web_port(nixos-oci, pomu) = 8765
xsaved_ml_extra(nixos-oci, pomu) = "ml-cpu"
xsaved_backup_repository(nixos-oci, pomu) = "rclone:gdrive-xsaved:xsaved-oci-backup"
xsaved_cookies_from_browser(nixos-desktop, pomu) = "firefox:/home/pomu/.config/zen/default"
xsaved_data_subvolume(nixos-desktop, pomu) = "@xsaved"
xsaved_hsa_override(nixos-desktop, pomu) = "10.3.0"
xsaved_ml_extra(nixos-desktop, pomu) = "ml"
xsaved_check_mount(nixos-desktop, pomu) = true

# 複数ホストで共有する上位の目的。

base_nixos(m) <= {
  # nixpkgs.hostPlatform そのものは属性集合に展開され、文字列の要求と一致しない。
  nixos.nixpkgs.hostPlatform.system(m) = architecture(m)
  japanese_environment(m)
  maintain_nix_store(m)
  low_priority_nix(m)
  sudo_ssh_agent(m)
  home_manager_cli(m)
  allow_unfree(m)
}

admin_user(m, u) <= {
  system_administration(m, u)
  passwordless_rebuild(m, u)
  network_manager_access(m, u)
  etc_nixos_link(m, u)
}

personal_workstation_user(m, u) <= {
  personal_desktop(m, u)
  grow_notes(m, u)
  read_materials(m, u)
  follow_communities(m, u)
  programming(m, u)
  gui_editing(m, u)
  kitty_scrollback(m, u)
  draw(m, u)
  media(m, u)
  practice_piano(m, u)
  communicate(m, u)
  restore_desktop_session(m, u)
  use_aiboard(m, u)
  use_xsaved(m, u)
  use_outbound_proxy(m, u)
  gh_oneshot_token(m, u)
  gemini_decisions(m, u)
  web_procedures(m, u)
  write_documents(m, u)
  personal_files(m, u)
}

select {
  # --- nixos-desktop ---
  base_nixos(nixos-desktop)
  personal_pc(nixos-desktop)
  clean_tmp_on_boot(nixos-desktop)
  cpu_boost(nixos-desktop)
  mouse_turbo(nixos-desktop)
  emulate_aarch64(nixos-desktop)
  tcp_bbr(nixos-desktop)
  dns_over_tls(nixos-desktop)
  local_llm(nixos-desktop)

  admin_user(nixos-desktop, pomu)
  personal_workstation_user(nixos-desktop, pomu)
  reading_in_memex(nixos-desktop, pomu)
  reading_backup(nixos-desktop, pomu)
  niri_tablet_output(nixos-desktop, pomu)
  gui_apps_use_gpu(nixos-desktop, pomu)
  use_hermes(nixos-desktop, pomu)
  # nixos-oci の Hermes に、このアカウントでのコマンド実行とファイルの編集を許す。
  hermes_hands(nixos-desktop, pomu)
  hermes_browser(nixos-desktop, pomu)
  hermes_task_collect(nixos-desktop, pomu)
  personal_folders(nixos-desktop, pomu)
  make_music(nixos-desktop, pomu)
  wine(nixos-desktop, pomu)
  game(nixos-desktop, pomu)
  game_development(nixos-desktop, pomu)
  collect_xsaved(nixos-desktop, pomu)
  translate_claude(nixos-desktop, pomu)
  translate_desktop(nixos-desktop, pomu)
  xsaved_data(nixos-desktop, pomu)
  remote_agent_dispatch(nixos-desktop, pomu)
  oci_agent(nixos-desktop, pomu)
  write_doc_with_windows(nixos-desktop, pomu)
  manage_data(nixos-desktop, pomu)
  organize_mail(nixos-desktop, pomu)
  work_ss(nixos-desktop, pomu)
  work_fr(nixos-desktop, pomu)
  remote_interview(nixos-desktop, pomu)
  stay_awake(nixos-desktop, pomu)
  ssh_route(nixos-desktop, pomu, nixos-spin713, pomu)

  network_manager_access(nixos-desktop, mase)
  personal_folders(nixos-desktop, mase)

  # --- nixos-spin713 ---
  base_nixos(nixos-spin713)
  personal_pc(nixos-spin713)
  clean_tmp_on_boot(nixos-spin713)
  compressed_swap(nixos-spin713)
  suspend_then_hibernate(nixos-spin713)
  thermal_management(nixos-spin713)
  alsa_tools(nixos-spin713)
  internal_keyboard(nixos-spin713)
  call_audio_virtual_sink(nixos-spin713)
  tcp_bbr(nixos-spin713)

  admin_user(nixos-spin713, pomu)
  personal_workstation_user(nixos-spin713, pomu)
  reading_in_memex(nixos-spin713, pomu)
  iio_niri(nixos-spin713, pomu)
  niri_no_animations(nixos-spin713, pomu)
  remote_build(nixos-spin713, pomu)
  program_on_home_server(nixos-spin713, pomu)
  gui_edit_on_home_server(nixos-spin713, pomu)
  use_remote_desktop(nixos-spin713, pomu)
  use_hermes(nixos-spin713, pomu)
  hermes_hands(nixos-spin713, pomu)

  # --- nixos-oci ---
  base_nixos(nixos-oci)
  passwordless_administration(nixos-oci)
  oracle_cloud_agent(nixos-oci)
  auto_upgrade(nixos-oci)
  tcp_bbr(nixos-oci)

  admin_user(nixos-oci, pomu)
  github_git_protocol(nixos-oci, pomu)
  xsaved_web_resident(nixos-oci, pomu)
  xsaved_backup(nixos-oci, pomu)
  hermes_watch(nixos-oci, pomu)
  hermes_task_briefing(nixos-oci, pomu)
  translate_hermes(nixos-oci, pomu)
  # 持ち主の GitHub の鍵を置かないので、agent_config の代わりに選ぶ。
  follow_agent_config(nixos-oci, pomu)

  # --- nixos-work-wsl ---
  base_nixos(nixos-work-wsl)
  windows_start_menu(nixos-work-wsl)
  local_llm_wsl(nixos-work-wsl)

  admin_user(nixos-work-wsl, nixos)
  wsl_default_user(nixos-work-wsl, nixos)
  gui(nixos-work-wsl, nixos)
  programming_without_ai(nixos-work-wsl, nixos)
  gui_editing(nixos-work-wsl, nixos)
  kitty_scrollback(nixos-work-wsl, nixos)
  japanese_input_wslg(nixos-work-wsl, nixos)
  local_hermes(nixos-work-wsl, nixos)
  hermes_desktop(nixos-work-wsl, nixos)
}
