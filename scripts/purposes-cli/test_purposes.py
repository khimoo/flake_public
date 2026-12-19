import unittest

import purposes as p


def element(name, *, file=..., location=None, kind="", virtual=False, role=False, needs=(), requires=(), reads=(),
            writes=()):
    return name, {
        "file": None if virtual else ("props/%s.nix" % name if file is ... else file),
        "location": None if virtual else (location or "props/rules.dsl:1:1"),
        "kind": kind, "virtual": virtual, "role": role, "needs": list(needs), "requires": list(requires),
        "reads": list(reads), "writes": list(writes),
    }


VIRTUAL = dict(element(n, virtual=True) for n in ("host", "user", "machines", "owner", "roles"))


def elements(*items):
    return {**VIRTUAL, **dict(items)}


def host(users, machine="", system="x86_64-linux", file="hosts/h/default.nix"):
    return {"system": system, "machine": machine, "file": file,
            "users": [{"name": n, "purposes": ps} for n, ps in users]}


class Derive(unittest.TestCase):
    def test_each_user_gets_the_elements_its_own_purposes_derive(self):
        es = elements(
            element("m", kind="machine", requires=["base"]),
            element("a", requires=["only_a"]),
            element("base"), element("only_a"), element("b"))
        h = host([("alice", ["a"]), ("bob", ["b"])], machine="m")
        alice = p.derive(es, p.user_axioms(h, h["users"][0]))
        bob = p.derive(es, p.user_axioms(h, h["users"][1]))
        self.assertEqual(sorted(alice), ["a", "base", "m", "only_a"])
        self.assertEqual(sorted(bob), ["b", "base", "m"])
        self.assertEqual(alice["only_a"], {"rule": "requires", "from": ["a"]})
        self.assertEqual(bob["m"], {"axiom": "machine"})
        self.assertEqual(p.generated(es, h), {"a", "b", "base", "m", "only_a"})

    def test_the_shortest_explanation_wins(self):
        es = elements(
            element("p", requires=["tools"]), element("q", requires=["editor"]),
            element("tools", requires=["editor"]), element("editor"))
        reasons = p.derive(es, {"p": "purposes", "q": "purposes"})
        self.assertEqual(reasons["editor"], {"rule": "requires", "from": ["q"]})
        self.assertEqual(p.derive(es, {"p": "purposes"})["editor"], {"rule": "requires", "from": ["tools"]})

    def test_distinct_ground_calls_of_one_rule_are_separate_names(self):
        es = elements(
            element("a", requires=['tagged("x")']), element("b", requires=['tagged("y")']),
            element('tagged("x")', file=None), element('tagged("y")', file=None))
        reasons = p.derive(es, {"a": "purposes", "b": "purposes"})
        self.assertEqual(reasons['tagged("x")'], {"rule": "requires", "from": ["a"]})
        self.assertEqual(reasons['tagged("y")'], {"rule": "requires", "from": ["b"]})


class Why(unittest.TestCase):
    es = elements(element("p", requires=["shared"], location="props/p.dsl:2:1"), element("shared"))
    hosts = {"h": host([("alice", ["p"]), ("bob", ["p"])])}
    plan = {"elements": {}, "users": {
        "alice": {"elements": {"shared": {"home": {'["home","file","alice","text"]': "value"}}}},
        "bob": {"elements": {"shared": {"home": [{"path": ["home", "file", "bob", "text"], "value": "value"}]}}},
    }}

    def test_why_prints_the_rule_chain_and_labels_options_shared_across_users(self):
        self.assertEqual(p.why(self.es, self.hosts, self.plan, "h", "alice", "shared"), "\n".join([
            "shared  (requires of p at props/p.dsl:2:1)",
            "  p  (axiom: purposes in hosts/h/default.nix)",
            "  host-wide options (all users):",
            "    home:home.file.alice.text",
            "    home:home.file.bob.text",
        ]) + "\n")

    def test_why_says_when_the_element_is_not_true(self):
        self.assertEqual(p.why(self.es, self.hosts, self.plan, "h", "alice", "other"),
                         "other is not true for alice on h\n")

    def test_why_rejects_an_unknown_user(self):
        with self.assertRaisesRegex(p.Failure, 'no user "carol"'):
            p.why(self.es, self.hosts, self.plan, "h", "carol", "shared")


