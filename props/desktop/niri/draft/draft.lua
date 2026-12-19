-- draft コマンドの Neovim だけが読み込む。通常の ng と kitty の Neovim には影響しない。
-- :q と :wq でウィンドウを閉じると、オーバーレイから下書きのウィンドウが消え、次に開くまで下書きを使えなくなる。
-- そこで、どちらも保存してオーバーレイを隠すだけにする。本当に終了するときは :wqa を使う。

local function save_and_hide()
  pcall(vim.cmd, "silent update")
  pcall(vim.system, { "niri", "msg", "action", "close-overlay" })
end

-- ! 付き（:q! :wq!）も同じ動作にするため bang を受け付ける。
vim.api.nvim_create_user_command("DraftHide", save_and_hide, { bang = true })

for _, cmd in ipairs({ "q", "quit", "wq", "x", "xit" }) do
  vim.cmd(
    ("cnoreabbrev <expr> %s getcmdtype() ==# ':' && getcmdline() ==# '%s' ? 'DraftHide' : '%s'"):format(cmd, cmd, cmd)
  )
end
