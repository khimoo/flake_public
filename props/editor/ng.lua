-- ng（vim.g.ng を設定する GUI）で開いた Neovim だけの設定。
if not vim.g.ng then
  return {}
end

vim.opt.guifont = "PlemolJP Console NF:h15"
-- 端末用の OSC 52 をやめ、Neovim の OS clipboard provider (wl-copy / xclip) を使う。
vim.g.clipboard = nil

-- kitty の Ctrl+Shift+N と同じく、今の場所でもう 1 つウィンドウを開く。
-- niri-draft などが設定した SDL_APP_ID を継ぐと、その専用のウィンドウとして扱われるので外す。
vim.keymap.set({ "n", "x", "i", "t" }, "<C-S-n>", function()
  vim.system({ "env", "-u", "SDL_APP_ID", "ng", "." }, { detach = true, stdout = false, stderr = false })
end, { desc = "New ng window here" })

-- fcitx5 は IME のオン・オフの変化を D-Bus に通知しないので、打鍵のたびに問い合わせる。
-- blink は 1 打鍵で enabled を何度も呼ぶため、結果を短い間だけ使い回す。
local IME_CACHE_MS = 100
local has_fcitx5 = vim.fn.executable('fcitx5-remote') == 1
local ime_on, checked_at = false, -IME_CACHE_MS

local function is_ime_on()
  local now = vim.uv.now()
  if now - checked_at >= IME_CACHE_MS then
    -- 2 = IME オン、1 = オフ、0 = 入力先なし
    ime_on = vim.trim(vim.fn.system({ 'fcitx5-remote' })) == '2'
    checked_at = now
  end
  return ime_on
end

return {
  'saghen/blink.cmp',
  opts = {
    -- IME がオンの間は、日本語の入力と予測を IME に任せる。
    -- kitty では skkeleton が vim.b.completion で同じことをする。
    enabled = function()
      if not (has_fcitx5 and is_ime_on()) then return true end
      require('blink.cmp').hide()
      return false
    end,
  },
}
