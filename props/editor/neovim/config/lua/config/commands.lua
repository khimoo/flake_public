-- tempname() は Neovim の終了時に消えるので使わない。
vim.api.nvim_create_user_command("Draft", function()
    local name = ("%s/draft-%s-%d.md"):format(vim.env.TMPDIR or "/tmp", os.date("%Y%m%d-%H%M%S"), vim.fn.getpid())
    vim.cmd.edit(vim.fn.fnameescape(name))
end, { desc = "一時 Markdown ファイルを開く" })
