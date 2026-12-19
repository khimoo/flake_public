"""Diagnostics for the purposes configuration: why, explain, affected and graph.

The data comes from lib/configurations.nix through diagnostics.nix: each user's plan, compiled by purposes,
selects the calls; this module only reads the plans and walks the calls they require to explain them.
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
  purposes why <host> <user> <element>   (prints the root and rules that select element for user)
  purposes explain <host> <element>      (prints what element requires, what requires it and what it sets on host)
  purposes affected <changed-path>...    (prints {"elements": [...], "hosts": [...]}; elements is ["ALL"] when every check must run)
  purposes graph-options
  purposes graph <out.html>"""

# ALL stands for "every check": a changed file whose effect cannot be traced to the calls that use it
# (a DSL file, a host file, the owner's values, the adapter, an unreferenced repository file).
ALL = "ALL"


class Failure(Exception):
    pass


# --- plans ----------------------------------------------------------------------------------


def derive(elements, axioms):
    """Explains a selection: breadth first from every root, so each call keeps a shortest explanation.
    Ties go to the root that sorts first. The plan itself decides what is selected; this only walks the
    calls the selected rules require.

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


def user_reasons(elements, host, user):
    """The reason for each call of the user's plan."""
    reasons = derive(elements, user_axioms(host, user))
    return {n: reasons[n] for n in user["selected"] if n in reasons}


def selected_on(host):
    names = set()
    for u in host["users"]:
        names.update(u["selected"])
    return names


def facts(elements):
    """The calls some rule assumes: the platform facts a machine leads to."""
    return {a for e in elements.values() for a in e.get("assumptions", [])}


def settings(rows):
    return [(list(s["path"]), s["value"]) for s in rows or []]


def option_names(plan, host, name):
    """The options a call's modules and requirements set on a host, as class:dotted.path, for every user."""
    found = set()
    outs = [(plan.get("elements") or {}).get(name) or {}]
    outs += [(((plan.get("users") or {}).get(u["name"]) or {}).get("elements") or {}).get(name) or {}
             for u in host["users"]]
    for out in outs:
        for cls in ("home", "nixos"):
            for parts, _ in settings(out.get(cls)):
                found.add(cls + ":" + ".".join(parts))
    return sorted(found)


# --- why and explain ------------------------------------------------------------------------


def location(elements, name):
    """Where the rule of a call is written, as file:line:column."""
    return (elements.get(name) or {}).get("location") or "?"


def why(elements, hosts, plan, host_name, user_name, name):
    host = hosts[host_name]
    user = next((u for u in host["users"] if u["name"] == user_name), None)
    if user is None:
        raise Failure(f'host {host_name} has no user "{user_name}"')
    reasons = user_reasons(elements, host, user)
    if name not in reasons:
        return f"{name} is not selected for {user_name} on {host_name}\n"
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


def explain(elements, hosts, plan, host_name, name):
    if name not in elements:
        raise Failure(f'unknown element "{name}"')
    host = hosts[host_name]
    e = elements[name]
    on_host = selected_on(host)
    required_by = sorted(o for o in on_host if name in elements.get(o, {}).get("requires", []))
    assumed_by = sorted(o for o in on_host if name in elements.get(o, {}).get("assumptions", []))
    is_selected = name in on_host
    lines = [
        f"{name} ({', '.join(e['unsafe']) or e['location']})",
        f"  rule at:        {e['location']}",
        f"  selected on {host_name}: {'true' if is_selected else 'false'}",
        f"  requires:       {', '.join(e['requires'])}",
        f"  required by:    {', '.join(required_by)}",
        f"  assumes:        {', '.join(e['assumptions'])}",
        f"  assumed by:     {', '.join(assumed_by)}",
    ]
    if is_selected:
        lines.append(f"  sets options:   {', '.join(option_names(plan, host, name))}")
    return "\n".join(lines) + "\n"


# --- affected -------------------------------------------------------------------------------

