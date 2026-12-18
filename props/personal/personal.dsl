personal_files <= { unsafe("personal_files.nix"), private_repos, git_identity, github_ssh, authorize_lan_key }
private_repos <= { unsafe("private_repos.nix"), checkout, secrets }
secrets <= { unsafe("secrets.nix") }
