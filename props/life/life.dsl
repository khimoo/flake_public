communicate <= {
  @hm.unsafe ```nix
    import ./communicate.home.nix
  ```,
  slack, zoom, use_ai_agents
}
manage_data <= { rclone, use_ai_agents }
organize_mail <= { google_clasp, use_ai_agents }
web_procedures <= { web_browsing, bitwarden, use_ai_agents }
write_documents <= { web_browsing, obsidian, onlyoffice, use_ai_agents }
