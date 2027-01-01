communicate(m, u) <= {
  gui_apps(m, u), slack(m, u), zoom(m, u), use_ai_agents(m, u),
  home.local.gui_apps.discord.pkg(m, u) = pkgs.discord,
  home.local.gui_apps.discord.gpu(m, u) = "compositor",
  home.local.gui_apps.discord.bin(m, u) = "Discord",
  home.local.gui_apps.discord.desktop(m, u) = "discord.desktop",
  home.local.gui_apps.discord.mime(m, u) = ["x-scheme-handler/discord"],
  home.local.gui_apps.discord.wayland(m, u) = true,
  home.local.gui_apps.thunderbird.pkg(m, u) = pkgs.thunderbird,
  home.local.gui_apps.thunderbird.gpu(m, u) = "compositor",
  home.local.gui_apps.thunderbird.desktop(m, u) = "thunderbird.desktop",
  home.local.gui_apps.thunderbird.mime(m, u) = ["x-scheme-handler/mailto", "message/rfc822"]
}
manage_data(m, u) <= { rclone(m, u), use_ai_agents(m, u) }
organize_mail(m, u) <= { google_clasp(m, u), use_ai_agents(m, u) }
web_procedures(m, u) <= { web_browsing(m, u), bitwarden(m, u), use_ai_agents(m, u) }
write_documents(m, u) <= { web_browsing(m, u), obsidian(m, u), onlyoffice(m, u), use_ai_agents(m, u) }
