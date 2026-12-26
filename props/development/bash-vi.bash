# bash の行編集を vi モードにし、Ctrl+G で編集中の行を $VISUAL のエディタで開く。
set -o vi

# readline の edit-and-execute-command は、変更せずに閉じてもコマンドを実行するので使わない。
__edit_command_line() {
  local file
  file=$(mktemp -t bash-edit.XXXXXX.bash) || return
  printf '%s\n' "$READLINE_LINE" >"$file"
  # 引数付きの指定（"code --wait" など）を受けるので、引用符で囲まない。
  if ${VISUAL:-${EDITOR:-vi}} "$file"; then
    READLINE_LINE=$(<"$file")
    READLINE_POINT=${#READLINE_LINE}
  fi
  rm -f -- "$file"
}
bind -m vi-insert -x '"\C-g": __edit_command_line'
bind -m vi-command -x '"\C-g": __edit_command_line'

bind -m vi-insert '"\C-l": clear-screen'

bind 'set show-mode-in-prompt on'
bind 'set vi-ins-mode-string "\1\e[5 q\2"'
bind 'set vi-cmd-mode-string "\1\e[1 q\2"'
# 既定の 500 ms では、Esc に続けて打った c が Alt+C になり、fzf のディレクトリ移動が開く。
bind 'set keyseq-timeout 50'
