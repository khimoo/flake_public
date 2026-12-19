# 手段: Neovim・Niri・Quickshell・kanshi・kitty の設定を、既定の Nix store（OFF）と
# ローカル checkout（ON: Dev モード）の間で個別に切り替える仕組み（docs/howtouse/dotfiles-mode.md）。
# switch 時の activation で全対象を Nix store へ戻し、リモート更新時の設定ズレを防ぐ。
{ }:
{
  links_rel = ".local/state/dotfiles-mode/links";
}
