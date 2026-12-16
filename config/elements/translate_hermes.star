requires = ["hermes_agent", "gpu_queue"]

def writes(gpu_queue):
    llama = repoPkgWith("packages/llama-cpp-vulkan", {})
    server = script("plamo-server", concat(
        "exec ", llama, '/bin/llama-server -m "$HOME/.local/share/plamo/plamo-3-translate-8b-Q4_K_M.gguf"',
        " -c 2048 -np 1 --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port 18080",
        " --alias plamo-3-translate --jinja --no-prefill-assistant\n",
    ))
    return [write(gpu_queue, server = server)]

def user_config():
    plugin = repoPath("packages/plamo-translate")
    python = pkgWithPackages("python3", ["ruamel-yaml"])
    return {"home": {
        ("home", "file", ".hermes/plugins/plamo-translate", "source"): plugin,
        "home.activation.plamoTranslate": activation(["linkGeneration"], concat(
            'if [ -z "${DRY_RUN_CMD:-}" ]; then\n  ', python, "/bin/python3 ", plugin,
            '/configure.py "$HOME/.hermes/config.yaml"\nfi\n',
        )),
    }}
