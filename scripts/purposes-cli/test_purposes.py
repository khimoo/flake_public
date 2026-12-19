import unittest

import purposes as p


def element(name, *, files=(), location="props/rules.dsl:1:1", requires=(), assumptions=()):
    return name, {"unsafe": list(files), "location": location, "requires": list(requires),
                  "assumptions": list(assumptions)}


def elements(*items):
    return dict(items)


def host(users, machine="", system="x86_64-linux", file="hosts/h/default.nix"):
    return {"system": system, "machine": machine, "file": file,
            "users": [{"name": n, "purposes": ps, "selected": selected} for n, ps, selected in users]}


class Derive(unittest.TestCase):
    def test_each_user_gets_the_elements_its_own_purposes_derive(self):
        es = elements(
            element("m", requires=["base"]),
            element("a", requires=["only_a"]),
            element("base"), element("only_a"), element("b"))
        h = host([("alice", ["a"], ["a", "base", "m", "only_a"]), ("bob", ["b"], ["m", "b"])], machine="m")
        alice = p.derive(es, p.user_axioms(h, h["users"][0]))
        bob = p.derive(es, p.user_axioms(h, h["users"][1]))
        self.assertEqual(sorted(alice), ["a", "base", "m", "only_a"])
        self.assertEqual(sorted(bob), ["b", "base", "m"])
        self.assertEqual(alice["only_a"], {"rule": "requires", "from": ["a"]})
        self.assertEqual(bob["m"], {"axiom": "machine"})
        self.assertEqual(p.selected_on(h), {"a", "b", "base", "m", "only_a"})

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
            element('tagged("x")'), element('tagged("y")'))
        reasons = p.derive(es, {"a": "purposes", "b": "purposes"})
        self.assertEqual(reasons['tagged("x")'], {"rule": "requires", "from": ["a"]})
        self.assertEqual(reasons['tagged("y")'], {"rule": "requires", "from": ["b"]})


class Why(unittest.TestCase):
    es = elements(element("p", requires=["shared"], location="props/p.dsl:2:1"), element("shared"))
    hosts = {"h": host([("alice", ["p"], ["p", "shared"]), ("bob", ["p"], ["p", "shared"])])}
    plan = {"elements": {}, "users": {
        "alice": {"elements": {"shared": {"home": [{"path": ["home", "file", "alice", "text"], "value": "value"}]}}},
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
                         "other is not selected for alice on h\n")

    def test_why_rejects_an_unknown_user(self):
        with self.assertRaisesRegex(p.Failure, 'no user "carol"'):
            p.why(self.es, self.hosts, self.plan, "h", "carol", "shared")


class Diagnostics(unittest.TestCase):
    es = elements(element("p", requires=["q"], assumptions=["sensor"]),
                  element("q", files=["props/q.home.nix", "props/q.nixos.nix"]),
                  element("other", files=["props/sub/q.home.nix"]), element("sensor"))
    hosts = {"h": host([("u", ["p"], ["p", "q", "sensor"])], machine="sensor"),
             "elsewhere": host([("v", ["other"], ["other"])])}

    def test_explain_assumptions_and_multiple_modules(self):
        self.assertIn("assumed by:     p", p.explain(self.es, self.hosts, {}, "h", "sensor"))
        out = p.explain(self.es, self.hosts, {}, "h", "q")
        self.assertIn("required by:    p", out)
        self.assertIn("props/q.home.nix, props/q.nixos.nix", out)

    def test_affected_follows_helper_imports_and_scope(self):
        sources = {"props/q.home.nix": "import ./helper.nix", "props/helper.nix": "import ./more.nix"}
        for path in ["props/q.nixos.nix", "props/more.nix"]:
            found = p.affected(self.es, sources, [path], set())
            self.assertEqual(found, ["q"])
            self.assertEqual(p.affected_hosts(self.hosts, found), ["h"])
        self.assertEqual(p.affected(self.es, sources, ["props/sub/q.home.nix"], set()), ["other"])
        for path in ["props/x.dsl", "unknown.nix", "hosts/h/default.nix"]:
            self.assertEqual(p.affected(self.es, sources, [path], {"hosts/h/default.nix"}), [p.ALL])

    def test_graph_keeps_home_settings_with_their_user(self):
        h = host([("u", ["p"], ["p", "q"]), ("v", [], [])])
        row = {"path": ["home", "packages"], "value": ["jq"]}
        plan = {"users": {"u": {"elements": {"q": {"home": [row]}}}}}
        u, v = p.graph_hosts(self.es, {"h": h}, {"h": plan})[0]["users"]
        self.assertEqual(v["nodes"], [])
        self.assertEqual(u["edges"], [{"from": "p", "to": "q", "kind": "requires"}])
        self.assertEqual(u["nodes"][1]["home"][0]["path"], "home.packages")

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
        self.assertEqual(p.graph_options(es, {"h": host([("u", ["p"], ["p", "q"])])}, {"h": plan}), {"h": {
            "nixos": [{"display": "boot.foo", "parts": ["boot", "foo"]}],
            "users": {"u": [{"display": 'home.file.".local/x.desktop".text',
                             "parts": ["home", "file", ".local/x.desktop", "text"]}]}}})

    def test_page_data_cannot_close_the_script_element(self):
        page = p.render_graph([], {"x": "</script>&"}, {}, {}, {}, {})
        self.assertNotIn("</script>&", page)
        self.assertIn("\\u003c/script\\u003e\\u0026", page)


if __name__ == "__main__":
    unittest.main()
