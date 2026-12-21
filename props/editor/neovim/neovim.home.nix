# Neovim 本体。機能のコンポーネント（nvim_*）が local.neovim に追加する道具とデータを集め、Lua が読む
# features.lua（lua/config/nix.lua）を作る。機能の一覧は寄与したコンポーネントから決まる。
# defaultEditor は EDITOR と VISUAL を nvim に固定するので使わず、ここで決めた editor を入れる。
# home.stateVersion が 26.05 未満のあいだ、Home Manager は従来の既定（true）を使うので明示する。
# ~/.config/nvim は dotfiles-mode 経由の symlink なので、Home Manager の init.lua はその中に置けない。
# 一時 markdown draft を nvim で開く。/tmp は systemd-tmpfiles が 10 日で消す。
{
  config,
  lib,
  ...
}:
let
  _CONFIG_DIR = "props/editor/neovim/config";
  dotfiles_mode = import ../dotfiles_mode.nix { };
  values = (lib.concatLists (builtins.attrValues config.local.neovim));
  # $EDITOR と $VISUAL。寄与が無ければ nvim、あれば寄与されたコマンド（gui_editing の ng-edit）。
  editors = builtins.filter (v: v ? editor) values;
  features = lib.concatMap (v: lib.optional ((v.feature or null) != null) v.feature) values;
  # data は {機能: {名前: 値}}。同じ機能の同じ名前を2つのコンポーネントが寄与したら止める。
  data = lib.zipAttrsWith (
    feature:
    lib.foldl' (
      merged: table:
      lib.foldl' (
        merged': name:
        if merged' ? ${name} then
          throw "neovim: two writers set data.${feature}.${name}"
        else
          merged' // { ${name} = table.${name}; }
      ) merged (builtins.attrNames table)
    ) { }
  ) (map (name: { ${name} = { }; }) features ++ map (v: v.data or { }) values);
  unknown = builtins.filter (name: !builtins.elem name features) (builtins.attrNames data);
in
{
  # Neovim の機能ごとの寄与。{ feature ? ; packages ? [ ]; lua_packages ? [ ]; data ? { }; editor ? ; }
  # キーは寄与する機能の名前で、その名前の順に合わせる。
  options.local.neovim = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.attrs);
    default = { };
  };
  config =
    let
      editor = if editors == [ ] then "nvim" else (builtins.head editors).editor;
    in
    {
      assertions = [
        {
          assertion = builtins.length editors <= 1;
          message = "neovim: two features set editor: ${lib.concatMapStringsSep ", " (e: e.editor) editors}";
        }
        {
          assertion = unknown == [ ];
          message = "neovim: data for ${lib.concatStringsSep ", " unknown}, which no feature enables";
        }
      ];
      home.sessionVariables.EDITOR = editor;
      home.sessionVariables.VISUAL = editor;
      programs.neovim.extraPackages = lib.unique (lib.concatMap (v: v.packages or [ ]) values);
      programs.neovim.extraLuaPackages =
        ps: map (name: ps.${name}) (lib.unique (lib.concatMap (v: v.lua_packages or [ ]) values));
      # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
      xdg.configFile.nvim.source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/${dotfiles_mode.links_rel}/nvim";
      xdg.dataFile."nvim/nix/features.lua".text = "return ${
        lib.generators.toLua { } {
          features = lib.sort lib.lessThan features;
          inherit data;
        }
      }";
      local.dotfiles_mode.neovim = [
        {
          name = "nvim";
          label = "nvim";
          store = "${../../.. + "/${_CONFIG_DIR}"}";
          checkout_rel = _CONFIG_DIR;
          reload = "none";
          order = 50;
        }
      ];
    };
}
