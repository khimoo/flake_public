-- ng-remote コマンドの Neovim だけが読み込む。通常の ng と kitty の Neovim には影響しない。
-- sshfs（FUSE）上ではリモート側の書き換えで inotify が発火しないため、非同期の fs_stat で
-- 開いているバッファの更新時刻を定期確認し、変更があれば :checktime で読み直す。

local POLL_INTERVAL_MS = 1000

local group = vim.api.nvim_create_augroup("NgRemoteAutoRead", { clear = true })
---@type table<integer, string>
local last_stat = {}
---@type table<integer, boolean>
local in_flight = {}
---@type table<integer, boolean>
local reloaded = {}

local function stat_sig(stat)
  return ("%d:%d:%d"):format(stat.mtime.sec, stat.mtime.nsec or 0, stat.size)
end

local function is_watchable_buf(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
    return false
  end
  -- autoread はグローバル・ローカル兼用。グローバルだけ設定した場合 vim.bo[].autoread は nil を返すため、
  -- 実効値を getbufvar で読む。
  if vim.bo[bufnr].buftype ~= "" or vim.fn.getbufvar(bufnr, "&autoread") ~= 1 then
    return false
  end
  return vim.api.nvim_buf_get_name(bufnr) ~= ""
end

-- exportPdf = "onSave" でも再読み込み後に PDF が更新されるよう tinymist へ保存通知を送る。
local function notify_saved(bufnr)
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "tinymist" })) do
    client:notify("textDocument/didSave", {
      textDocument = { uri = vim.uri_from_bufnr(bufnr) },
    })
  end
end

-- :checktime で読み直し、読み直されなかったら :edit で読み直す。
-- sshfs の mtime は秒単位で、Neovim は 1 秒以内の mtime 差を「変更なし」とみなすため、
-- 前回から 1 秒後の書き換えは :checktime だけでは取りこぼす。
local function reload_buf(bufnr)
  reloaded[bufnr] = nil
  pcall(vim.cmd.checktime, bufnr)
  if reloaded[bufnr] or not is_watchable_buf(bufnr) or vim.bo[bufnr].modified then
    return
  end
  local ok = pcall(vim.api.nvim_buf_call, bufnr, function()
    local view = vim.fn.winsaveview()
    vim.cmd("silent edit")
    vim.fn.winrestview(view)
  end)
  if ok then
    notify_saved(bufnr)
  end
end

local function can_reload_now()
  local mode = vim.api.nvim_get_mode()
  if mode.blocking then
    return false
  end
  return mode.mode:match("^[nvV\22]") ~= nil
end

local function record_stat(bufnr)
  if not is_watchable_buf(bufnr) then
    return
  end
  local path = vim.api.nvim_buf_get_name(bufnr)
  vim.uv.fs_stat(path, function(err, stat)
    if err or not stat then
      return
    end
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        last_stat[bufnr] = stat_sig(stat)
      end
    end)
  end)
end

local function check_buf(bufnr)
  if in_flight[bufnr] or not is_watchable_buf(bufnr) or vim.bo[bufnr].modified then
    return
  end
  local path = vim.api.nvim_buf_get_name(bufnr)
  in_flight[bufnr] = true
  vim.uv.fs_stat(path, function(err, stat)
    vim.schedule(function()
      in_flight[bufnr] = nil
      if err or not stat or not is_watchable_buf(bufnr) then
        return
      end
      local sig = stat_sig(stat)
      local prev = last_stat[bufnr]
      if prev == nil then
        last_stat[bufnr] = sig
        if can_reload_now() and not vim.bo[bufnr].modified then
          pcall(vim.cmd.checktime, bufnr)
        end
        return
      end
      if sig ~= prev then
        if not can_reload_now() or vim.bo[bufnr].modified then
          return
        end
        last_stat[bufnr] = sig
        reload_buf(bufnr)
      end
    end)
  end)
end

vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost" }, {
  group = group,
  callback = function(args)
    record_stat(args.buf)
  end,
})

vim.api.nvim_create_autocmd("FileChangedShellPost", {
  group = group,
  callback = function(args)
    reloaded[args.buf] = true
    record_stat(args.buf)
    notify_saved(args.buf)
  end,
})

vim.api.nvim_create_autocmd({ "BufUnload", "BufWipeout" }, {
  group = group,
  callback = function(args)
    last_stat[args.buf] = nil
    in_flight[args.buf] = nil
    reloaded[args.buf] = nil
  end,
})

for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
  record_stat(bufnr)
end

local timer = vim.uv.new_timer()
if timer then
  timer:start(
    POLL_INTERVAL_MS,
    POLL_INTERVAL_MS,
    vim.schedule_wrap(function()
      if not can_reload_now() then
        return
      end
      for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
        check_buf(bufnr)
      end
    end)
  )

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    once = true,
    callback = function()
      if not timer:is_closing() then
        timer:stop()
        timer:close()
      end
    end,
  })
end
