git <= { unsafe("git.nix"), github_git_protocol }
git_identity <= { unsafe("git_identity.nix"), git }
github_git_protocol <= {
  unsafe("github_git_protocol.nix"),
  home.programs.git.enable = true,
  home.programs.gh.enable = true,
  home.programs.gh.settings.git_protocol = "ssh",
  home.programs.gh.gitCredentialHelper.enable = false
}
github_ssh <= { unsafe("github_ssh.nix") }
