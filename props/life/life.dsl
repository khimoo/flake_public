communicate(m, u) <= {
  home.unsafe(m, u) ```nix
    import ./communicate.home.nix
  ```,
  slack(m, u), zoom(m, u), use_ai_agents(m, u)
}
manage_data(m, u) <= { rclone(m, u), use_ai_agents(m, u) }
organize_mail(m, u) <= { google_clasp(m, u), use_ai_agents(m, u) }
web_procedures(m, u) <= { web_browsing(m, u), bitwarden(m, u), use_ai_agents(m, u) }
write_documents(m, u) <= { web_browsing(m, u), obsidian(m, u), onlyoffice(m, u), use_ai_agents(m, u) }
