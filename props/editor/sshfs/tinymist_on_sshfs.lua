-- sshfs 上の文書だけ、tinymist の PDF 出力先を手元の tmpfs に移す。
-- 理由は docs/howtouse/neovim/lang-typst.md の「設計」にある。
local condition = require("config.nix").data.tinymist_on_sshfs

---@param dir string
---@return boolean
local function on_sshfs(dir)
  local result = vim.system({ condition.findmnt, "-n", "-o", "FSTYPE", "-T", dir }, { text = true }):wait()
  return result.code == 0 and vim.trim(result.stdout) == condition.fsType
end

---@param root string tinymist のプロジェクトルート
---@return string|nil tinymist の outputPath。sshfs の上でなければ nil
local function output_path(root)
  local runtime = vim.env.XDG_RUNTIME_DIR
  if not runtime or not on_sshfs(root) then
    return nil
  end
  return runtime .. "/typst-out/" .. vim.fs.basename(root) .. "/$dir/$name"
end

return {
  "neovim/nvim-lspconfig",
  opts = {
    servers = {
      tinymist = {
        before_init = function(_, config)
          local root = config.root_dir or vim.fs.dirname(vim.api.nvim_buf_get_name(0))
          config.settings.outputPath = output_path(root)
        end,
      },
    },
  },
}
