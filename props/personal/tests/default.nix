# Activation of private clones and secrets.
{
  pkgs,
  python,
  mockPaths,
  package,
  agentsHome,
  fixtureUsers,
  ...
}:
{
  # Dry runs, failures, retries and leftovers, against fake git and sops.
  # The builds of clone-repos and pull-repos run shellcheck.
  activation = python "activation" ./activation.py {
    tools = [ pkgs.bash ];
    env = {
      cloneScript = mockPaths "/home/test" (package agentsHome "clone-repos").text;
      secretsScript = mockPaths "/home/test" agentsHome.home.activation.secrets.data;
      # bob declares no secrets.
      emptySecretsScript = mockPaths "/home/bob" fixtureUsers.bob.home.activation.secrets.data;
      passAsFile = [
        "cloneScript"
        "secretsScript"
        "emptySecretsScript"
      ];
      packages = [
        (package agentsHome "clone-repos")
        (package fixtureUsers.bob "pull-repos")
      ];
    };
  };
}
