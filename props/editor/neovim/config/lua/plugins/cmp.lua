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
  {
    'saghen/blink.cmp',
    version = '*',
    opts = {
      -- IME がオンの間は、日本語の入力と予測を IME に任せる。
      -- kitty では skkeleton が vim.b.completion で同じことをする。
      enabled = function()
        if not (vim.g.ng and has_fcitx5 and is_ime_on()) then return true end
        require('blink.cmp').hide()
        return false
      end,
      keymap = {
        preset = 'default',
        -- default preset:
        -- <C-space>: 補完メニューを手動で開く / ドキュメント表示トグル
        -- <C-y>: 候補を確定
        -- <C-e>: 補完をキャンセル
        -- <C-n> / <C-p>: 次/前の候補
        -- <C-b> / <C-f>: ドキュメントをスクロール
        -- <C-k>: シグネチャヘルプ表示トグル
        -- <Tab> / <S-Tab>: スニペットの次/前のプレースホルダ

        -- kitty keyboard protocol 対応端末でのみ届く。非対応環境では <C-y> がそのまま残る
        ['<C-CR>'] = { 'select_and_accept', 'fallback' },
      },
      completion = {
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
        },
        ghost_text = {
          enabled = true,
        },
      },
      signature = {
        enabled = true,
      },
      cmdline = {
        enabled = true,
      },
      sources = {
        default = { 'lsp', 'path', 'snippets', 'buffer' },
      },
    },
  },
}
