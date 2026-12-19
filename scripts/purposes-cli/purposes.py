"""Diagnostics for the purposes configuration: why, explain, affected and graph.

The data comes from lib/purpose-config.nix through diagnostics.nix. This module only reads it.
"""

import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent

USAGE = """usage:
  purposes why <host> <user> <element>   (prints the axiom and rules that make element true for user)
  purposes explain <host> <element>      (prints what a change to element can affect on host)
  purposes affected <changed-path>...    (prints {"elements": [...], "hosts": [...]}; elements is ["ALL"] when every check must run)
  purposes graph-options
  purposes graph <out.html>"""

# ALL stands for "every check": a changed file whose effect on elements cannot be seen
# (a DSL file of the props, the bridge, the flake inputs, an unreferenced repo file).
ALL = "ALL"
HOST_FACTS = ("host", "machines", "user", "roles")


class Failure(Exception):
    pass


# --- configuration --------------------------------------------------------------------------


def derive(elements, axioms):
    """Selects what the roots require, breadth first from every root, so each name keeps a shortest
    explanation. Ties go to the root that sorts first.

    axioms maps a root to "machine" or "purposes". Returns {name: reason}, where a reason is
    {"axiom": kind} or {"rule": "requires", "from": [antecedent]}."""
    selected = {name: {"axiom": axioms[name]} for name in sorted(axioms)}
    frontier = sorted(axioms)
    while frontier:
        following = []
        for parent in frontier:
            for child in elements.get(parent, {}).get("requires", []):
                if child not in selected:
                    selected[child] = {"rule": "requires", "from": [parent]}
                    following.append(child)
        frontier = following
    return selected


def user_axioms(host, user):
    axioms = {}
    if host["machine"]:
        axioms[host["machine"]] = "machine"
    for p in user["purposes"]:
        axioms[p] = "purposes"
    return axioms


def user_reasons(elements, host, plan, user):
    """The plan's reasons for a user, or the same derivation from the rows when there is no plan."""
    planned = ((plan or {}).get("users") or {}).get(user["name"], {}).get("reasons")
    return planned if planned is not None else derive(elements, user_axioms(host, user))


# --- plan settings --------------------------------------------------------------------------


def option_parts(key):
    """An option key is a dotted string, or the JSON list of its parts when a part has a dot."""
    if key.startswith("["):
        return json.loads(key)
    return key.split(".")


def settings(value):
    """Normalizes element settings to [(parts, value)], in a stable order.

    The plan gives either a list of {"path": [...], "value": v} or an attrset of option keys."""
    if value is None:
        return []
    if isinstance(value, list):
        return [(list(s["path"]), s["value"]) for s in value]
    return [(option_parts(k), v) for k, v in sorted(value.items())]


def host_outputs(plan, name):
    return (plan.get("elements") or {}).get(name) or {}


def user_outputs(plan, user, name):
    return (((plan.get("users") or {}).get(user) or {}).get("elements") or {}).get(name) or {}


def option_names(plan, host, name):
    """The options an element sets on a host, as class:dotted.path, for every user."""
    planned = ((plan.get("graph") or {}).get(name) or {}).get("options")
    if planned is not None:
        return planned
    found = set()
    outs = [host_outputs(plan, name)] + [user_outputs(plan, u["name"], name) for u in host["users"]]
    for out in outs:
        for cls in ("home", "nixos"):
            for parts, _ in settings(out.get(cls)):
                found.add(cls + ":" + ".".join(parts))
    return sorted(found)


# --- why and explain ------------------------------------------------------------------------


def why(elements, hosts, plan, host_name, user_name, name):
    host = hosts[host_name]
    user = next((u for u in host["users"] if u["name"] == user_name), None)
    if user is None:
        raise Failure(f'host {host_name} has no user "{user_name}"')
    reasons = user_reasons(elements, host, plan, user)
    if name not in reasons:
        return f"{name} is not true for {user_name} on {host_name}\n"
    lines = []

    def show(n, indent):
        r = reasons[n]
        if "axiom" in r:
            lines.append(f"{indent}{n}  (axiom: {r['axiom']} in {host['file']})")
        else:
            parent = r["from"][0]
            lines.append(f"{indent}{n}  ({r['rule']} of {parent} at {location(elements, parent)})")
            show(parent, indent + "  ")

    show(name, "")
    options = option_names(plan, host, name)
    if options:
        lines.append("  host-wide options (all users):")
        lines.extend("    " + o for o in options)
    return "\n".join(lines) + "\n"


def location(elements, name):
    """Where the rule of a call is written, as file:line:column."""
    return (elements.get(name) or {}).get("location") or "?"


def generated(elements, host, plan=None):
    names = set()
    for u in host["users"]:
        names.update(user_reasons(elements, host, plan, u))
    return names


