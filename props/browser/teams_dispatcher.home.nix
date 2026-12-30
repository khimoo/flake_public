{ pkgs, ... }:
let
  web_browsing = import ./web_browsing.nix { };
  dispatcher = pkgs.writeShellScriptBin "teams-url-dispatcher" ''
    case "$1" in
      *teams.microsoft.com*|*teams.live.com*)
        exec re.sonny.Junction "$1" ;;
      *)
        exec ${web_browsing.command} "$1" ;;
    esac
  '';
  # 同梱 desktop と同名にして、メニューの重複を防ぐ。
  accounts = [
    {
      ident = "for-linux";
      label = "Teams";
      flags = "";
    }
    {
      ident = "uni";
      label = "Teams (Uni)";
      flags = " --partition=uni";
    }
  ];
in
{
  local.gui_apps.teams_dispatcher = [
    {
      pkg = pkgs.junction;
      gpu = "main";
    }
    {
      pkg = pkgs.teams-for-linux;
      gpu = "main";
      bin = "teams-for-linux";
      chromium = true;
    }
  ];
  # 同じアイコンのアカウントを区別するため、Junction にアプリ名を表示させる。
  dconf.settings."re/sonny/Junction".show-app-names = true;
  home.file = {
    ".local/share/applications/teams-url-dispatcher.desktop".text = ''
      [Desktop Entry]
      Name=Teams URL Dispatcher
      Comment=Route Teams URLs to Junction, others to the default browser
      Exec=${dispatcher}/bin/teams-url-dispatcher %U
      Type=Application
      NoDisplay=true
      MimeType=x-scheme-handler/http;x-scheme-handler/https;
    '';
  }
  // builtins.listToAttrs (
    map (account: {
      name = ".local/share/applications/teams-${account.ident}.desktop";
      value.text = ''
        [Desktop Entry]
        Name=${account.label}
        Comment=Microsoft Teams - ${account.label}
        Exec=teams-for-linux${account.flags} %U
        Icon=teams-for-linux
        Type=Application
        Categories=Network;Chat;
        Terminal=false
        StartupWMClass=teams-for-linux
        MimeType=x-scheme-handler/https;x-scheme-handler/http;
      '';
    }) accounts
  );
  local.web_browsing.http_desktop = "teams-url-dispatcher.desktop";
}
