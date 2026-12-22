service_host(builds) = test-remote-build-self
service_user(builds) = test
architecture(test-remote-build-self) = "x86_64-linux"
build_features(test-remote-build-self) = ["benchmark", "big-parallel"]
local_builds(test-remote-build-self) = false

select {
  remote_build(test-remote-build-self, test)
}