def writes_of(elements, plan, name):
    """The elements name writes into: the plan's writes on the host, else every element parameter of writes."""
    planned = ((plan.get("graph") or {}).get(name) or {}).get("writes")
    return planned if planned is not None else elements[name]["writes"]


def reads_of(elements, plan, name):
    """The elements name reads: the parameters of its functions, without the write targets of writes."""
    e = elements[name]
    written = set(writes_of(elements, plan, name))
    return [r for r in e["reads"] if r in e.get("readParams", e["reads"]) or r not in written]


def explain(elements, hosts, plan, host_name, name):
    if name not in elements:
        raise Failure(f'unknown element "{name}"')
    host = hosts[host_name]
    e = elements[name]
    read_by, written_by, required_by, needed_by = [], [], [], []
    for other in sorted(elements):
        o = elements[other]
        if name in reads_of(elements, plan, other):
            read_by.append(other)
        if name in writes_of(elements, plan, other):
            written_by.append(other)
        if name in o["requires"]:
            required_by.append(other)
        if name in o["needs"]:
            needed_by.append(other)
    is_generated = name in generated(elements, host, plan)
    lines = [
        f"{name} ({e['file'] or e['location']})",
        f"  rule at:        {e['location'] or ''}",
        f"  generated on {host_name}: {'true' if is_generated else 'false'}",
        f"  read by:        {', '.join(read_by)}",
        f"  written by:     {', '.join(written_by)}",
        f"  required by:    {', '.join(required_by)}",
        f"  needed by:      {', '.join(needed_by)}",
        f"  needs:          {', '.join(e['needs'])}",
    ]
    if is_generated and not e["virtual"]:
        lines.append(f"  writes to:      {', '.join(writes_of(elements, plan, name))}")
        lines.append(f"  sets options:   {', '.join(option_names(plan, host, name))}")
    return "\n".join(lines) + "\n"


# --- affected -------------------------------------------------------------------------------

QUOTED_PATH = re.compile(r'"([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)"')
NIX_PATH = re.compile(r"(?<![\w/.\"])((?:\.\./|\./)+[A-Za-z0-9_.+-]+(?:/[A-Za-z0-9_.+-]+)*)")


def repo_paths(file, source):
    """The repo paths an element file names: quoted repo-relative strings and Nix path literals."""
    found = set(QUOTED_PATH.findall(source))
    base = posixpath.dirname(file)
    for literal in NIX_PATH.findall(source):
        resolved = posixpath.normpath(posixpath.join(base, literal))
        if not resolved.startswith(".."):
            found.add(resolved)
    return found


def leads_to_role(elements):
    """The elements whose judgment can make a role element true: the role elements and the
    elements that reference one of them."""
    leads = {n for n, e in elements.items() if e["role"]}
    changed = True
    while changed:
        changed = False
        for n, e in elements.items():
            if n in leads:
                continue
            if leads.intersection(e["requires"]) or leads.intersection(e["reads"]) or leads.intersection(e["writes"]):
                leads.add(n)
                changed = True
    return leads


def affected(elements, sources, paths, host_files):
    """Maps changed repo paths to the elements whose checks must run: each changed element, the
    elements that read it and the elements it writes into.

    The checks of other elements cannot change, because an element's output depends only on what
    it reads and what is written into it (rule B in docs/architecture/purpose-config.md).
    sources maps an element to (file, text) for the elements that have a file; host_files are the
    files that declare the hosts."""
    seeds = set()
    for p in paths:
        p = posixpath.normpath(p.replace(os.sep, "/"))
        if p.startswith("docs/") or (p.endswith(".md") and not p.startswith("props/")):
            continue
        # A DSL file can change any rule, and through it every plan.
        if p.endswith(".dsl"):
            return [ALL]
        # An element's file is the one its rule names with unsafe, whatever the file's name.
        owners = [n for n, e in elements.items() if e["file"] == p]
        if owners:
            seeds.update(owners)
        elif p in host_files:
            seeds.update(HOST_FACTS)
        elif p == "hosts/owner.nix":
            seeds.add("owner")
        else:
            users = sorted(n for n, (file, text) in sources.items()
                           if any(p == r or p.startswith(r + "/") for r in repo_paths(file, text)))
            if not users:
                return [ALL]
            seeds.update(users)
    # A changed element can change the judgment of a role element on another host, which the
    # readers of roles then see.
    if seeds & leads_to_role(elements):
        seeds.add("roles")
    out = set(seeds)
    for s in seeds:
        out.update(elements.get(s, {}).get("writes", []))
        out.update(n for n, e in elements.items() if s in e["reads"])
    return sorted(out)