class Explain(unittest.TestCase):
    def test_explain_lists_readers_writers_and_options(self):
        es = elements(
            element("p", requires=["sink"], reads=["src"], writes=["sink"]),
            element("src"), element("sink", reads=["host"], location="props/sinks/sinks.dsl:4:1"),
            element("kvm", kind="machine_fact"),
            element("vm", needs=["kvm"]))
        plan = {"elements": {"sink": {"nixos": {"services.sink.enable": True}}}, "users": {}}
        out = p.explain(es, {"h": host([("u", ["p"])])}, plan, "h", "sink")
        self.assertEqual(out, "\n".join([
            "sink (props/sink.nix)",
            "  rule at:        props/sinks/sinks.dsl:4:1",
            "  generated on h: true",
            "  read by:        ",
            "  written by:     p",
            "  required by:    p",
            "  needed by:      ",
            "  needs:          ",
            "  writes to:      ",
            "  sets options:   nixos:services.sink.enable",
        ]) + "\n")
        self.assertIn("needed by:      vm", p.explain(es, {"h": host([("u", ["p"])])}, plan, "h", "kvm"))
        self.assertIn("read by:        sink", p.explain(es, {"h": host([("u", ["p"])])}, plan, "h", "host"))

    def test_explain_names_the_rule_of_a_call_without_a_file(self):
        es = elements(element('tagged("x")', file=None, location="props/tags.dsl:3:1"))
        out = p.explain(es, {"h": host([])}, {}, "h", 'tagged("x")')
        self.assertTrue(out.startswith('tagged("x") (props/tags.dsl:3:1)\n  rule at:        props/tags.dsl:3:1\n'))

    def test_explain_rejects_an_unknown_element(self):
        with self.assertRaisesRegex(p.Failure, "unknown element"):
            p.explain(elements(), {"h": host([])}, {}, "h", "nope")


class Affected(unittest.TestCase):
    es = elements(
        element("a"), element("reads_a", reads=["a"]), element("sink", reads=[]),
        element("writes", writes=["sink"]), element("unrelated", reads=["host"]),
        element("uses_pkg"), element("uses_path"))
    sources = {
        "a": ("props/a.nix", "{ }"),
        "uses_pkg": ("props/dev/uses_pkg.nix",
                     "{ pkgs }: { home = { }: { home.packages = [ (pkgs.callPackage ../../packages/foo { }) ]; }; }"),
        "uses_path": ("props/dev/uses_path.nix", "{ nixos = { }: { imports = [ ../../modules/bar.nix ]; }; }"),
    }
    host_files = {"hosts/h/default.nix"}

    def test_affected_covers_readers_and_write_targets_only(self):
        for paths, want in [
            (["props/a.nix"], ["a", "reads_a"]),
            (["props/writes.nix"], ["sink", "writes"]),
            (["hosts/h/default.nix"], ["host", "machines", "roles", "unrelated", "user"]),
            (["hosts/owner.nix"], ["owner"]),
            (["packages/foo/default.nix"], ["uses_pkg"]),
            (["modules/bar.nix"], ["uses_path"]),
            (["docs/x.md"], []),
            (["README.md"], []),
            (["lib/purpose-config.nix"], [p.ALL]),
            (["props/a.dsl"], [p.ALL]),
            (["props/a.nix", "props/dev/dev.dsl"], [p.ALL]),
        ]:
            with self.subTest(paths=paths):
                self.assertEqual(p.affected(self.es, self.sources, paths, self.host_files), want)

    def test_affected_follows_the_file_a_rule_names_not_the_rule_name(self):
        es = elements(element("a", file="props/x/impl.nix"), element("reads_a", reads=["a"]))
        self.assertEqual(p.affected(es, {}, ["props/x/impl.nix"], set()), ["a", "reads_a"])
        # A file no rule names reaches no element by its name, so every check runs.
        self.assertEqual(p.affected(es, {}, ["props/x/a.nix"], set()), [p.ALL])

    def test_affected_tells_components_of_one_basename_apart(self):
        es = elements(element("alpha", file="props/alpha/component.nix"),
                      element("beta", file="props/beta/component.nix"), element("reads_beta", reads=["beta"]))
        self.assertEqual(p.affected(es, {}, ["props/beta/component.nix"], set()), ["beta", "reads_beta"])

    def test_affected_hosts_are_those_where_a_name_is_true(self):
        es = elements(element("a"), element("unrelated"))
        hosts = {"h": host([("u", ["a"])]), "i": host([("u", [])])}
        for names, want in [(["a"], ["h"]), (["unrelated"], []), (["host"], ["h", "i"]), ([p.ALL], ["h", "i"])]:
            with self.subTest(names=names):
                self.assertEqual(p.affected_hosts(es, hosts, names), want)

    def test_affected_reaches_readers_of_roles_when_an_element_leading_to_a_role_changes(self):
        es = elements(
            element("serve", role=True), element("server", requires=["serve"]),
            element("client", reads=["roles"]), element("unrelated", reads=["host"]))
        self.assertEqual(p.affected(es, {}, ["props/server.nix"], set()), ["client", "roles", "server"])
        self.assertEqual(p.affected(es, {}, ["props/unrelated.nix", "hosts/owner.nix"], set()),
                         ["owner", "unrelated"])
        hosts = {"a": host([("u", ["server"])]), "b": host([("u", ["client"])])}
        self.assertEqual(p.affected_hosts(es, hosts, ["client", "roles", "server"]), ["a", "b"])


