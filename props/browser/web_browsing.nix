{ }:
let
  zen_browser = import ./zen_browser.nix { };
in
{
  command = zen_browser.command;
  desktop = zen_browser.desktop;
}