def affected_hosts(elements, hosts, names):
    """The hosts where one of names is true for some user. Only these hosts can evaluate differently."""
    found = []
    for h, host in hosts.items():
        selected = generated(elements, host)
        if any(n == ALL or n in HOST_FACTS or n in selected for n in names):
            found.append(h)
    return found


# --- graph ----------------------------------------------------------------------------------

PLAIN_ATTR = re.compile(r"^[A-Za-z_][A-Za-z0-9_'-]*$")


def option_path(parts):
    """Quotes the parts that are not plain attribute names, as Nix does, so that a part like
    ".local/share/x.desktop" stays one part when the parts are joined with dots."""
    return ".".join(p if PLAIN_ATTR.match(p) else json.dumps(p, ensure_ascii=False) for p in parts)


def has_newline(v):
    if isinstance(v, str):
        return "\r" in v or "\n" in v
    if isinstance(v, list):
        return any(has_newline(x) for x in v)
    if isinstance(v, dict):
        return any("\r" in k or "\n" in k or has_newline(x) for k, x in v.items())
    return False


def display_value(v, multiline, depth):
    if v is None:
        return "None"
    if isinstance(v, bool):
        return "True" if v else "False"
    if isinstance(v, str):
        if multiline and ("\r" in v or "\n" in v):
            return "''\n" + v + "\n" + "  " * depth + "''"
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, (int, float)):
        return json.dumps(v)
    if isinstance(v, list):
        return collection("[", "]", [display_value(x, multiline, depth + 1) for x in v], multiline, depth)
    if isinstance(v, dict):
        if len(v) == 1:
            (k, x), = v.items()
            if k == "ref" and isinstance(x, str) and x.startswith("pkgs."):
                return x
            # show.nix marks values JSON cannot hold: $drv, $path, $function and the like.
            if k.startswith("$"):
                return k[1:] + "(" + display_value(x, multiline, depth) + ")"
        parts = [json.dumps(k, ensure_ascii=False) + ": " + display_value(v[k], multiline, depth + 1) for k in sorted(v)]
        return collection("{", "}", parts, multiline, depth)
    raise Failure(f"unsupported value {type(v).__name__}")


def collection(open_, close, parts, multiline, depth):
    if not multiline or not parts:
        return open_ + ", ".join(parts) + close
    indent = "  " * depth
    return open_ + "\n" + indent + "  " + (",\n" + indent + "  ").join(parts) + "\n" + indent + close


def display(v):
    """Writes a value on one line when it is short and one item per line otherwise."""
    line = display_value(v, False, 0)
    if len(line) <= 80 and not has_newline(v):
        return line
    return display_value(v, True, 0)


def graph_settings(out, cls):
    result = [{"path": "import", "value": display(m)} for m in out.get(cls + "_imports") or []]
    result += [{"path": option_path(parts), "value": display(v)} for parts, v in settings(out.get(cls))]
    return result


def graph_role(element, reason):
    if reason.get("axiom") == "purposes":
        return "purpose"
    if reason.get("axiom") == "machine":
        return "machine"
    if element["kind"] == "machine_fact":
        return "fact"
    return ""


def shown(elements, name):
    return name in elements and not elements[name]["virtual"]


def graph_hosts(elements, hosts, plans):
    """Per host: the NixOS settings once per host and, per user, the user's elements and edges."""
    out = []
    for h, host in hosts.items():
        plan = plans[h]
        nixos = {}
        for name in sorted(plan.get("elements") or {}):
            s = graph_settings(host_outputs(plan, name), "nixos")
            if s:
                nixos[name] = s
        users = []
        for u in host["users"]:
            reasons = user_reasons(elements, host, plan, u)
            nodes, edges = [], []
            for name in sorted(reasons):
                if not shown(elements, name):
                    continue
                e = elements[name]
                nodes.append({"id": name, "role": graph_role(e, reasons[name]),
                              "home": graph_settings(user_outputs(plan, u["name"], name), "home")})
                for kind, targets in (("requires", e["requires"]), ("reads", reads_of(elements, plan, name)),
                                      ("writes", writes_of(elements, plan, name))):
                    edges += [{"from": name, "to": t, "kind": kind} for t in targets if shown(elements, t)]
            users.append({"name": u["name"], "nodes": nodes, "edges": edges})
        out.append({"name": h, "system": host["system"], "file": host["file"], "nixos": nixos, "users": users})
    return out


