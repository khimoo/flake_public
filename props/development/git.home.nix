# 目的: git と、その周りの道具（lazygit、delta）。名前とメールは git_identity が入れる。
{ ... }:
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
    os = {
      # Neovim 内から起動した lazygit でファイル編集 (e) したとき、親 Neovim で
      # 変更のある tracked ファイルは diffview、それ以外は通常バッファへ振り分ける。
      edit = ''
        file={{filename}}
        if [ -n "$NVIM" ]; then
          esc=$(printf '%s' "$file" | sed "s/'/'''/g")
          nvim --server "$NVIM" --remote-expr "v:lua.lazygit_edit('$esc')" >/dev/null
        elif git ls-files --error-unmatch -- "$file" >/dev/null 2>&1 && [ -n "$(git status --porcelain -- "$file")" ]; then
          nvim -c "DiffviewOpen -- $(printf '%q' "$file")"
        else
          nvim -- "$file"
        fi
      '';
      editAtLine = ''
        file={{filename}}
        line={{line}}
        if [ -n "$NVIM" ]; then
          esc=$(printf '%s' "$file" | sed "s/'/'''/g")
          nvim --server "$NVIM" --remote-expr "v:lua.lazygit_edit_at_line('$esc', $line)" >/dev/null
        else
          nvim +"$line" -- "$file"
        fi
      '';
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
}