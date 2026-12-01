#!/usr/bin/env python3
"""Builds published.json from Fleet GitOps folders, so the app can show what an
organization published for each report, policy, and label, and check the Mac
against it. Runs on an admin machine. Needs yq.

Usage:
  python3 import_gitops.py [--fma DIR] <gitops-dir> [<gitops-dir> ...] > published.json

--fma points at fleetdm/fleet's ee/maintained-apps/outputs. Patch policies have
no query in GitOps; Fleet generates it from that metadata, so the importer does too.
"""
import glob
import hashlib
import json
import os
import re
import subprocess
import sys


def load(path):
    out = subprocess.run(["yq", "-o=json", ".", path], capture_output=True, text=True)
    if out.returncode:
        return None
    return json.loads(out.stdout or "null")


def norm(q):
    # Same normalization as the app: collapse whitespace, drop trailing semicolons.
    return re.sub(r"\s+", " ", q or "").strip().rstrip(";").strip()


def sha(q):
    return hashlib.sha256(norm(q).encode()).hexdigest()


def git(dir_, *args):
    r = subprocess.run(["git", "-C", dir_, *args], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else ""


class Repo:
    def __init__(self, dir_):
        self.dir = os.path.realpath(dir_)
        self.root = git(self.dir, "rev-parse", "--show-toplevel") or self.dir
        self.commit = git(self.dir, "rev-parse", "--short", "HEAD")
        remote = git(self.dir, "remote", "get-url", "origin")
        m = re.match(r"(?:git@github\.com:|https://github\.com/)(.+?)(?:\.git)?$", remote)
        self.web = f"https://github.com/{m.group(1)}/blob/main/" if m else ""

    def url(self, path):
        rel = os.path.relpath(os.path.realpath(path), self.root)
        return self.web + rel if self.web else rel


def expand(items, base, repo):
    """Inline `- path: file.yml` entries. Paths are relative to the file that names them."""
    for it in items or []:
        if isinstance(it, dict) and "path" in it and "name" not in it:
            p = os.path.normpath(os.path.join(base, it["path"]))
            doc = load(p)
            sub = doc if isinstance(doc, list) else []
            yield from expand(sub, os.path.dirname(p), repo) if sub and isinstance(sub[0], dict) and "path" in sub[0] and "name" not in sub[0] \
                else ((x, p) for x in sub if isinstance(x, dict))
        elif isinstance(it, dict):
            yield it, None


def main():
    args = sys.argv[1:]
    fma = None
    if args[:1] == ["--fma"]:
        fma, args = args[1], args[2:]
    if not args:
        sys.exit(__doc__)

    reports, policies, labels, sources = {}, [], {}, []
    for d in args:
        repo = Repo(d)
        sources.append({"dir": os.path.basename(repo.root), "url": repo.web.removesuffix("blob/main/"), "commit": repo.commit,
                        "path": os.path.relpath(repo.dir, repo.root)})
        tops = [(os.path.join(repo.dir, "default.yml"), "Global")]
        for f in sorted(glob.glob(os.path.join(repo.dir, "fleets", "*.yml")) + glob.glob(os.path.join(repo.dir, "teams", "*.yml"))):
            tops.append((f, None))
        seen_files = set()
        for top, fleet in tops:
            doc = load(top)
            if not isinstance(doc, dict):
                continue
            fleet = fleet or doc.get("name") or os.path.basename(top)
            base = os.path.dirname(top)
            for r, src in expand(doc.get("reports") or doc.get("queries"), base, repo):
                if r.get("name") and r.get("query"):
                    seen_files.add(src)
                    reports.setdefault(r["name"], {
                        "description": (r.get("description") or "").strip(),
                        "interval": r.get("interval"),
                        "logging": r.get("logging") or "snapshot",
                        "automations_enabled": bool(r.get("automations_enabled")),
                        "discard_data": bool(r.get("discard_data")),
                        "platform": r.get("platform") or "",
                        "fleet": fleet,
                        "query_sha256": sha(r["query"]),
                        "source": repo.url(src or top),
                    })
            for p, src in expand(doc.get("policies"), base, repo):
                if not p.get("name"):
                    continue
                query, qsource = p.get("query"), "gitops"
                if not query and p.get("type") == "patch" and fma and p.get("fleet_maintained_app_slug"):
                    meta = os.path.join(fma, p["fleet_maintained_app_slug"] + ".json")
                    if os.path.exists(meta):
                        v = json.load(open(meta))["versions"][0]
                        query = v.get("queries", {}).get("patched")
                        qsource = f"Fleet-maintained app metadata for {p['fleet_maintained_app_slug']} {v.get('version')}"
                policies.append({
                    "name": p["name"],
                    "description": (p.get("description") or "").strip(),
                    "resolution": (p.get("resolution") or "").strip(),
                    "critical": bool(p.get("critical")),
                    "hidden": bool(p.get("hidden")),
                    "type": p.get("type") or "dynamic",
                    "fleet": fleet,
                    "platform": p.get("platform") or "",
                    "labels_include_any": p.get("labels_include_any") or [],
                    "labels_exclude_any": p.get("labels_exclude_any") or [],
                    "install_software": bool(p.get("install_software")),
                    "query": query or "",
                    "query_source": qsource if query else "not published",
                    "source": repo.url(src or top),
                })
            for l, src in expand(doc.get("labels"), base, repo):
                if l.get("name"):
                    labels.setdefault(l["name"], {
                        "description": (l.get("description") or "").strip(),
                        "platform": l.get("platform") or "",
                        "label_membership_type": l.get("label_membership_type") or "dynamic",
                        "query_sha256": sha(l["query"]) if l.get("query") else "",
                        "source": repo.url(src or top),
                    })
        # Report files that no fleet file names: keep them so older results still get a description.
        for f in glob.glob(os.path.join(repo.dir, "lib", "**", "*.yml"), recursive=True):
            if f in seen_files or "/policies/" in f or "/labels/" in f:
                continue
            doc = load(f)
            for r in doc if isinstance(doc, list) else []:
                if isinstance(r, dict) and r.get("name") and r.get("query") and not {"resolution", "critical", "label_membership_type"} & r.keys():
                    reports.setdefault(r["name"], {
                        "description": (r.get("description") or "").strip(), "interval": r.get("interval"),
                        "logging": r.get("logging") or "snapshot", "automations_enabled": bool(r.get("automations_enabled")),
                        "discard_data": bool(r.get("discard_data")), "platform": r.get("platform") or "", "fleet": "",
                        "query_sha256": sha(r["query"]), "source": repo.url(f),
                    })

    json.dump({"version": 2, "sources": sources, "reports": dict(sorted(reports.items())),
               "policies": policies, "labels": dict(sorted(labels.items()))},
              sys.stdout, indent=1, ensure_ascii=False)
    print()
    print(f"{len(reports)} reports, {len(policies)} policies, {len(labels)} labels", file=sys.stderr)


if __name__ == "__main__":
    main()