class Graph(unittest.TestCase):
    def test_nodes_are_the_users_elements_with_their_roles_and_edges(self):
        es = elements(
            element("m", kind="machine", requires=["fact"]),
            element("fact", kind="machine_fact"),
            element("p", requires=["q"], reads=["src"], writes=["sink"]),
            element("q", reads=["host"]), element("src"), element("sink"))
        hosts = {"h": host([("u", ["p"])], machine="m")}
        g = p.graph_hosts(es, hosts, {"h": {"users": {}}})
        u = g[0]["users"][0]
        self.assertEqual({n["id"]: n["role"] for n in u["nodes"]}, {"m": "machine", "fact": "fact", "p": "purpose", "q": ""})
        self.assertEqual([(e["from"], e["to"], e["kind"]) for e in u["edges"] if e["from"] == "p"],
                         [("p", "q", "requires"), ("p", "src", "reads"), ("p", "sink", "writes")])

    def test_nixos_settings_per_host_and_home_settings_per_user(self):
        es = elements(element("p"))
        plan = {
            "elements": {"p": {"nixos_imports": [{"$path": "/repo/hosts/hardware.nix"}],
                               "nixos": [{"path": ["boot", "foo"], "value": True}]}},
            "users": {"u": {"elements": {"p": {"home": [
                {"path": ["home", "packages"], "value": [{"$drv": "/nix/store/x-git"}]},
                {"path": ["programs", "neovim", "extraLuaPackages"], "value": {"$function": True}},
                {"path": ["home", "file", ".local/x.desktop", "text"], "value": "x"},
                {"path": ["home", "packages"], "op": "member", "value": {"ref": "pkgs.jq"}}]}}}},
        }
        g = p.graph_hosts(es, {"h": host([("u", ["p"])])}, {"h": plan})[0]
        self.assertEqual(g["nixos"]["p"], [
            {"path": "import", "value": 'path("/repo/hosts/hardware.nix")'},
            {"path": "boot.foo", "value": "True"}])
        home = [(s["path"], s["value"]) for s in g["users"][0]["nodes"][0]["home"]]
        self.assertEqual(home, [("home.packages", '[drv("/nix/store/x-git")]'),
                                ("programs.neovim.extraLuaPackages", "function(True)"),
                                ('home.file.".local/x.desktop".text', '"x"'),
                                ("home.packages", "pkgs.jq")])

    def test_long_and_multiline_values_are_written_one_item_per_line(self):
        long = "あ" * 90
        self.assertEqual(p.display([long]), '[\n  "' + long + '"\n]')
        self.assertEqual(p.display({"text": "one\ntwo"}), "{\n  \"text\": ''\none\ntwo\n  ''\n}")

    def test_options_are_distinct_per_host_and_user(self):
        es = elements(element("p", requires=["q"]), element("q"))
        row = [{"path": ["home", "file", ".local/x.desktop", "text"], "value": "x"}]
        plan = {"elements": {"p": {"nixos": [{"path": ["boot", "foo"], "value": True}]},
                             "q": {"nixos": [{"path": ["boot", "foo"], "value": True}]}},
                "users": {"u": {"elements": {"p": {"home": row}, "q": {"home": row}}}}}
        self.assertEqual(p.graph_options(es, {"h": host([("u", ["p"])])}, {"h": plan}), {"h": {
            "nixos": [{"display": "boot.foo", "parts": ["boot", "foo"]}],
            "users": {"u": [{"display": 'home.file.".local/x.desktop".text',
                             "parts": ["home", "file", ".local/x.desktop", "text"]}]}}})

    def test_page_data_cannot_close_the_script_element(self):
        page = p.render_graph([], {"x": "</script>&"}, {}, {}, {}, {})
        self.assertNotIn("</script>&", page)
        self.assertIn("\\u003c/script\\u003e\\u0026", page)


if __name__ == "__main__":
    unittest.main()
