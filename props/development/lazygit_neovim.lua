-- lazygit_edit* は lazygit_neovim.home.nix の lazygit の設定が --remote-expr で呼ぶ。
local lazygit_win = nil
local lazygit_buf = nil

local function hide_lazygit()
    if lazygit_win and vim.api.nvim_win_is_valid(lazygit_win) then
        vim.api.nvim_win_close(lazygit_win, true)
    end
    lazygit_win = nil
end

local function close_lazygit()
    hide_lazygit()
    if lazygit_buf and vim.api.nvim_buf_is_valid(lazygit_buf) then
        vim.api.nvim_buf_delete(lazygit_buf, { force = true })
    end
    lazygit_buf = nil
end

local function open_lazygit_win(buf)
    local width = math.floor(vim.o.columns * 0.9)
    local height = math.floor(vim.o.lines * 0.9)
    local row = math.floor((vim.o.lines - height) / 2)
    local col = math.floor((vim.o.columns - width) / 2)

    lazygit_win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = height,
        row = row,
        col = col,
        style = "minimal",
        border = "rounded",
    })
    vim.cmd.startinsert()
end

local function open_lazygit()
    if lazygit_win and vim.api.nvim_win_is_valid(lazygit_win) then
        vim.api.nvim_set_current_win(lazygit_win)
        vim.cmd.startinsert()
        return
    end

    if lazygit_buf and vim.api.nvim_buf_is_valid(lazygit_buf) then
        open_lazygit_win(lazygit_buf)
        return
    end

    lazygit_buf = vim.api.nvim_create_buf(false, true)
    open_lazygit_win(lazygit_buf)

    vim.fn.jobstart({ "lazygit" }, {
        term = true,
        on_exit = function()
            vim.schedule(close_lazygit)
        end,
    })
end

local function has_tracked_diff(file)
    local tracked = vim.system({ "git", "ls-files", "--error-unmatch", "--", file }):wait()
    if tracked.code ~= 0 then
        return false
    end
    local status = vim.system({ "git", "status", "--porcelain", "--", file }):wait()
    return status.code == 0 and vim.trim(status.stdout or "") ~= ""
end

_G.lazygit_edit = function(file)
    vim.schedule(function()
        vim.cmd.stopinsert()
        hide_lazygit()
        if file and file ~= "" then
            if has_tracked_diff(file) then
                vim.cmd("DiffviewOpen --selected-file=" .. vim.fn.fnameescape(file))
            else
                vim.cmd("edit " .. vim.fn.fnameescape(file))
            end
        end
    end)
    return ""
end

_G.lazygit_edit_at_line = function(file, line)
    vim.schedule(function()
        vim.cmd.stopinsert()
        hide_lazygit()
        if file and file ~= "" then
            local target = tonumber(line)
            if target then
                vim.cmd("edit +" .. target .. " " .. vim.fn.fnameescape(file))
            else
                vim.cmd("edit " .. vim.fn.fnameescape(file))
            end
        end
    end)
    return ""
end

_G.lazygit_edit_commit_file = function(from, to, file)
    vim.schedule(function()
        vim.cmd.stopinsert()
        hide_lazygit()
        if from and from ~= "" and to and to ~= "" then
            local check = vim.system({ "git", "rev-parse", "--verify", from .. "^" }):wait()
            local base = check.code == 0 and (from .. "^") or "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
            local cmd = "DiffviewOpen " .. base .. ".." .. to
            if file and file ~= "" then
                cmd = cmd .. " --selected-file=" .. vim.fn.fnameescape(file)
            end
            vim.cmd(cmd)
        elseif file and file ~= "" then
            vim.cmd("edit " .. vim.fn.fnameescape(file))
        end
    end)
    return ""
end

return {
    {
        "sindrets/diffview.nvim",
        keys = {
            { "<leader>gg", open_lazygit, desc = "Open LazyGit" },
        },
    },
}
