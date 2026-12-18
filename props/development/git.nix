# 目的: git と、その周りの道具（lazygit、delta）。名前とメールは git_identity が入れる。
{
  home =
    { }:
    {
      programs.lazygit.enable = true;
      programs.lazygit.settings = {
        gui = {
          showIcons = true; # Nerd Font のアイコンを表示する。
          theme = {
            lightTheme = false;
            activeBorderColor = [
              "green"
              "bold"
            ];
            inactiveBorderColor = [ "white" ];
          };
        };
        # delta を lazygit の中のページャーとして使う。
        git = {
          diffRenderers = [
            {
              command = "delta --dark --paging=never";
              colorArg = "always";
            }
          ];
        };
      };
      programs.git.lfs.enable = true;
      programs.git.settings.init.defaultBranch = "main";
      programs.git.settings.merge.conflictstyle = "zdiff3";
      programs.delta.enable = true;
      programs.delta.options = {
        features = "side-by-side line-numbers decorations";
        side-by-side = true;
        line-numbers = true;
        navigate = true;
        decorations = {
          commit-decoration-style = "bold yellow box ul";
          file-style = "bold yellow ul";
          file-decoration-style = "none";
        };
      };
    };
}
