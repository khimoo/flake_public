dry_run=0
if [ "${1:-}" = "--dry-run" ]; then
  dry_run=1
fi
marker="# agent-sync が生成する。手で編集しない。"
status=0

say() {
  if [ "$dry_run" = 1 ]; then
    echo "agent-sync: (dry-run) $*"
  else
    echo "agent-sync: $*"
  fi
}
warn() {
  echo "agent-sync: $*" >&2
}

# 引数のパスか、ホームまでのその祖先にリンクがあれば警告して失敗する。リンク先（設定 repo など）へ書かないために使う。
no_linked_ancestor() {
  local dir=$1 ok=0
  while [ "$dir" != "$home_dir" ] && [ "$dir" != / ]; do
    if [ -L "$dir" ]; then
      warn "$dir がリンクなので、その下を読み書きしない。実体にしてから agent-sync を実行し直す"
      ok=1
    fi
    dir=$(dirname "$dir")
  done
  return "$ok"
}

# ~/.claude/skills はここへのリンク。設定 repo の個人スキルと、t3code が入れる pstack-t3 のカタログを並べる。
# 前の世代の ~/.claude/skills（設定 repo へのリンク）を経由して書かないよう、このパスへ直接書く。
# 状態（張ったリンクの記録、Claude Code の設定で管理するキー）も、リンクを経由して読み書きしない。
skill_record="$state_dir/claude-skill-links"
state_ok=1
no_linked_ancestor "$state_dir" || state_ok=0
skills_ok=$state_ok
no_linked_ancestor "$claude_skills_dir" || skills_ok=0
if [ -L "$skill_record" ]; then
  warn "$skill_record がリンクなので、個人スキルを並べない"
  skills_ok=0
fi
if [ -e "$skill_record" ] && [ ! -f "$skill_record" ]; then
  warn "$skill_record がファイルではないので、個人スキルを並べない"
  skills_ok=0
fi
if [ "$skills_ok" = 0 ] || [ "$state_ok" = 0 ]; then
  status=1
fi
if [ "$skills_ok" = 1 ] && [ "$dry_run" = 0 ]; then
  mkdir -p "$claude_skills_dir"
fi

# 書き込みは同じディレクトリの一時ファイルから mv する。途中で止まっても古いか新しいかのどちらかが残る。
replace_file() {
  local dest=$1 mode=$2 tmp
  mkdir -p "$(dirname "$dest")"
  tmp=$(mktemp "$dest.XXXXXX")
  cat > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$dest"
}