QUOTED_PATH = re.compile(r'"([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)"')
NIX_PATH = re.compile(r"(?<![\w/.\"])((?:\.\./|\./)+[A-Za-z0-9_.+-]+(?:/[A-Za-z0-9_.+-]+)*)")


def repo_paths(file, source):
    """The repo paths a file names: quoted repo-relative strings and Nix path literals."""
    found = set(QUOTED_PATH.findall(source))
    base = posixpath.dirname(file)
    for literal in NIX_PATH.findall(source):
        resolved = posixpath.normpath(posixpath.join(base, literal))
        if not resolved.startswith(".."):
            found.add(resolved)
    return found


def names(path, referenced):
    """Whether path is one of the referenced repo paths or lies below one of them."""
    return any(path == r or path.startswith(r + "/") for r in referenced)


def affected(elements, sources, paths, shared_files):
    """Maps changed repo paths to the calls whose modules can change: the calls whose unsafe files are a
    changed file or reach it through the files they name.

    A module can read any option of its configuration, so every call of a host that selects one of them
    can see the change; affected_hosts returns those hosts. sources maps a repo file to its text, for the
    files the unsafe files can reach; shared_files are the host files, the owner's values and the adapter,
    whose values reach every module."""
    reaches = {}

    def reached(file, seen):
        if file in reaches:
            return reaches[file]
        seen = seen | {file}
        out = {file}
        text = sources.get(file)
        if text is not None:
            for r in repo_paths(file, text):
                for f in sources:
                    if f not in seen and (f == r or f.startswith(r + "/")):
                        out |= reached(f, seen)
                out.add(r)
        reaches[file] = out
        return out

    found = set()
    for p in paths:
        p = posixpath.normpath(p.replace(os.sep, "/"))
        if p.startswith("docs/") or (p.endswith(".md") and not p.startswith("props/")):
            continue
        # A DSL file can change any rule, and through it every plan and every host's selections.
        if p.endswith(".dsl") or p in shared_files or p.startswith("lib/"):
            return [ALL]
        owners = {n for n, e in elements.items() if any(names(p, reached(f, frozenset())) for f in e["unsafe"])}
        if not owners:
            return [ALL]
        found |= owners
    return sorted(found)


def affected_hosts(hosts, names_):
    """The hosts where some user selects one of names. Only these hosts can evaluate differently."""
    return [h for h, host in hosts.items() if ALL in names_ or selected_on(host) & set(names_)]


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
    result += [{"path": option_path(list(s["path"])), "value": display(s["value"]), "file": s.get("file")}
               for s in out.get(cls) or []]
    return result


def graph_role(name, reason, assumed):
    if reason.get("axiom") == "purposes":
        return "purpose"
    if reason.get("axiom") == "machine":
        return "machine"
    if name in assumed:
        return "fact"
    return ""


def graph_hosts(elements, hosts, plans):
    """Per host: the NixOS settings once per host and, per user, the user's calls and the calls they require."""
    assumed = facts(elements)
    out = []
    for h, host in hosts.items():
        plan = plans[h]
        nixos = {}
        for name in sorted(plan.get("elements") or {}):
            s = graph_settings(plan["elements"][name], "nixos")
            if s:
                nixos[name] = s
        users = []
        for u in host["users"]:
            reasons = user_reasons(elements, host, u)
            homes = ((plan.get("users") or {}).get(u["name"]) or {}).get("elements") or {}
            nodes, edges = [], []
            for name in sorted(reasons):
                nodes.append({"id": name, "role": graph_role(name, reasons[name], assumed),
                              "home": graph_settings(homes.get(name) or {}, "home")})
                edges += [{"from": name, "to": t, "kind": "requires"} for t in elements[name]["requires"]
                          if t in reasons]
            users.append({"name": u["name"], "nodes": nodes, "edges": edges})
        out.append({"name": h, "system": host["system"], "file": host["file"], "nixos": nixos, "users": users})
    return out


