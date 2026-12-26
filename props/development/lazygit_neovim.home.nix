# 手段: lazygit と Neovim の行き来。Neovim から lazygit を開き、lazygit で選んだファイルを Neovim で開く。
{ ... }:
{
  local.neovim.lazygit_neovim = [ { specs = [ ./lazygit_neovim.lua ]; } ];
  programs.lazygit.settings = {
    os = {
      # Neovim 内から起動した lazygit でファイル編集 (e) したとき、親 Neovim で
      # 変更のある tracked ファイルは diffview、それ以外は通常バッファへ振り分ける。
      edit = ''
        file={{filename}}
        if [ -n "$NVIM" ]; then
          esc=$(printf '%s' "$file" | sed "s/'/'''/g")
          nvim --server "$NVIM" --remote-expr "v:lua.lazygit_edit('$esc')" >/dev/null
        elif git ls-files --error-unmatch -- "$file" >/dev/null 2>&1 && [ -n "$(git status --porcelain -- "$file")" ]; then
          nvim -c "DiffviewOpen --selected-file=$(printf '%q' "$file")"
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
    customCommands = [
      {
        key = "e";
        context = "commitFiles";
        description = "Open selected commit file range in Neovim Diffview";
        output = "terminal";
        command = ''
          from={{if .SelectedCommitRange}}{{.SelectedCommitRange.From | quote}}{{else}}""{{end}}
          to={{if .SelectedCommitRange}}{{.SelectedCommitRange.To | quote}}{{else}}""{{end}}
          file={{.SelectedCommitFile.Name | quote}}
          if [ -n "$NVIM" ]; then
            esc_file=$(printf '%s' "$file" | sed "s/'/'''/g")
            if [ -n "$from" ] && [ -n "$to" ]; then
              nvim --server "$NVIM" --remote-expr "v:lua.lazygit_edit_commit_file('$from', '$to', '$esc_file')" >/dev/null
            else
              nvim --server "$NVIM" --remote-expr "v:lua.lazygit_edit('$esc_file')" >/dev/null
            fi
          elif [ -n "$from" ] && [ -n "$to" ]; then
            if git rev-parse --verify "$from^" >/dev/null 2>&1; then
              nvim -c "DiffviewOpen $from^..$to --selected-file=$(printf '%q' "$file")"
            else
              nvim -c "DiffviewOpen 4b825dc642cb6eb9a060e54bf8d69288fbee4904..$to --selected-file=$(printf '%q' "$file")"
            fi
          else
            nvim -- "$file"
          fi
        '';
      }
    ];
  };
}
