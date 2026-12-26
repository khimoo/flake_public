local function setup_keymaps()
  vim.api.nvim_create_autocmd("LspAttach", {
    callback = function(ev)
      local buf = ev.buf
      local prefix = "<leader>l"

      local function bmap(mode, lhs, func, desc)
        vim.keymap.set(mode, lhs, func, { buffer = buf, desc = "LSP: " .. desc })
      end

      -- 頻出操作: プレフィックスなし (デファクトスタンダード)
      bmap("n", "gD", vim.lsp.buf.declaration, "Go to declaration")
      bmap("n", "gd", vim.lsp.buf.definition, "Go to definition")
      bmap("n", "gi", vim.lsp.buf.implementation, "Go to implementation")
      -- gr* は Neovim 0.11+ のデフォルト (grr=references, grn=rename, gra=code_action)
      bmap("n", "K", vim.lsp.buf.hover, "Hover documentation")
      bmap("n", "<C-s>", vim.lsp.buf.signature_help, "Signature help")
      bmap("n", "[d", function() vim.diagnostic.jump({ count = -1 }) end, "Previous diagnostic")
      bmap("n", "]d", function() vim.diagnostic.jump({ count = 1 }) end, "Next diagnostic")

      -- 低頻度操作: <leader>l プレフィックス付き
      local function nmap(suffix, func, desc)
        vim.keymap.set("n", prefix .. suffix, func, { buffer = buf, desc = "LSP: " .. desc })
      end
      local function vmap(suffix, func, desc)
        vim.keymap.set("v", prefix .. suffix, func, { buffer = buf, desc = "LSP: " .. desc })
      end

      nmap("wa", vim.lsp.buf.add_workspace_folder, "Add workspace folder")
      nmap("wr", vim.lsp.buf.remove_workspace_folder, "Remove workspace folder")
      nmap("wl", function() print(vim.inspect(vim.lsp.buf.list_workspace_folders())) end, "List workspace folders")

      nmap("D", vim.lsp.buf.type_definition, "Go to type definition")
      nmap("rn", vim.lsp.buf.rename, "Rename symbol")
      nmap("ca", vim.lsp.buf.code_action, "Code action")
      nmap("F", function() vim.lsp.buf.format({ bufnr = buf, async = true }) end, "Format buffer")

      vmap("ca", vim.lsp.buf.range_code_action or vim.lsp.buf.code_action, "Range code action")

      nmap("dl", vim.diagnostic.open_float, "Open diagnostic float")

      if pcall(require, "which-key") then
        local wk = require("which-key")
        wk.add({
          { prefix, buffer = buf, group = "LSP" },
          { prefix .. "w", buffer = buf, group = "Workspace" },
          { prefix .. "r", buffer = buf, group = "Rename/References" },
          { prefix .. "c", buffer = buf, group = "Code Action" },
        })
      end
    end,
  })
end

local function setup_diagnostics()
  vim.diagnostic.config({
    underline = true,
    virtual_text = false,
    signs = true,
    severity_sort = true,
    update_in_insert = true,
  })

  vim.o.updatetime = 250

  vim.api.nvim_create_autocmd("CursorHold", {
    pattern = "*",
    callback = function()
      vim.diagnostic.open_float({
        focus = false,
        source = true,
      })
    end,
  })
end

return {
  {
    "neovim/nvim-lspconfig",
    dependencies = {
      "saghen/blink.cmp",
      {
        "folke/lazydev.nvim",
        ft = "lua", -- Luaファイルのみで起動
        opts = {
          library = {
            -- Neovimのプラグイン開発や設定に便利な型定義を読み込む
            { path = "${3rd}/luv/library", words = { "vim%.uv" } },
            -- lazy.nvimの型定義も読み込む場合
            { path = "lazy.nvim",          words = { "LazyVim" } },
          },
        },
      },
    },
    -- opts.servers に各言語モジュール (lang/<x>/) から設定を追加できる。
    -- 同じ "neovim/nvim-lspconfig" spec を別ファイルで宣言して
    -- opts.servers.<name> = {...} を書けば lazy.nvim が deep-merge する。
    opts = {
      servers = {
        -- tinymist は lang/typst/lsp.lua で宣言する。
        nil_ls = {
          settings = {
            ['nil'] = { formatting = { command = { "nixfmt" } } },
          },
        },
      },
    },
    config = function(_, opts)
      setup_keymaps()
      setup_diagnostics()

      local capabilities = require('blink.cmp').get_lsp_capabilities()

      -- Nix 生成ファイルから有効化対象のサーバー一覧を取得
      -- (生成元・リスト定義: props/editor/neovim/nvim_lsp.home.nix)
      local servers = require("config.nix").data.nvim_lsp.servers
      local overrides = opts.servers or {}

      for _, name in ipairs(servers) do
        local server_config = vim.tbl_deep_extend(
          "force",
          { capabilities = capabilities },
          overrides[name] or {}
        )
        vim.lsp.config(name, server_config)
        vim.lsp.enable(name)
      end
    end,
  },
}