def graph_options(elements, hosts, plans):
    """The distinct option paths per host and user, for final-values.nix to read."""
    def distinct(outs, cls):
        seen, result = set(), []
        for out in outs:
            for parts, _ in settings(out.get(cls)):
                shown_path = option_path(parts)
                if shown_path not in seen:
                    seen.add(shown_path)
                    result.append({"display": shown_path, "parts": parts})
        return result

    result = {}
    for h, host in hosts.items():
        plan = plans[h]
        users = {}
        for u in host["users"]:
            homes = ((plan.get("users") or {}).get(u["name"]) or {}).get("elements") or {}
            users[u["name"]] = distinct([homes.get(n) or {} for n in sorted(u["selected"])], "home")
        result[h] = {
            "nixos": distinct([(plan.get("elements") or {})[n] for n in sorted(plan.get("elements") or {})],
                              "nixos"),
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
    """The text of the host declarations, the DSL files and the unsafe files, by repo path."""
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
    names_ = " ".join(nix_string(h) for h in plans)
    return nix_eval(f"import {nix_string(str(HERE / 'diagnostics.nix'))} "
                    f"{{ repo = {nix_string(str(repo))}; plans = [ {names_} ]; }}")


def repo_sources(repo, files):
    """The text of the repository files below the directories that hold unsafe files."""
    roots = {posixpath.dirname(f) for f in files}
    found = {}
    for r in roots:
        for path in Path(repo, r).rglob("*"):
            if path.is_file() and path.suffix in (".nix", ".sh", ".py", ".lua", ".kdl", ".qml", ".js", ".json",
                                                  ".conf", ".toml", ".yaml", ".md"):
                try:
                    found[str(path.relative_to(repo))] = path.read_text()
                except (OSError, UnicodeDecodeError):
                    pass
    return found


def run(repo, args):
    repo = Path(repo).resolve()
    if not args:
        raise Failure(USAGE)
    command, rest = args[0], args[1:]
    if command == "affected" and rest:
        data = diagnostics(repo)
        elements, hosts = data["elements"], data["hosts"]
        unsafe = sorted({f for e in elements.values() for f in e["unsafe"]})
        shared = {h["file"] for h in hosts.values()} | {"hosts/owner.nix"}
        found = affected(elements, repo_sources(repo, unsafe), rest, shared)
        print(json.dumps({"elements": found, "hosts": affected_hosts(hosts, found)}, separators=(",", ":")))
        return
    if command in ("why", "explain") and len(rest) == {"why": 3, "explain": 2}[command]:
        hosts = diagnostics(repo)["hosts"]
        if rest[0] not in hosts:
            raise Failure(f"unknown host {rest[0]}")
        data = diagnostics(repo, [rest[0]])
        plan = data["plans"][rest[0]]
        if command == "why":
            sys.stdout.write(why(data["elements"], data["hosts"], plan, *rest))
        else:
            sys.stdout.write(explain(data["elements"], data["hosts"], plan, *rest))
        return
    if (command == "graph" and len(rest) == 1) or (command == "graph-options" and not rest):
        hosts = diagnostics(repo)["hosts"]
        data = diagnostics(repo, sorted(hosts))
        elements = data["elements"]
        graph = graph_hosts(elements, data["hosts"], data["plans"])
        options = graph_options(elements, data["hosts"], data["plans"])
        if command == "graph-options":
            print(json.dumps(options))
            return
        with tempfile.TemporaryDirectory() as work:
            options_file = Path(work, "options.json")
            options_file.write_text(json.dumps(options))
            final = nix_eval(f"import {nix_string(str(HERE / 'final-values.nix'))} {{ "
                             f"flakeRef = {nix_string('git+file://' + str(repo))}; "
                             f"optionsFile = {nix_string(str(options_file))}; }}")
        files = {n: e["unsafe"][0] for n, e in elements.items() if e["unsafe"]}
        locations = {n: e["location"] for n, e in elements.items()}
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
