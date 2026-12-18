quaderno <= { unsafe("quaderno.nix"), failure_notify }
quaderno_exchange <= { unsafe("quaderno_exchange.nix"), quaderno }
serve_quaderno_archive <= { unsafe("serve_quaderno_archive.nix"), ssh_server }
use_quaderno_archive <= { unsafe("use_quaderno_archive.nix"), quaderno, find_home_server }
