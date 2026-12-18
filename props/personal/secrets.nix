{ lib, pkgs }:
let
  _quote =
    { value }:
    ("'" + builtins.replaceStrings [ "'" ] [ "'\"'\"'" ] value) + "'";
  # 暗号文のファイルを分けると、そのファイルの受信者だけが中身を読める（.sops.yaml の creation_rules）。
  _DEFAULT_FILE = "secrets/secrets.yaml";
in
{
  home =
    { user, incoming }:
    let
      items = [ ];
      by_path = { };
      ssh_keys = { };
      loop =
        builtins.foldl'
          (
            acc: w:
            let
              ssh_keys' = acc.ssh_keys;
              by_path' = acc.by_path;
              items' = acc.items;
            in
            let
              item = w.value;
              explicit_key = item.ssh_key or false;
              item' = builtins.removeAttrs item [ "ssh_key" ];
              item'' = {
                mode = "600";
              }
              // item';
              item'3 = {
                file = _DEFAULT_FILE;
              }
              // item'';
            in
            if
              (!(lib.hasPrefix "secrets/" item'3.file)) || (builtins.elem ".." (lib.splitString "/" item'3.file))
            then
              builtins.throw "secrets: encrypted files must live below secrets/"
            else
              let
                path = item'3.path;
              in
              if (!(lib.hasPrefix (user.home + "/") path)) || (builtins.elem ".." (lib.splitString "/" path)) then
                builtins.throw "secrets: secret destinations must live below the user's home"
              else if (builtins.hasAttr path by_path') && (explicit_key || (builtins.hasAttr path ssh_keys')) then
                builtins.throw "secrets: duplicate SSH key filename"
              else
                let
                  ssh_keys'3 = if explicit_key then ssh_keys' // { ${path} = true; } else ssh_keys';
                in
                if builtins.hasAttr path by_path' then
                  if by_path'.${path} != item'3 then
                    builtins.throw "secrets: duplicate secret destination"
                  else
                    {
                      ssh_keys = ssh_keys'3;
                      by_path = by_path';
                      items = items';
                    }
                else
                  let
                    by_path'' = by_path' // {
                      ${path} = item'3;
                    };
                    items'' = items' ++ [ item'3 ];
                  in
                  {
                    ssh_keys = ssh_keys'3;
                    by_path = by_path'';
                    items = items'';
                  }
          )
          ({
            ssh_keys = ssh_keys;
            by_path = by_path;
            items = items;
          })
          incoming;
      ssh_keys'4 = loop.ssh_keys;
      by_path'3 = loop.by_path;
      items'3 = loop.items;
      extract_template = ''
        dest=PATH_PLACEHOLDER
        if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -f "$dest" ]; }; then
          echo "secrets: $dest: 通常のファイルでないので触らない" >&2
        else
          mkdir -p "$(dirname "$dest")"
          pending_tmp=$(umask 077; mktemp "$dest.XXXXXX")
          if ! ( umask 077
                 SOPS_AGE_KEY_FILE="$age_key" \
                   SOPS_PLACEHOLDER --decrypt --extract SELECTOR_PLACEHOLDER FILE_PLACEHOLDER< /dev/null > "$pending_tmp" ); then
            echo "secrets: SECRET_PLACEHOLDER の復号に失敗した。$age_key が NAME_PLACEHOLDER の受信者か確認する" >&2
            exit 1
          fi
          if [ -f "$dest" ] && cmp -s -- "$pending_tmp" "$dest"; then
            chmod MODE_PLACEHOLDER "$dest"
          else
            chmod MODE_PLACEHOLDER "$pending_tmp"
            mv -f -- "$pending_tmp" "$dest"
          fi
          rm -f -- "$pending_tmp"
          pending_tmp=
          printf '%s\n' "$dest" >> "$state_tmp"
        fi
      '';
      extracts = [ ];
      extracts'3 = builtins.foldl' (
        extracts': item'4:
        let
          text =
            builtins.replaceStrings [ "PATH_PLACEHOLDER" ] [ (_quote { value = item'4.path; }) ]
              extract_template;
          text' = builtins.replaceStrings [ "NAME_PLACEHOLDER" ] [ item'4.file ] (
            builtins.replaceStrings [ "SECRET_PLACEHOLDER" ] [ item'4.secret ] (
              builtins.replaceStrings [ "MODE_PLACEHOLDER" ] [ (_quote { value = item'4.mode; }) ] text
            )
          );
          t = lib.splitString "SOPS_PLACEHOLDER" text';
          before = builtins.elemAt t 0;
          after = builtins.elemAt t 1;
          t' = lib.splitString "SELECTOR_PLACEHOLDER" after;
          selector = builtins.elemAt t' 0;
          after' = builtins.elemAt t' 1;
          tail = builtins.elemAt (lib.splitString "FILE_PLACEHOLDER" after') 1;
          # 暗号文を単独で store にコピーし、世代の closure に入れる。起動時の activation も毎回復号するので、
          # GC で flake のソースが消えても読めるようにする。
          extracts'' = extracts' ++ [
            (
              "${before}${lib.getExe' pkgs.sops "sops"}${selector}'${
                builtins.toJSON [ item'4.secret ]
              }' '${../.. + "/${item'4.file}"}' ${tail}"
            )
          ];
        in
        extracts''
      ) extracts items'3;
      key_block = "";
      if_ =
        if items'3 != [ ] then
          let
            text'' = ''
              age_key=AGE_KEY_PLACEHOLDER
              if [ -z "$dry_run" ] && [ ! -f "$age_key" ]; then
                echo "secrets: age 復号鍵 $age_key が無い。" >&2
              echo "  既存マシンから送る: ( umask 077; ssh <既存機> 'cat ~/.config/sops/age/keys.txt' > $age_key )" >&2
              echo "  または Bitwarden から取り出して同じパスに 600 で置く。" >&2
                exit 1
              fi
            '';
            key_block' =
              builtins.replaceStrings
                [ "AGE_KEY_PLACEHOLDER" ]
                [ (_quote { value = user.home + "/.config/sops/age/keys.txt"; }) ]
                text'';
          in
          {
            text = text'';
            key_block = key_block';
          }
        else
          {
            text = builtins.throw "unbound text";
            key_block = key_block;
          };
      text'3 = if_.text;
      key_block'' = if_.key_block;
      text'4 = ''
        (
          state_file=STATE_FILE_PLACEHOLDER
          declared=(DECLARED_PLACEHOLDER)
          dry_run=''${DRY_RUN_CMD:-}
          KEY_BLOCK_PLACEHOLDER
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
            EXTRACT_PLACEHOLDER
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
      text'5 =
        builtins.replaceStrings
          [ "STATE_FILE_PLACEHOLDER" ]
          [ (_quote { value = user.home + "/.local/state/flake-secrets/placed"; }) ]
          text'4;
      text'6 =
        builtins.replaceStrings
          [ "DECLARED_PLACEHOLDER" ]
          [ (builtins.concatStringsSep " " (map (i: _quote { value = i.path; }) items'3)) ]
          text'5;
      t'' = lib.splitString "KEY_BLOCK_PLACEHOLDER" text'6;
      before' = builtins.elemAt t'' 0;
      after'' = builtins.elemAt t'' 1;
      t'3 = lib.splitString "EXTRACT_PLACEHOLDER" after'';
      middle = builtins.elemAt t'3 0;
      tail' = builtins.elemAt t'3 1;
      body = lib.concatStrings (
        (
          (
            [
              before'
              key_block''
              middle
            ]
            ++ extracts'3
          )
          ++ [ tail' ]
        )
      );
    in
    builtins.seq loop ({
      home.activation.secrets = lib.hm.dag.entryAfter [ "writeBoundary" ] body;
    });
}
