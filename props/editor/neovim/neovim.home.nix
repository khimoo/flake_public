# Neovim 本体。機能ごとの寄与（local.neovim）を集め、Lua が読む features.lua（lua/config/nix.lua）を作る。
# defaultEditor は EDITOR と VISUAL を nvim に固定するので使わず、ここで決めた editor を入れる。
# home.stateVersion が 26.05 未満のあいだ、Home Manager は従来の既定（true）を使うので明示する。
# ~/.config/nvim は dotfiles-mode 経由の symlink なので、Home Manager の init.lua はその中に置けない。
{
  config,
  lib,
  ...
}:
let
  _CONFIG_DIR = "props/editor/neovim/config";
  dotfiles_mode = import ../dotfiles_mode.nix { };
  root = ../../..;
  values = lib.concatLists (builtins.attrValues config.local.neovim);
  # $EDITOR と $VISUAL。寄与が無ければ nvim、あれば寄与されたコマンド（gui_editing の ng-edit）。
  editors = lib.catAttrs "editor" (builtins.filter (v: v.editor != null) values);
  # store は通常時、checkout_rel は Dev モード ON のときに lazy.lua が読む。
  spec = file: {
    store = "${file}";
    checkout_rel = lib.removePrefix "${toString root}/" (toString file);
  };
  data = lib.mapAttrs (
    feature: items:
    lib.foldl' (
      merged: item:
      let
        twice = builtins.attrNames (builtins.intersectAttrs merged item.data);
      in
      if twice != [ ] then
        throw "neovim: data.${feature}.${builtins.head twice} is set twice"
      else
        merged // item.data
    ) { } items
  ) config.local.neovim;
in
{
  # Neovim への機能ごとの寄与。キーは寄与する機能の名前で、その名前の順に合わせる。
  # specs は lazy.nvim の spec を返す Lua のファイル、data は Lua が data.<機能の名前> で読む値。
  options.local.neovim = lib.mkOption {
    default = { };
    type = lib.types.attrsOf (
      lib.types.listOf (
        lib.types.submodule {
          options = {
            specs = lib.mkOption {
              type = lib.types.listOf lib.types.path;
              default = [ ];
            };
            data = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
            };
            packages = lib.mkOption {
              type = lib.types.listOf lib.types.package;
              default = [ ];
            };
            lua_packages = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            editor = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
          };
        }
      )
    );
  };
  config =
    let
      editor = if editors == [ ] then "nvim" else builtins.head editors;
    in
    {
      assertions = [
        {
          assertion = builtins.length editors <= 1;
          message = "neovim: two features set editor: ${lib.concatStringsSep ", " editors}";
        }
      ];
      home.sessionVariables.EDITOR = editor;
      home.sessionVariables.VISUAL = editor;
      programs.neovim.extraPackages = lib.unique (lib.concatMap (v: v.packages) values);
      programs.neovim.extraLuaPackages =
        ps: map (name: ps.${name}) (lib.unique (lib.concatMap (v: v.lua_packages) values));
      # 既定は Nix store、Dev モード ON 時だけ checkout を指す（docs/howtouse/dotfiles-mode.md）。
      xdg.configFile.nvim.source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/${dotfiles_mode.links_rel}/nvim";
      xdg.dataFile."nvim/nix/features.lua".text = "return ${
        lib.generators.toLua { } {
          config_rel = _CONFIG_DIR;
          specs = map spec (lib.concatMap (v: v.specs) values);
          inherit data;
        }
      }";
      local.dotfiles_mode.neovim = [
        {
          name = "nvim";
          label = "nvim";
          store = "${root + "/${_CONFIG_DIR}"}";
          checkout_rel = _CONFIG_DIR;
          reload = "none";
          order = 50;
        }
      ];
    };
}
