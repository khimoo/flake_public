# Super 単押しのリリースバインドとオーバーレイ（niri_overlay）を持つ khimoo/niri の overlay ブランチを使う。
{ pkgs, inputs }:
{
  needs = [ "nixos_system" ];
  public =
    { }:
    {
      package = inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.default;
    };
  # XDG Autostart（gui_apps の desktop ファイル）は、niri.service が Wants する xdg-desktop-autostart.target を
  # systemd が実行する。dex を足すと同じアプリが二重に起動するので入れない。
  # GNOME の部品（Nautilus、xdg-desktop-portal-gnome、gnome-keyring、polkit-gnome）は使わない。
  # portal の組は niri-portals.nix が決める（programs.niri の既定を上書きするため mkForce が要り、Nix で書く）。
  # programs.niri は既定で Nautilus を D-Bus にだけ登録する（xdg-desktop-portal-gnome のファイル選択用）。
  # ファイル選択は COSMIC の portal に任せるので外す。
  # X11 のアプリを動かす。programs.niri は Xwayland を用意しない。
  # 端末や AI エージェントからの root 操作に pkexec を使う。既定では setuid の wrapper が作られない。
  # Secret Service。ブラウザと Electron アプリの暗号化鍵、gh のトークン、Windows VM の認証情報の保管先。
  # ログイン時に PAM（login）で解錠し、gnome-keyring が残した ~/.local/share/keyrings を初回に移行する。
  # programs.niri が mkDefault で有効にする。oo7 と同じ D-Bus 名を取り合うので切る。
  # gnome-keyring を切ると gcr-ssh-agent も既定で無効になるので、SSH エージェントは OpenSSH のものを使う。
  # polkit の認証画面を出すエージェント。programs.niri はエージェントを入れない。
  nixos =
    { }:
    {
      programs.niri.package = inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.default;
      # 起動直後のエージェントは空なので、ssh が鍵を初めて使ったときにエージェントへ入れる。
      # sudo は SSH_AUTH_SOCK を引き継ぐ（machine_base.nix）ので、root の ssh もこの鍵を使える。
      # 他の element の Host ブロックの後ろに連結されても全ホストに効くよう、Host * に書く。
      programs.ssh.extraConfig = ''
        Host *
          AddKeysToAgent yes
      '';
      imports = [ ../../../modules/nixos/niri-portals.nix ];
    };
}
