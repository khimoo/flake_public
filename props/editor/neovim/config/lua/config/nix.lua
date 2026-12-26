-- Home Manager が生成する、機能ごとの spec のファイルと値（props/editor/neovim/neovim.home.nix）。
-- 生成物がない環境（Home Manager の適用前など）では空になり、lua/plugins/ だけを読み込む。
local path = vim.fn.stdpath("data") .. "/nix/features.lua"
local generated = vim.uv.fs_stat(path) and dofile(path) or {}

-- Dev モード ON なら ~/.config/nvim は checkout を指すので、機能の spec も同じ checkout から読む。
local function checkout_root()
  local config_dir = vim.uv.fs_realpath(vim.fn.stdpath("config")) or ""
  local suffix = "/" .. (generated.config_rel or "")
  return generated.config_rel and vim.endswith(config_dir, suffix) and config_dir:sub(1, -#suffix - 1) or nil
end

local checkout = checkout_root()

return {
  ---@type { name: string, path: string }[]
  specs = vim.tbl_map(function(spec)
    return {
      name = spec.checkout_rel,
      path = checkout and checkout .. "/" .. spec.checkout_rel or spec.store,
    }
  end, generated.specs or {}),
  data = generated.data or {},
}
