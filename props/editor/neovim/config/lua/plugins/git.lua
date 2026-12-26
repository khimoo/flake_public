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
        lazy = false,
        keys = {
            { "<leader>gg", open_lazygit, desc = "Open LazyGit" },
        },
    },
    {
        "lewis6991/gitsigns.nvim",
        config = function()
            require("gitsigns").setup {
                signs = {
                    add          = { text = "┃" },
                    change       = { text = "┃" },
                    delete       = { text = "_" },
                    topdelete    = { text = "‾" },
                    changedelete = { text = "~" },
                    untracked    = { text = "┆" },
                },
                signs_staged = {
                    add          = { text = "┃" },
                    change       = { text = "┃" },
                    delete       = { text = "_" },
                    topdelete    = { text = "‾" },
                    changedelete = { text = "~" },
                    untracked    = { text = "┆" },
                },
                signs_staged_enable = true,
                signcolumn = true,  -- Toggle with `:Gitsigns toggle_signs`
                numhl      = false, -- Toggle with `:Gitsigns toggle_numhl`
                linehl     = false, -- Toggle with `:Gitsigns toggle_linehl`
                word_diff  = false, -- Toggle with `:Gitsigns toggle_word_diff`
                watch_gitdir = {
                    follow_files = true
                },
                auto_attach = true,
                attach_to_untracked = false,
                current_line_blame = false, -- Toggle with `:Gitsigns toggle_current_line_blame`
                current_line_blame_opts = {
                    virt_text = true,
                    virt_text_pos = "eol", -- "eol" | "overlay" | "right_align"
                    delay = 1000,
                    ignore_whitespace = false,
                    virt_text_priority = 100,
                    use_focus = true,
                },
                current_line_blame_formatter = "<author>, <author_time:%R> - <summary>",
                sign_priority = 6,
                update_debounce = 100,
                status_formatter = nil, -- Use default
                max_file_length = 40000, -- Disable if file is longer than this (in lines)
                preview_config = {
                    -- Options passed to nvim_open_win
                    border = "single",
                    style = "minimal",
                    relative = "cursor",
                    row = 0,
                    col = 1
                },
                on_attach = function(bufnr)
                    local gitsigns = require("gitsigns")

                    local function map(mode, l, r, opts)
                        opts = opts or {}
                        opts.buffer = bufnr
                        vim.keymap.set(mode, l, r, opts)
                    end

                    -- Navigation
                    map("n", "]c", function()
                        if vim.wo.diff then
                            vim.cmd.normal({"]c", bang = true})
                        else
                            gitsigns.nav_hunk("next")
                        end
                    end, {desc = "Go to next hunk"})

                    map("n", "[c", function()
                        if vim.wo.diff then
                            vim.cmd.normal({"[c", bang = true})
                        else
                            gitsigns.nav_hunk("prev")
                        end
                    end, {desc = "Go to previous hunk"})

                    -- Actions
                    map("n", "<leader>gs", gitsigns.stage_hunk, {desc = "Stage hunk"})
                    map("n", "<leader>gr", gitsigns.reset_hunk, {desc = "Reset hunk"})

                    map("v", "<leader>gs", function()
                        gitsigns.stage_hunk({ vim.fn.line("."), vim.fn.line("v") })
                    end, {desc = "Stage visual hunk"})

                    map("v", "<leader>gr", function()
                        gitsigns.reset_hunk({ vim.fn.line("."), vim.fn.line("v") })
                    end, {desc = "Reset visual hunk"})

                    map("n", "<leader>gS", gitsigns.stage_buffer, {desc = "Stage buffer"})
                    map("n", "<leader>gR", gitsigns.reset_buffer, {desc = "Reset buffer"})
                    map("n", "<leader>gp", gitsigns.preview_hunk, {desc = "Preview hunk"})
                    map("n", "<leader>gi", gitsigns.preview_hunk_inline, {desc = "Preview hunk inline"})

                    map("n", "<leader>gb", function()
                        gitsigns.blame_line({ full = true })
                    end, {desc = "Blame line"})

                    map("n", "<leader>gd", gitsigns.diffthis, {desc = "Diff this"})

                    map("n", "<leader>gD", function()
                        gitsigns.diffthis("~")
                    end, {desc = "Diff this against ~"})

                    map("n", "<leader>gQ", function() gitsigns.setqflist("all") end, {desc = "Set qflist with all changes"})
                    map("n", "<leader>gq", gitsigns.setqflist, {desc = "Set qflist with buffer changes"})

                    -- Toggles
                    map("n", "<leader>gtb", gitsigns.toggle_current_line_blame, {desc = "Toggle current line blame"})
                    map("n", "<leader>gtd", gitsigns.toggle_deleted, {desc = "Toggle deleted"})
                    map("n", "<leader>gtw", gitsigns.toggle_word_diff, {desc = "Toggle word diff"})

                    -- Text object
                    map({"o", "x"}, "ih", gitsigns.select_hunk, {desc = "Select hunk"})
                end

            }
        end,
    }
}