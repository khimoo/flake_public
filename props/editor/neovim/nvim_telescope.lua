local function switch_project(path)
    if not path or vim.fn.isdirectory(path) ~= 1 then
        vim.notify("Project directory does not exist: " .. tostring(path), vim.log.levels.WARN)
        return
    end
    local dir = vim.fs.normalize(path)
    if dir ~= vim.fs.normalize(vim.fn.getcwd()) then
        vim.api.nvim_set_current_dir(dir)
    end
end

-- skkeletonがinsertenterで読み込まれることを前提に書いてる
return {
    {
        "nvim-telescope/telescope.nvim",
        dependencies = {
            "nvim-lua/plenary.nvim",
            "nvim-telescope/telescope-project.nvim",
        },
        config = function()
            local function open_with_trouble(...)
                require("trouble.sources.telescope").open(...)
            end

            require("telescope").setup {
                defaults = {
                    mappings = {
                        i = { ["<C-t>"] = open_with_trouble },
                        n = { ["<C-t>"] = open_with_trouble },
                    },
                },
                extensions = {
                    project = {
                        -- ~/sagyo/<repo>/.git (深さ2) と ~/sagyo/<dir>/<repo>/.git (深さ3) を拾う
                        base_dirs = {
                            { path = "~/sagyo", max_depth = 3 },
                        },
                        on_project_selected = function(prompt_bufnr)
                            local selected = require("telescope.actions.state").get_selected_entry(prompt_bufnr)
                            require("telescope.actions").close(prompt_bufnr)
                            if selected then
                                switch_project(selected.value)
                            end
                        end,
                    },
                },
            }
            require("telescope").load_extension("project")

            local builtin = require("telescope.builtin")
            vim.keymap.set("n", "<leader>ff", builtin.find_files, { desc = "Find files" })
            vim.keymap.set("n", "<leader>fg", builtin.live_grep, { desc = "Live grep" })
            vim.keymap.set("n", "<leader>fb", builtin.buffers, { desc = "Buffers" })
            vim.keymap.set("n", "<leader>fh", builtin.help_tags, { desc = "Help tags" })
            vim.keymap.set("n", "<leader>fs", builtin.lsp_document_symbols, { desc = "Document symbols" })
            vim.keymap.set("n", "<leader>fS", builtin.lsp_workspace_symbols, { desc = "Workspace symbols" })
            vim.keymap.set("n", "<leader>fo", builtin.oldfiles, { desc = "Recent files" })
            vim.keymap.set("n", "<leader>ft", ":Telescope<CR>", { desc = "Telescope commands" })
            vim.keymap.set("n", "<leader>p", function()
                require("telescope").extensions.project.project({})
            end, { desc = "Projects (~/sagyo)" })
        end
    },
}
