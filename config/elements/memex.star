# memex（Obsidian の vault）。同期と Obsidian の仕組みは flake input の memex-nix が持ち、
# ここは場所と、目的（memex_sync、obsidian）が寄与した選択を渡す。
requires = ["dotfiles_mode"]

_VAULT_URL = "git@github.com:khimoo/memex.git"
_SKELETON_URL = "git@github.com:khimoo/memex-nix.git"

def _skeleton_checkout(user):
    return user.home + "/sagyo/memex-nix"

def user_config(user, incoming, dotfiles_mode):
    sync = any([w.value.get("sync", False) for w in incoming])
    obsidian = any([w.value.get("obsidian", False) for w in incoming])
    root = user.home + "/sagyo/memex"
    return {
        "home_imports": [module("memex-nix", "homeModules.memex")],
        "home": {
            "services.memex.enable": True,
            # vault のフォルダは clone が用意する。true にすると clone より先に空のフォルダを作る。
            "services.memex.initializeVault": False,
            "services.memex.vaultDir": root,
            "services.memex.skeletonLinkSource": user.home + "/" + dotfiles_mode.links_rel + "/memex",
            "services.memex.sync.enable": sync,
            "services.memex.sync.autoSync": sync,
            "services.memex.obsidian.enable": obsidian,
        },
    }

def writes(user, private_repos, secrets, dotfiles_mode):
    return [
        write(
            dotfiles_mode,
            name = "memex",
            label = "Memex",
            store = pkg("memex-vault-skeleton"),
            checkout_root = _skeleton_checkout(user),
            checkout_rel = "skeleton",
        ),
        write(private_repos, {"url": _VAULT_URL, "dest": user.home + "/sagyo/memex"}),
        write(private_repos, {"url": _SKELETON_URL, "dest": _skeleton_checkout(user)}),
        write(secrets, private_repos.github_secret),
    ]
