local rustowl = require("config.nix").data.rustowl

return {
  name = 'rustowl',
  dir = rustowl.plugin,
  ft = 'rust',
  opts = {
    client = { cmd = { rustowl.command } },
    -- rustowl starts a full `cargo check --workspace` (nightly, target/owl) as soon
    -- as the server starts, so only start it on demand via <leader>lo.
    auto_attach = false,
    auto_enable = false,
    idle_time = 500,
  },
  keys = {
    {
      '<leader>lo',
      function()
        -- Start the server, or attach this buffer to the running one, then toggle.
        require('rustowl.lsp').start()
        require('rustowl').toggle()
      end,
      desc = 'RustOwl toggle (starts the server on first use)',
    },
  },
  config = function(_, opts)
    require('rustowl').setup(opts)
    require('plugins.lang.rustowl-hover').setup()
  end,
}
