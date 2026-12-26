return {
  {
    'mrcjkb/rustaceanvim',
    version = '^5',
    lazy = false,
    init = function()
      -- 生成元: props/editor/neovim/nvim_rust.home.nix
      local codelldb_path = require("config.nix").data.nvim_rust.codelldb
      local suffix = vim.fn.has('macunix') == 1 and 'dylib' or 'so'
      local liblldb_path = vim.fn.fnamemodify(codelldb_path, ':h:h') .. '/lldb/lib/liblldb.' .. suffix

      vim.g.rustaceanvim = {
        tools = {
          -- Check on save with `cargo check`, not clippy: clippy can't share
          -- artifacts with rust-analyzer's startup `cargo check`.
          enable_clippy = false,
        },
        server = {
          default_settings = {
            ['rust-analyzer'] = {
              -- Check only the package of the saved file (-p), not --workspace.
              check = { workspace = false },
            },
          },
        },
        dap = {
          adapter = require('rustaceanvim.config').get_codelldb_adapter(codelldb_path, liblldb_path),
        },
      }
    end,
  },
}
