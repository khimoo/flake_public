{
  config,
  lib,
  pkgs,
  ...
}:
let
  hasParentSegment = path: builtins.elem ".." (lib.splitString "/" path);
  declared = map (
    item:
    {
      mode = "600";
      # 暗号文のファイルを分けると、そのファイルの受信者だけが中身を読める（.sops.yaml の creation_rules）。
      file = "secrets/secrets.yaml";
      ssh_key = false;
    }
    // item
  ) (lib.concatLists (builtins.attrValues config.local.secrets));
  byPath = lib.groupBy (item: item.path) declared;
  withoutKind = item: removeAttrs item [ "ssh_key" ];
  validate =
    item:
    let
      sharing = byPath.${item.path};
    in
    if !lib.hasPrefix "secrets/" item.file || hasParentSegment item.file then
      throw "secrets: encrypted files must live below secrets/"
    else if !lib.hasPrefix "${config.home.homeDirectory}/" item.path || hasParentSegment item.path then
      throw "secrets: secret destinations must live below the user's home"
    else if builtins.length sharing > 1 && builtins.any (other: other.ssh_key) sharing then
      throw "secrets: duplicate SSH key filename"
    else if builtins.any (other: withoutKind other != withoutKind item) sharing then
      throw "secrets: duplicate secret destination"
    else
      withoutKind item;
  # 複数の機能が同じ秘密を同じ場所に求めたら、一度だけ復号する。
  items = lib.unique (map validate declared);

  extract =
    item:
    let
      mode = lib.escapeShellArg item.mode;
      # 暗号文を単独で store にコピーし、世代の closure に入れる。起動時の activation も毎回復号するので、
      # GC で flake のソースが消えても読めるようにする。
      ciphertext = "${../.. + "/${item.file}"}";
    in
    ''
      dest=${lib.escapeShellArg item.path}
      if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -f "$dest" ]; }; then
        echo "secrets: $dest: 通常のファイルでないので触らない" >&2
      else
        mkdir -p "$(dirname "$dest")"
        pending_tmp=$(umask 077; mktemp "$dest.XXXXXX")
        if ! ( umask 077
               SOPS_AGE_KEY_FILE="$age_key" \
                 ${lib.getExe' pkgs.sops "sops"} --decrypt --extract ${
                   lib.escapeShellArg (builtins.toJSON [ item.secret ])
                 } '${ciphertext}' < /dev/null > "$pending_tmp" ); then
          echo "secrets: ${item.secret} の復号に失敗した。$age_key が ${item.file} の受信者か確認する" >&2
          exit 1
        fi
        if [ -f "$dest" ] && cmp -s -- "$pending_tmp" "$dest"; then
          chmod ${mode} "$dest"
        else
          chmod ${mode} "$pending_tmp"
          mv -f -- "$pending_tmp" "$dest"
        fi
        rm -f -- "$pending_tmp"
        pending_tmp=
        printf '%s\n' "$dest" >> "$state_tmp"
      fi
    '';
  requireKey = lib.optionalString (items != [ ]) ''
    age_key=${lib.escapeShellArg "${config.home.homeDirectory}/.config/sops/age/keys.txt"}
    if [ -z "$dry_run" ] && [ ! -f "$age_key" ]; then
      echo "secrets: age 復号鍵 $age_key が無い。" >&2
      echo "  既存マシンから送る: ( umask 077; ssh <既存機> 'cat ~/.config/sops/age/keys.txt' > $age_key )" >&2
      echo "  または Bitwarden から取り出して同じパスに 600 で置く。" >&2
      exit 1
    fi
  '';
in
{
  # 機能ごとの復号する秘密。{ secret; path; mode ? "600"; file ? ...; ssh_key ? false; } キーは足す機能の名前。
  options.local.secrets = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.attrs);
    default = { };
  };
  config.home.activation.secrets = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    (
      state_file=${lib.escapeShellArg "${config.home.homeDirectory}/.local/state/flake-secrets/placed"}
      declared=(${lib.escapeShellArgs (map (item: item.path) items)})
      dry_run=''${DRY_RUN_CMD:-}
      ${requireKey}
      # 空の宣言で記録も無い場合は、ディレクトリすら作らない。
      if [ "''${#declared[@]}" = 0 ] && [ ! -f "$state_file" ]; then
        exit 0
      fi
      pending_tmp=
      state_tmp=
      trap 'rm -f -- "$pending_tmp" "$state_tmp"' EXIT
      trap 'exit 1' HUP INT TERM
      if [ -n "$dry_run" ]; then
        for dest in "''${declared[@]}"; do
          echo "secrets: (dry-run) $dest を暗号文に揃える予定" >&2
        done
      else
        mkdir -p "$(dirname "$state_file")"
        state_tmp=$(umask 077; mktemp "$state_file.XXXXXX")
        ${lib.concatMapStrings extract items}
      fi
      if [ -f "$state_file" ]; then
        while IFS= read -r dest; do
          is_declared=
          for path in "''${declared[@]}"; do
            if [ "$dest" = "$path" ]; then
              is_declared=1
              break
            fi
          done
          [ -z "$is_declared" ] || continue
          if [ -n "$dry_run" ]; then
            echo "secrets: (dry-run) $dest: 宣言から外れたので削除予定" >&2
          elif [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -f "$dest" ]; }; then
            echo "secrets: $dest: 通常のファイルでないので削除せず記録から外す" >&2
          else
            rm -f -- "$dest"
          fi
        done < "$state_file"
      fi
      if [ -z "$dry_run" ]; then
        mv -f -- "$state_tmp" "$state_file"
        state_tmp=
      fi
    )
  '';
}