def graph_options(elements, hosts, plans):
    """The distinct option paths per host and user, for final-values.nix to read."""
    def distinct(outs, cls):
        seen, result = set(), []
        for out in outs:
            for parts, _ in settings(out.get(cls)):
                display = option_path(parts)
                if display not in seen:
                    seen.add(display)
                    result.append({"display": display, "parts": parts})
        return result

    result = {}
    for h, host in hosts.items():
        plan = plans[h]
        users = {}
        for u in host["users"]:
            names = [n for n in sorted(user_reasons(elements, host, plan, u)) if shown(elements, n)]
            users[u["name"]] = distinct([user_outputs(plan, u["name"], n) for n in names], "home")
        result[h] = {
            "nixos": distinct([host_outputs(plan, n) for n in sorted(plan.get("elements") or {})], "nixos"),
            "users": users,
        }
    return result


def declaring_sources(final):
    paths = set()
    for host in final.values():
        decls = host["declarations"]
        for group in [decls["nixos"]] + [g for g in (decls["users"] or {}).values() if g]:
            for d in (group or {}).values():
                for p in (d or {}).get("positions", []):
                    paths.add(p["file"])
    files = {}
    for p in paths:
        try:
            files[p] = Path(p).read_text()
        except OSError:
            pass
    return files


def config_sources(repo, files):
    """The text of the host declarations, the DSL files and the component files, by repo path."""
    return {f: Path(repo, f).read_text() for f in files if Path(repo, f).is_file()}


def render_graph(graph, final, sources, declaring, files, locations):
    page = (HERE / "graph.html").read_text()
    # json.dumps cannot escape <, > and &, so escape them so no value closes the script element early.
    data = json.dumps({"hosts": graph, "final": final, "sources": sources, "declaring": declaring, "files": files,
                       "locations": locations}, ensure_ascii=False)
    data = data.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    return page.replace("{{DATA}}", data, 1)


# --- I/O ------------------------------------------------------------------------------------


def nix_eval(expr):
    result = subprocess.run(
        ["nix", "eval", "--impure", "--json", "--no-update-lock-file", "--expr", expr],
        stdout=subprocess.PIPE, check=False)
    if result.returncode != 0:
        raise Failure("nix eval failed")
    return json.loads(result.stdout)


def nix_string(value):
    return json.dumps(value).replace("${", "\\${")


def diagnostics(repo, plans=()):
    names = " ".join(nix_string(h) for h in plans)
    return nix_eval(f"import {nix_string(str(HERE / 'diagnostics.nix'))} "
                    f"{{ repo = {nix_string(str(repo))}; plans = [ {names} ]; }}")


def element_sources(repo, elements):
    sources = {}
    for name, e in elements.items():
        file = e["file"]
        if file and Path(repo, file).is_file():
            sources[name] = (file, Path(repo, file).read_text())
    return sources


def run(repo, args):
    repo = Path(repo).resolve()
    if not args:
        raise Failure(USAGE)
    command, rest = args[0], args[1:]
    if command == "affected" and rest:
        data = diagnostics(repo)
        elements, hosts = data["elements"], data["hosts"]
        names = affected(elements, element_sources(repo, elements), rest, {h["file"] for h in hosts.values()})
        print(json.dumps({"elements": names, "hosts": affected_hosts(elements, hosts, names)}, separators=(",", ":")))
        return
    if command in ("why", "explain") and len(rest) == {"why": 3, "explain": 2}[command]:
        hosts = diagnostics(repo)["hosts"]
        if rest[0] not in hosts:
            raise Failure(f"unknown host {rest[0]}")
        data = diagnostics(repo, [rest[0]])
        plan = data["plans"][rest[0]]
        if command == "why":
            sys.stdout.write(why(data["elements"], hosts, plan, *rest))
        else:
            sys.stdout.write(explain(data["elements"], hosts, plan, *rest))
        return
    if (command == "graph" and len(rest) == 1) or (command == "graph-options" and not rest):
        hosts = diagnostics(repo)["hosts"]
        data = diagnostics(repo, sorted(hosts))
        elements = data["elements"]
        graph = graph_hosts(elements, hosts, data["plans"])
        options = graph_options(elements, hosts, data["plans"])
        if command == "graph-options":
            print(json.dumps(options))
            return
        with tempfile.TemporaryDirectory() as work:
            options_file = Path(work, "options.json")
            options_file.write_text(json.dumps(options))
            final = nix_eval(f"import {nix_string(str(HERE / 'final-values.nix'))} {{ "
                             f"flakeRef = {nix_string('git+file://' + str(repo))}; "
                             f"optionsFile = {nix_string(str(options_file))}; }}")
        files = {n: e["file"] for n, e in elements.items() if e["file"]}
        locations = {n: e["location"] for n, e in elements.items() if e["location"]}
        page = render_graph(graph, final, config_sources(repo, data["files"]), declaring_sources(final), files,
                            locations)
        Path(rest[0]).write_text(page)
        return
    raise Failure(USAGE)


def main():
    try:
        run(sys.argv[1], sys.argv[2:])
    except Failure as e:
        print("purposes:", e, file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
