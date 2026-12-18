# 目的: 端末での作業。bash と、その上で使う CLI の道具。
# agents-private のスキルと scripts/check.sh は python3 を直接呼ぶ。
{
  home =
    { }:
    {
      programs.bash.shellAliases = {
        ls = "eza --icons --git";
        ll = "eza -l --icons --git";
        la = "eza -la --icons --git";
        cat = "bat";
        grep = "rg";
        top = "btm";
        cd = "z";
      };
      # yazi=y は、y の中の yazi の呼び出しと無限に再帰するので置かない。
      programs.starship.settings = {
        add_newline = true;
        character = {
          success_symbol = "[❯](bold green)";
          error_symbol = "[✗](bold red)";
        };
        package = {
          disabled = true;
        };
        aws = {
          disabled = true;
        };
        gcloud = {
          disabled = true;
        };
      };
    };
}
