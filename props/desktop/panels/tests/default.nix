# The Quickshell hub.
{
  python,
  ...
}:
{
  quickshell-hub = python "quickshell-hub" ./quickshell-hub.py {
    env.HUB_VAULT_SCRIPT = ../hub-vault.py;
  };
}