merged_claude_settings() {
  jq -n --argjson nix "$1" --argjson repo "$2" '
    def runs_rewriter:
      any(.[].hooks[].command // ""; endswith("/bin/claudish-hook") or endswith("/bin/plamo-translate-hook"));
    def without_superseded_wrappers:
      map(.hooks |= map(select(.command | IN(
            "command -v plamo-translate-hook >/dev/null || exit 0; exec plamo-translate-hook",
            "command -v claudish-hook >/dev/null || exit 0; exec claudish-hook",
            "if command -v claudish-hook >/dev/null; then exec claudish-hook; fi; command -v plamo-translate-hook >/dev/null || exit 0; exec plamo-translate-hook"
          ) | not))
          | select(.hooks != []));
    reduce ($nix | to_entries[]) as {$key, $value} ($repo;
      if $key == "hooks" then
        reduce ($value | to_entries[]) as $event (.;
          .hooks[$event.key] |= $event.value + (
            . // [] | if $event.value | runs_rewriter then without_superseded_wrappers else . end))
      elif ($value | type) == "object" and (.[$key] | type) == "object" then .[$key] += $value
      else .[$key] = $value end)'
}

sync_claude_settings() {
  local repo_file="$root/claude/settings.json"
  local keys_file="$state_dir/claude-managed-paths.json"
  local applied_file="$state_dir/claude-applied.json"
  local repo_json='{}' current_json='{}' previous_keys='[]' applied_json='{}'
  local source_json paths new_json key
  if [ "$state_ok" = 0 ]; then
    warn "$state_dir を読み書きできないので、Claude Code の設定は変えない"
    return 0
  fi
  if [ -f "$repo_file" ]; then
    repo_json=$(cat "$repo_file")
  fi
  if [ -f "$settings_file" ]; then
    current_json=$(cat "$settings_file")
  fi
  if [ -f "$keys_file" ]; then
    previous_keys=$(cat "$keys_file")
  fi
  if [ -f "$applied_file" ]; then
    applied_json=$(cat "$applied_file")
  fi

  if ! jq -e 'type == "object"' > /dev/null 2>&1 <<< "$repo_json"; then
    warn "$repo_file が JSON のオブジェクトとして読めないので、Claude Code の設定は変えない"
    status=1
    return 0
  fi
  if ! jq -e 'type == "object"' > /dev/null 2>&1 <<< "$current_json"; then
    warn "$settings_file が JSON のオブジェクトとして読めないので変えない"
    status=1
    return 0
  fi
  if ! source_json=$(merged_claude_settings "$(cat "$nix_settings_file")" "$repo_json"); then
    warn "$repo_file の hooks を読めないので、Claude Code の設定は変えない"
    status=1
    return 0
  fi

  paths=$(jq -c '[to_entries[] | .key as $k | if (.value | type) == "object" then (.value | keys[] | [$k, .]) else [$k] end]' <<< "$source_json")
  jq -r -n --argjson src "$source_json" --argjson cur "$current_json" --argjson app "$applied_json" --argjson paths "$paths" '
    def value($o; $p): try ($o | getpath($p)) catch null;
    $paths[]
    | select(value($cur; .) != null and value($app; .) != null
             and value($cur; .) != value($app; .) and value($cur; .) != value($src; .))
    | join(".")' | while read -r key; do
    warn "$settings_file の $key は前回の反映の後に変わっていた。宣言した値で上書きする"
  done
  new_json=$(jq -n --argjson src "$source_json" --argjson cur "$current_json" --argjson prev "$previous_keys" --argjson paths "$paths" '
    reduce ($prev - $paths)[] as $p ($cur; try delpaths([$p]) catch .)
    | reduce $paths[] as $p (.;
        (if ($p | length) == 2 and ((.[$p[0]] | type) != "object") then .[$p[0]] = {} else . end)
        | setpath($p; $src | getpath($p)))')
  if [ "$(jq -c -S . <<< "$new_json")" != "$(jq -c -S . <<< "$current_json")" ]; then
    say "$settings_file に宣言したキーを反映する"
    if [ "$dry_run" = 0 ]; then
      printf '%s\n' "$new_json" | replace_file "$settings_file" 600
    fi
  fi
  if [ "$dry_run" = 0 ]; then
    printf '%s\n' "$paths" | replace_file "$keys_file" 600
    printf '%s\n' "$source_json" | replace_file "$applied_file" 600
  fi
}

sync_hermes_skills() {
  local config="$home_dir/.hermes/config.yaml" dry_run_flag=()
  if ! no_linked_ancestor "$home_dir/.hermes"; then
    status=1
    return 0
  fi
  if [ "$hermes_enabled" = 0 ] && [ ! -f "$config" ] && [ ! -L "$config" ]; then
    return 0
  fi
  if [ "$dry_run" = 1 ]; then
    dry_run_flag=(--dry-run)
  fi
  "$python_bin" "$hermes_external_skills" "${dry_run_flag[@]}" "$config" "$root/hermes-skills" || status=1
}

if [ ! -d "$root" ]; then
  warn "$root がない。clone-repos で clone すると、次の実行から反映する"
  sync_hermes_skills
  sync_claude_settings
  exit "$status"
fi

# ---- 起動コマンドと Codex のプロファイルのリンク ----
wanted=" "
write_launcher() {
  local name=$1 body=$2 content
  content=$(printf '#!/bin/sh\n%s\n%s\n' "$marker" "$body")
  wanted="$wanted$name "
  if [ -f "$launcher_dir/$name" ] && [ "$(cat "$launcher_dir/$name")" = "$content" ]; then
    return 0
  fi
  say "$launcher_dir/$name を作る"
  if [ "$dry_run" = 0 ]; then
    printf '%s\n' "$content" | replace_file "$launcher_dir/$name" 755
  fi
}

valid_name() {
  case $1 in
    "" | *[!A-Za-z0-9_-]*) return 1 ;;
  esac
}

for profile in "$root"/claude/profiles/*.json; do
  [ -e "$profile" ] || continue
  name=$(basename "$profile" .json)
  if ! valid_name "$name"; then
    warn "$profile: 名前に使えない文字があるので飛ばす"
    continue
  fi
  write_launcher "claude-$name" "exec $(printf '%q' "$claude_bin") --settings $(printf '%q' "$profile") \"\$@\""
done

linked=" "
for profile in "$root"/codex/*.config.toml; do
  [ -e "$profile" ] || continue
  name=$(basename "$profile" .config.toml)
  if ! valid_name "$name"; then
    warn "$profile: 名前に使えない文字があるので飛ばす"
    continue
  fi
  write_launcher "codex-$name" "exec $(printf '%q' "$python_bin") $(printf '%q' "$codex_launch") $(printf '%q' "$codex_bin") $(printf '%q' "$name") \"\$@\""
  # Codex はプロファイルを CODEX_HOME 直下のファイルとして探すので、名前ごとに張る。
  link="$codex_dir/$name.config.toml"
  linked="$linked$name.config.toml "
  if [ "$(readlink "$link" 2> /dev/null)" != "$profile" ]; then
    if [ -e "$link" ] && [ ! -L "$link" ]; then
      warn "$link: 通常のファイルがあるので張らない"
    else
      say "$link を $profile へ張る"
      if [ "$dry_run" = 0 ]; then
        mkdir -p "$codex_dir"
        ln -sfn "$profile" "$link"
      fi
    fi
  fi
done

# 設定 repo から消えたプロファイルの後始末。この仕組みが作ったものだけを消す。
for launcher in "$launcher_dir"/*; do
  [ -f "$launcher" ] || continue
  grep -q -x -F -- "$marker" "$launcher" || continue
  case $wanted in
    *" $(basename "$launcher") "*) continue ;;
  esac
  say "$launcher を消す"
  if [ "$dry_run" = 0 ]; then
    rm -f -- "$launcher"
  fi
done
for link in "$codex_dir"/*.config.toml; do
  [ -L "$link" ] || continue
  case $(readlink "$link") in
    "$root"/codex/*) ;;
    *) continue ;;
  esac
  case $linked in
    *" $(basename "$link") "*) continue ;;
  esac
  say "$link を消す"
  if [ "$dry_run" = 0 ]; then
    rm -f -- "$link"
  fi
done

# ---- Claude Code の個人スキル ----
# 設定 repo の shared/skills/<名前> へのリンクを1つずつ張る。自分で張ったリンクの名前だけを記録し、消すのは
# 記録にあり、今も同じ先を指していて、その先が消えたリンクだけにする。手で作ったリンクや利用者が置き換えた項目、
# カタログのリンク、Claude が直に作ったスキルには触らない。
skills_src="$root/shared/skills"
if [ "$skills_ok" = 1 ]; then
  declare -A recorded=() owned=()
  if [ -f "$skill_record" ]; then
    while IFS= read -r name; do
      if valid_name "$name"; then
        recorded[$name]=1
      fi
    done < "$skill_record"
  fi
  for skill in "$skills_src"/*/; do
    [ -d "$skill" ] || continue
    skill=${skill%/}
    name=$(basename "$skill")
    if ! valid_name "$name"; then
      warn "$skill: 名前に使えない文字があるので飛ばす"
      continue
    fi
    entry="$claude_skills_dir/$name"
    if [ "$(readlink "$entry" 2> /dev/null)" = "$skill" ]; then
      if [ -n "${recorded[$name]+x}" ]; then
        owned[$name]=1
      fi
      continue
    fi
    if [ -e "$entry" ] || [ -L "$entry" ]; then
      warn "$entry: すでにほかのものがあるので、$skill を張らない"
      continue
    fi
    say "$entry を $skill へ張る"
    if [ "$dry_run" = 1 ]; then
      owned[$name]=1
    # -T: 確かめた後に同じ名前でディレクトリへのリンクが置かれても、その中には張らずに失敗する。
    elif ln -s -T -- "$skill" "$entry"; then
      owned[$name]=1
    else
      warn "$entry を張れなかった"
      status=1
    fi
  done
  for name in "${!recorded[@]}"; do
    if [ -n "${owned[$name]+x}" ]; then
      continue
    fi
    entry="$claude_skills_dir/$name"
    if [ "$(readlink "$entry" 2> /dev/null)" = "$skills_src/$name" ] && [ ! -e "$entry" ]; then
      say "$entry を消す"
      if [ "$dry_run" = 0 ]; then
        rm -f -- "$entry"
      fi
    fi
  done
  if [ "$dry_run" = 0 ]; then
    for name in "${!owned[@]}"; do
      echo "$name"
    done | sort | replace_file "$skill_record" 600
  fi
fi

sync_hermes_skills
sync_claude_settings
exit "$status"
