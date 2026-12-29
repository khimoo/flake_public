{ config, ... }:
{
  local.gui_apps.brave = [
    {
      pkg = config.programs.brave.finalPackage;
      gpu = "main";
      chromium = true;
      bin = "brave";
      external = true;
    }
  ];
  programs.brave.extensions = [
    "nngceckbapebfimnlniiiahkandclblb" # Bitwarden

    "fnaicdffflnofjppbagibeoednhnbjhg" # floccus

  ];
}
