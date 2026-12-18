# 手段: Claude Code の会話の履歴を探す（claude-history）。
# コピーはターミナル（kitty）のクリップボードへ OSC 52 で送る。wl-copy を使うと、Wayland では claude-history を閉じたときに中身が消える。
{ pkgs }:
{
  home =
    { }:
    let
      history = pkgs.symlinkJoin {
        name = "claude-history-osc52";
        paths = [ pkgs.claude-history ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/claude-history --set CLAUDE_HISTORY_CLIPBOARD osc52
        '';
      };
    in
    {
      home.packages = [ history ];
    };
}
