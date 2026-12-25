local map = vim.keymap.set

-- 検索ハイライト解除
map("n", "<Esc><Esc>", ":nohlsearch<CR>", { silent = true })

-- ビジュアルモード: レジスタを汚さない d / p
map("x", "d", '"_d', { noremap = true })
map("x", "p", '"_dP', { noremap = true })

-- kitty keyboard protocol 対応端末でのみ届く。非対応環境では <C-w> がそのまま残る
map("i", "<C-BS>", "<C-w>")

-- treesitter のノード単位選択。Neovim 0.12 組み込みの an / in (:h v_an) へ
-- 旧 nvim-treesitter-textsubjects のキーを割り当て直したもの。
-- 組み込みは構文木のノードを素直に辿るので、同じ範囲を取るのに連打回数が増えることがある。
map("x", ".", "an", { remap = true })
map("x", ";", "an", { remap = true })
map("x", "i;", "in", { remap = true })

-- 表示行移動
map("n", "k", "gk", { noremap = true })
map("n", "gk", "k", { noremap = true })
map("n", "j", "gj", { noremap = true })
map("n", "gj", "j", { noremap = true })

-- kitty の Ctrl+Shift+N と同じく、今の場所でもう 1 つウィンドウを開く。
-- draft などが設定した SDL_APP_ID を継ぐと、その専用のウィンドウとして扱われるので外す。
if vim.g.ng then
    map({ "n", "x", "i", "t" }, "<C-S-n>", function()
        vim.system({ "env", "-u", "SDL_APP_ID", "ng", "." }, { detach = true, stdout = false, stderr = false })
    end, { desc = "New ng window here" })
end
