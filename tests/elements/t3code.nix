{
  lib,
  pkgs,
  system,
  helpers,
  ...
}:
let
  inherit (helpers) inputs users;
  t3 = users.carol;
  catalog = "${inputs.pstack-t3}/skills";
  names = lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir catalog));
  claudeDir = ".local/share/agent-skills/claude";
  linksTo = file: path: file.source.buildCommand == "ln -s ${path} $out";
  catalogEntries =
    user: dir: lib.filter (target: lib.hasPrefix "${dir}/" target) (lib.attrNames user.home.file);
  # 設定 repo のリンクを経由して書かないよう、~/.claude/skills の下には何も置かない。
  writesThroughClaudeSkills =
    user: lib.any (target: lib.hasPrefix ".claude/skills/" target) (lib.attrNames user.home.file);
in
lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  t3code-contracts =
    (lib.lazyDerivation {
      derivation = (
        # 上流がスキルを足しても追従するよう、数は固定せずカタログの一覧と比べる。
        assert names != [ ];
        assert builtins.elem "poteto-mode" names;
        assert
          lib.sort lib.lessThan (catalogEntries t3 claudeDir)
          == lib.sort lib.lessThan (map (n: "${claudeDir}/${n}") names);
        assert
          lib.sort lib.lessThan (catalogEntries t3 ".codex/skills")
          == lib.sort lib.lessThan (map (n: ".codex/skills/${n}") names);
        assert lib.all (
          n:
          "${t3.home.file."${claudeDir}/${n}".source}" == "${catalog}/${n}"
          && "${t3.home.file.".codex/skills/${n}".source}" == "${catalog}/${n}"
        ) names;
        assert linksTo t3.home.file.".claude/skills" "/home/carol/${claudeDir}";
        assert lib.all (target: builtins.elem target t3.homeFileGuard.targets) (catalogEntries t3 claudeDir ++ catalogEntries t3 ".codex/skills" ++ [ ".claude/skills" ]);
        assert !(writesThroughClaudeSkills t3);
        # T3 を選んでいないユーザーには、カタログを入れない。個人スキルの置き場は同じ。
        assert catalogEntries users.alice claudeDir == [ ];
        assert catalogEntries users.alice ".codex/skills" == [ ];
        assert users.alice.homeFileGuard.targets == [ ".claude/skills" ];
        assert linksTo users.alice.home.file.".claude/skills" "/home/alice/${claudeDir}";
        assert !(writesThroughClaudeSkills users.alice);
        assert !(users.bob.home.file ? ".claude/skills");
        pkgs.runCommand "t3code-contracts" { } "touch $out"
      );
    })
    // {
      elements = [
        "t3code"
        "agent_sync"
        "agent_links"
      ];
    };

  # 置き換えてよいのは、旧世代（または再試行中の新世代）の home-files の同じ target を指すリンクだけ。
  # それ以外（実体、手で張ったリンク、別の target を指す Home Manager のリンク）があれば、.bak に退避させずに switch を止める。
  pstack-catalog-guard =
    (lib.lazyDerivation {
      derivation =
        pkgs.runCommand "pstack-catalog-guard"
          {
            check = pkgs.writeText "check.sh" t3.home.activation.homeFileGuard.data;
          }
          ''
            . ${../home-file-guard.sh}
            D=${claudeDir}
            ok true first
            ok true
            ok "mkdir -p $D && ln -s $old/$D/poteto-mode $D/poteto-mode"
            ok "mkdir -p $D && ln -s $new/$D/poteto-mode $D/poteto-mode"
            ok "mkdir -p .claude && ln -s $old/.claude/skills .claude/skills"
            fails "mkdir -p $D && ln -s /nix/store/0000000000000000000000000000000-home-manager-files/x $D/poteto-mode"
            fails "mkdir -p $D && ln -s $old/$D/arena $D/poteto-mode"
            fails "mkdir -p $D && ln -s $old/$D/poteto-mode $D/poteto-mode" first
            fails "mkdir -p .codex/skills/poteto-mode && echo local > .codex/skills/poteto-mode/SKILL.md"
            test "$(cat "$HOME/.codex/skills/poteto-mode/SKILL.md")" = local
            fails "mkdir -p .codex/skills && ln -s /nix/store/0000000000000000000000000000000-source/skills/arena .codex/skills/arena"
            fails "mkdir -p .codex/skills && ln -s $TMPDIR/elsewhere .codex/skills/how"
            # ~/.claude/skills 自体も、旧世代のリンク以外（実体、手で張ったリンク）なら止める。
            fails "mkdir -p .claude/skills/mine"
            test -d "$HOME/.claude/skills/mine"
            fails "mkdir -p .claude && ln -s $TMPDIR/repo .claude/skills"
            # 置き場の祖先がリンクなら、その先へ書かないよう止める。
            for link in .claude .local .local/share .local/share/agent-skills $D .codex .codex/skills; do
              destination="$TMPDIR/target$n"
              fails "mkdir -p $destination \$(dirname $link) && ln -s $destination $link"
              test -d "$destination" && test -z "$(ls -A "$destination")"
            done
            touch "$out"
          '';
    })
    // {
      elements = [ "t3code" ];
    };
}
