# The Windows VM launcher.
{
  pkgs,
  named,
  python,
  ...
}:
{
  windows-vm = python "windows-vm" ./windows-vm.py {
    tools = [ pkgs.util-linux ];
    args = [ ../windows-vm.sh ];
    env.packages = named "windows-vm";
  };
}
