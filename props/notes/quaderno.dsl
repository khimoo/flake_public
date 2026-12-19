quaderno <= { unsafe("quaderno.home.nix"), failure_notify }
quaderno_exchange <= { unsafe("quaderno_exchange.home.nix"), quaderno }
serve_quaderno_archive <= { unsafe("serve_quaderno_archive.home.nix"), unsafe("serve_quaderno_archive.user.nix"), ssh_server }
use_quaderno_archive <= { unsafe("use_quaderno_archive.home.nix"), quaderno, find_home_server }
