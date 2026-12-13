# 一時的な overlay 集。不要になったものから削除すること。
[
  # TODO: mypaint のバージョンが 2.0.1 より上がるか、nixpkgs 側でパッチが取り込まれたら削除する。
  # 背景: PyGObject 3.51.0 で GLib enum が stdlib enum ベースに変わり、
  #       value_name 属性が廃止された。MyPaint 2.0.1 はこれに対応していない。
  #       SWIG 4.5 は Python 2 の互換マクロを消したので、2.0.1 はコンパイルできない。
  # 参照: https://github.com/mypaint/mypaint/issues/1292 と https://github.com/mypaint/mypaint/pull/1331
  (final: prev: {
    mypaint = prev.mypaint.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        (final.fetchpatch {
          name = "swig-4.5-compatibility.patch";
          url = "https://github.com/mypaint/mypaint/commit/fb6f7d6b12238d125294496b105f5f36e658bc61.patch";
          hash = "sha256-ljPBU1/lQEP0RJ4A3LvWArhkah3AE5JsrNNgGuJ/DM4=";
        })
      ];
      postPatch = (old.postPatch or "") + ''
        substituteInPlace lib/glib.py \
          --replace-warn 'k.value_name' 'k.name'
      '';
    });
  })

  # TODO: nixpkgs の anki が uv の CA 証明書の設定に対応したら削除する。
  # 背景: nixpkgs の uv は UV_SYSTEM_CERTS=1 を既定にするラッパーで包まれ、OS の証明書ストアだけを読む。
  #       uv は UV_OFFLINE=1 でも起動時に HTTP クライアントを作り、証明書の無い build sandbox では
  #       "No CA certificates were loaded from the system" で終了する。ラッパーは --set-default なので
  #       ここで渡した値が優先され、uv は組み込みの証明書を使う。
  # 参照: https://github.com/NixOS/nixpkgs/pull/576558
  (final: prev: {
    anki = prev.anki.overrideAttrs (old: {
      env = (old.env or { }) // {
        UV_SYSTEM_CERTS = "0";
      };
    });
  })

  # TODO: kitty が Wayland で surrounding text（カーソルの前後の文字）を IME に送るようになったら削除する。
  # 背景: kitty は macOS だけでカーソルの行を IME に渡し（screen_ime_text_around_cursor）、Wayland の
  #       text-input-v3 では set_surrounding_text を送らない。Meltype は「キャレットの前」を読めないと
  #       端末を英数のコードの行として扱い、Claude Code の「> 」などの入力行を見分けられない。
  #       パッチは同じ関数で取ったカーソルの行を、入ったとき・キーと IME の更新・描き直しのたびに送る（変わったときだけ）。
  # 参照: https://github.com/kovidgoyal/kitty/issues/10492（macOS 版）
  (final: prev: {
    kitty = prev.kitty.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./kitty-ime-surrounding-text.patch ];
    });
  })

  # TODO: smart-splits を v3 に移すときに削除する。
  # 背景: v3 は kitty backend と kitten を本体から backend-kitty に分けたので、今の Neovim と kitty の設定では
  #       ペインをまたいで移動できない。v2 の最後の nixpkgs の版に固定し、OSC を UI 経由で送るパッチを当てる。
  # 参照: https://github.com/smart-splits-nvim/smart-splits.nvim の README の v3 への移行手順
  (final: prev: {
    vimPlugins = prev.vimPlugins.extend (_: super: {
      smart-splits-nvim = super.smart-splits-nvim.overrideAttrs (old: {
        version = "2.1.0-unstable-2026-05-15";
        src = final.fetchFromGitHub {
          owner = "smart-splits-nvim";
          repo = "smart-splits.nvim";
          rev = "3151100591670148cb0065388117622212208ee3";
          hash = "sha256-uRMQy89pDA2LwgDKj2mcvrTLCf7LyCIM2EHdq8EBcq4=";
        };
        patches = (old.patches or [ ]) ++ [ ./smart-splits-kitty-ui.patch ];
      });
    });
  })

  # TODO: tinymist が FUSE / ネットワークファイルシステム上のファイルを PollWatcher で監視するようになったら削除する。
  # 背景: sshfs（FUSE）や 9p / NFS 上では外部ホスト側の書き換えで Linux の inotify が発火しないため、
  #       RecommendedWatcher のままだとエディタで開いていない #include 先の .typ や図の変更がプレビューに反映されない。
  #       /proc/self/mountinfo で FUSE 等のマウント上のパスだけ PollWatcher（1 秒周期）に振り分ける。
  # 参照: https://github.com/Myriad-Dreamin/tinymist/issues/2546
  (final: prev: {
    tinymist = prev.tinymist.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./tinymist-poll-watcher.patch ];
    });
  })
]
