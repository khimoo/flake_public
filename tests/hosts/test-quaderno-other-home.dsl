backup_dir(test-quaderno-other-home) = "/home/another-user"
# @backup のマウント元。このfixtureの止め方はアーカイブのパスなので、device の値は評価されない。
data_device(test-quaderno-other-home) = "/dev/disk/by-label/nixos"
quaderno_archive(test-quaderno-other-home) = "quaderno"

select {
  ssh_server(test-quaderno-other-home)
  serve_quaderno_archive(test-quaderno-other-home, test)
}