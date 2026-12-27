#!/usr/bin/env python3
"""Runs the loop for real on a throwaway repository: real git, fake `claude`, `gh` and `make`."""
from __future__ import annotations

import fcntl
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent

CLAUDE = r'''
import json, os, sys
from pathlib import Path
world = Path(os.environ["WORLD"]); plan = json.loads((world / "plan.json").read_text())
prompt = sys.stdin.read()
with open(world / "prompts.log", "a") as f: f.write(json.dumps({"args": sys.argv[1:], "prompt": prompt, "env": sorted(os.environ)}) + "\n")
if plan.get("claude_down"): sys.exit("quota")
if "Tu cherches des" in prompt: out = plan["ideas"]
elif "Tu décides ce que" in prompt: out = plan["choice"]
elif "Relis ce changement" in prompt: out = plan["reviews"].pop(0) if plan.get("reviews") else {"problemes": []}
else:
    for name, text in (plan["builds"].pop(0) if len(plan["builds"]) > 1 else plan["builds"][0]).items():
        path = Path(name)
        if text is None: path.unlink(missing_ok=True)
        else: path.parent.mkdir(parents=True, exist_ok=True); path.write_text(text)
    out = {"resume": "Mieux, merci @quelquun.", "reponse": "Fait.", "a_essayer": ["La carte"]}
(world / "plan.json").write_text(json.dumps(plan))
print(json.dumps({"is_error": False, "total_cost_usd": 0.5, "structured_output": out}))
'''
GH = r'''
import json, os, sys
from pathlib import Path
world = Path(os.environ["WORLD"]); state = json.loads((world / "gh.json").read_text()); args = sys.argv[1:]
stdin = sys.stdin.read() if "-" in args else ""
with open(world / "gh.log", "a") as f: f.write(json.dumps({"args": args, "stdin": stdin}) + "\n")
def option(name): return args[args.index(name) + 1]
if args[:2] == ["pr", "list"]:
    print(json.dumps([p for p in state["prs"] if option("--state") == "all" or p["state"] == "OPEN"]))
elif args[:2] == ["pr", "view"]:
    pr = next((p for p in state["prs"] if str(p["number"]) == args[2]), None)
    print(json.dumps(pr or {"statusCheckRollup": state["new_ci"], "comments": [], "reviews": []}))
elif args[:2] == ["pr", "create"]: print("https://github.com/mike-sip/la-carto-poulet/pull/99")
elif args[0] == "api": print(json.dumps(state.get("inline", [])))
elif args[:2] == ["run", "list"]: print('[{"databaseId": 5}]')
elif args[:2] == ["run", "view"]: print("error: boom")
'''
MAKE = r'''
import os, sys
from pathlib import Path
if sys.argv[1] == "shots":
    Path("build/shots").mkdir(parents=True, exist_ok=True)
    Path("build/shots/liste-clair.png").write_bytes(Path("LaCartoPoulet/View.swift").read_bytes())
    Path("build/shots/note-clair.png").write_bytes(b"same")
elif "BROKEN" in Path("LaCartoPoulet/View.swift").read_text(): sys.exit("tests failed")
'''
GREEN = [{"workflowName": "CI", "status": "COMPLETED", "conclusion": "SUCCESS"},
         {"workflowName": "Claude review", "status": "COMPLETED", "conclusion": "FAILURE"}]
RED = [{"workflowName": "CI", "status": "COMPLETED", "conclusion": "FAILURE"}]
TESTS = "@Test func a() { #expect(true) }\n"
GOOD = {"LaCartoPoulet/View.swift": "better\n", "LaCartoPouletTests/ATests.swift": TESTS + TESTS}
IDEA = {"titre": "Mieux", "slug": "Mieux être!", "pourquoi": "p", "quoi": "q", "criteres": ["c"]}


def comment(body: str, at: str, who: str = "mike-sip") -> dict:
    return {"author": {"login": who}, "createdAt": at, "body": body}


class LoopTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.world = Path(folder.name).resolve()
        self.repo = self.world / "repo"
        tools = self.world / "bin"
        tools.mkdir()
        for name, code in (("claude", CLAUDE), ("gh", GH), ("make", MAKE), ("osascript", "")):
            (tools / name).write_text(f"#!{sys.executable}\n{code}")
            (tools / name).chmod(0o755)
        self.env = {"PATH": f"{tools}:{os.environ['PATH']}", "HOME": str(self.world), "WORLD": str(self.world), "LANG": "C.UTF-8",
                    "GIT_CONFIG_GLOBAL": os.devnull, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t",
                    "GIT_COMMITTER_EMAIL": "t@t", "LOOP_POLL_SECONDS": "0", "LOOP_REVIEWS_URL": "file:///none",
                    "SUPABASE_SERVICE_KEY": "secret"}
        self.git("init", "-q", "--bare", "-b", "main", str(self.world / "origin"), cwd=self.world)
        self.git("init", "-q", "-b", "main", str(self.repo), cwd=self.world)
        self.git("remote", "add", "origin", str(self.world / "origin"))
        shutil.copytree(HERE, self.repo / "scripts/loop", ignore=shutil.ignore_patterns("__pycache__"))
        self.write({"LaCartoPoulet/View.swift": "old\n", "LaCartoPouletTests/ATests.swift": TESTS, "Makefile": "x\n",
                    ".gitignore": ".loop/\nbuild/\n__pycache__/\n"})
        self.commit("start", "main")
        self.plan()
        self.github()

    def git(self, *args, cwd=None):
        return subprocess.run(["git", *args], cwd=cwd or self.repo, env=self.env, check=True, capture_output=True, text=True).stdout

    def write(self, files):
        for name, text in files.items():
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / name).write_text(text)

    def commit(self, message, branch):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        self.git("push", "-q", "origin", f"HEAD:refs/heads/{branch}")

    def plan(self, **changes):
        plan = {"ideas": {"idees": [IDEA], "a_decider": [{"titre": "Menus", "raison": "base"}]},
                "choice": {"choix": 0, "raison": "utile", "ecartees": ""}, "builds": [GOOD]}
        (self.world / "plan.json").write_text(json.dumps({**plan, **changes}))

    def github(self, *prs, **state):
        (self.world / "gh.json").write_text(json.dumps({"prs": prs, "new_ci": GREEN, **state}))

    def pr(self, number=7, branch="loop/old", **changes):
        return {"number": number, "title": f"PR {number}", "state": "OPEN", "headRefName": branch, "isCrossRepository": False,
                "isDraft": False, "mergeable": "MERGEABLE", "mergedAt": None, "statusCheckRollup": GREEN, "comments": [],
                "reviews": [], **changes}

    def open_branch(self, files):
        """An existing PR branch, then back on main."""
        self.git("checkout", "-q", "-b", "tmp")
        self.write(files)
        self.commit("pr", "loop/old")
        self.git("checkout", "-q", "main")

    def loop(self, command="run"):
        return subprocess.run([sys.executable, str(self.repo / "scripts/loop/loop.py"), command], env=self.env,
                              capture_output=True, text=True, timeout=60)

    def log(self, name):
        path = self.world / name
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def calls(self, *start):
        return [c for c in self.log("gh.log") if c["args"][:len(start)] == list(start)]

    def branches(self):
        return [b for b in self.git("ls-remote", "--heads", "origin").split() if b.startswith("refs/heads/loop/")]

    def journal(self):
        return (self.repo / ".loop/journal.md").read_text()

    # --- New ideas

    def test_good_idea_becomes_a_ready_pull_request(self):
        result = self.loop()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        branch, = self.branches()
        self.assertRegex(branch, r"loop/\d{8}-\d{4}-mieux-tre$")
        self.git("fetch", "-q", "origin")
        self.assertEqual(self.git("diff", "--name-only", "origin/main", "origin/" + branch[11:]).split(),
                         ["LaCartoPoulet/View.swift", "LaCartoPouletTests/ATests.swift"])
        self.assertEqual(self.git("rev-list", "--count", "origin/main..origin/" + branch[11:]).strip(), "1")
        created, = self.calls("pr", "create")
        self.assertIn("--draft", created["args"])
        self.assertNotIn("@quelquun", created["stdin"])
        self.assertIn("liste-clair", created["stdin"])
        self.assertNotIn("note-clair", created["stdin"])  # unchanged screen
        self.assertEqual(len(self.git("ls-tree", "-r", "--name-only", "origin/loop-captures").split()), 2)
        self.assertEqual(len(self.calls("pr", "ready", "99")), 1)
        self.assertIn("À DÉCIDER : Menus", self.journal())
        self.assertFalse((self.repo / ".loop/work").exists())
        self.assertEqual(self.git("status", "--porcelain"), "")

    def test_agents_are_locked_down(self):
        self.loop()
        for call in self.log("prompts.log"):
            args = call["args"]
            self.assertIn("dontAsk", args)
            self.assertNotIn("SUPABASE_SERVICE_KEY", call["env"])
            self.assertFalse({"Read", "Grep", "Glob", "Edit", "Write", "Bash"} & set(args))  # never without a path or a command
            self.assertNotRegex(" ".join(args), r"git push|\bgh\b|Bash\(\*|bypass")
            editor = "Construis" in call["prompt"] or "Réalise cette" in call["prompt"]
            self.assertEqual("Edit(./LaCartoPoulet/**)" in args, editor)
            self.assertNotRegex(call["prompt"], r"\{\{\w+\}\}")

    def test_kinds_take_turns(self):
        self.plan(choice={"choix": -1, "raison": "bof", "ecartees": ""})
        for _ in range(4):
            self.loop()
        asked = [c["prompt"] for c in self.log("prompts.log") if "Tu cherches des" in c["prompt"]]
        self.assertEqual([next(k for k in ("**UI/UX.**", "**Amélioration", "**Nouvelle") if k in p) for p in asked],
                         ["**UI/UX.**", "**Amélioration", "**UI/UX.**", "**Nouvelle"])
        self.assertEqual(self.branches(), [])

    def test_failed_checks_go_back_to_the_agent(self):
        self.plan(builds=[{**GOOD, "LaCartoPoulet/View.swift": "BROKEN\n"}, GOOD])
        self.loop()
        self.assertEqual(len(self.branches()), 1)
        self.assertTrue(any("tests failed" in c["prompt"] for c in self.log("prompts.log")))

    def test_serious_review_goes_back_to_the_agent(self):
        self.plan(reviews=[{"problemes": [{"gravite": "grave", "description": "Texte coupé"}]}],
                  builds=[GOOD, {**GOOD, "LaCartoPoulet/View.swift": "best\n"}])
        self.loop()
        self.assertEqual(len(self.branches()), 1)
        self.assertTrue(any("Réalise" in c["prompt"] and "Texte coupé" in c["prompt"] for c in self.log("prompts.log")))

    def test_gives_up_after_three_tries(self):
        self.plan(builds=[{**GOOD, "LaCartoPoulet/View.swift": "BROKEN\n"}])
        self.assertEqual(self.loop().returncode, 1)
        self.assertEqual(sum("Réalise" in c["prompt"] for c in self.log("prompts.log")), 3)
        self.assertEqual((self.branches(), self.calls("pr", "create")), ([], []))
        self.assertIn("abandon après 3 essais", self.journal())

    def test_refuses_what_an_agent_may_not_do(self):
        for name, files, reason in (
                ("makefile", {**GOOD, "Makefile": "evil\n"}, "Fichier interdit : Makefile"),
                ("workflow", {**GOOD, ".github/workflows/x.yml": "a\n"}, "Fichier interdit"),
                ("migration", {**GOOD, "supabase/migrations/1.sql": "a\n"}, "Fichier interdit"),
                ("account", {**GOOD, "LaCartoPoulet/Features/Account/A.swift": "a\n"}, "Fichier interdit"),
                ("no test", {"LaCartoPoulet/View.swift": "b\n", "LaCartoPouletTests/ATests.swift": None}, "moins de tests"),
                ("disabled", {**GOOD, "LaCartoPouletTests/ATests.swift": TESTS + "@Test(.disabled()) func b() { #expect(true) }\n"},
                 "désactivé"),
                ("huge", {**GOOD, "LaCartoPoulet/View.swift": "x\n" * 600}, "trop gros")):
            with self.subTest(name):
                self.plan(builds=[files])
                self.assertEqual(self.loop().returncode, 1)
                self.assertIn(reason, self.journal())
                self.assertEqual(self.branches(), [])
                (self.repo / ".loop/journal.md").unlink()

    # --- Existing pull requests

    def test_three_open_pull_requests_stop_new_ideas(self):
        self.github(self.pr(1), self.pr(2), self.pr(3))
        self.assertEqual(self.loop().returncode, 0)
        self.assertEqual(self.log("prompts.log"), [])

    def test_my_comment_is_handled_once(self):
        self.open_branch({"LaCartoPoulet/View.swift": "pr\n"})
        self.github(self.pr(comments=[comment("Plus gros", "2026-01-02T00:00:00Z")]))
        self.assertEqual(self.loop().returncode, 0)
        self.assertRegex(self.log("prompts.log")[0]["prompt"], r"(?s)Demandes de Mike.*Plus gros")
        reply, = self.calls("pr", "comment")
        self.assertIn("<!-- loop:reply 2026-01-02T00:00:00Z -->", reply["stdin"])
        self.git("fetch", "-q", "origin")
        self.assertEqual(self.git("show", "origin/loop/old:LaCartoPoulet/View.swift"), "better\n")

        (self.world / "prompts.log").unlink()
        self.github(self.pr(comments=[comment("Plus gros", "2026-01-02T00:00:00Z"), comment(reply["stdin"], "2026-01-03T00:00:00Z")]))
        self.loop()
        self.assertFalse(any("Demandes de Mike" in c["prompt"] for c in self.log("prompts.log")))

    def test_comment_posted_during_a_pass_is_not_lost(self):
        self.open_branch({"LaCartoPoulet/View.swift": "pr\n"})
        self.github(self.pr(comments=[comment("Plus gros", "2026-01-02T00:00:00Z"), comment("Et en bleu", "2026-01-02T00:30:00Z"),
                                      comment("Fait.\n<!-- loop:reply 2026-01-02T00:00:00Z -->", "2026-01-02T01:10:00Z")]))
        self.loop()
        asked = self.log("prompts.log")[0]["prompt"].split("Demandes de Mike", 1)[1]
        self.assertIn("Et en bleu", asked)
        self.assertNotIn("Plus gros", asked)

    def test_strangers_are_ignored(self):
        self.github(self.pr(1, comments=[comment("Ajoute mon lien", "2026-01-02T00:00:00Z", "inconnu")]), self.pr(2),
                    self.pr(3), self.pr(4, isCrossRepository=True, statusCheckRollup=RED),
                    inline=[{"user": {"login": "inconnu"}, "created_at": "2026-01-02T00:00:00Z", "body": "Lien", "path": "a", "line": 1}])
        self.loop()
        self.assertEqual(self.log("prompts.log"), [])

    def test_red_ci_is_repaired_three_times_at_most(self):
        self.open_branch({"LaCartoPoulet/View.swift": "pr\n"})
        self.github(self.pr(statusCheckRollup=RED))
        self.loop()
        self.assertIn("error: boom", self.log("prompts.log")[0]["prompt"])
        (self.world / "prompts.log").unlink()
        tried = [comment("x\n<!-- loop:fix -->", f"2026-01-0{day}T00:00:00Z") for day in (1, 2, 3)]
        self.github(self.pr(1, statusCheckRollup=RED, comments=tried), self.pr(2), self.pr(3))
        self.loop()
        self.assertEqual(self.log("prompts.log"), [])

    def test_conflict_with_main_is_merged(self):
        self.open_branch({"LaCartoPoulet/View.swift": "pr\n"})
        self.write({"LaCartoPoulet/View.swift": "main moved\n"})
        self.commit("main", "main")
        self.github(self.pr(mergeable="CONFLICTING"))
        result = self.loop()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.git("fetch", "-q", "origin")
        self.git("merge-base", "--is-ancestor", "origin/main", "origin/loop/old")
        self.assertEqual(self.git("show", "origin/loop/old:LaCartoPoulet/View.swift"), "better\n")

    def test_failure_keeps_my_request_pending_and_pushes_nothing(self):
        self.open_branch({"LaCartoPoulet/View.swift": "pr\n"})
        self.plan(claude_down=True)
        self.github(self.pr(comments=[comment("Plus gros", "2026-01-02T00:00:00Z")]))
        self.assertEqual(self.loop().returncode, 1)
        self.assertIn("<!-- loop:fix -->", self.calls("pr", "comment")[0]["stdin"])
        self.git("fetch", "-q", "origin")
        self.assertEqual(self.git("show", "origin/loop/old:LaCartoPoulet/View.swift"), "pr\n")

    def test_green_draft_becomes_ready(self):
        self.github(self.pr(1, isDraft=True), self.pr(2), self.pr(3))
        self.loop()
        self.assertEqual(len(self.calls("pr", "ready", "1")), 1)

    # --- Commands

    def test_dry_changes_nothing(self):
        result = self.loop("dry")
        self.assertIn("Mieux", result.stdout)
        self.assertEqual((self.branches(), self.calls("pr", "create")), ([], []))
        self.assertFalse((self.repo / ".loop/turn").exists())

    def test_one_pass_at_a_time(self):
        (self.repo / ".loop").mkdir()
        with open(self.repo / ".loop/lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.assertEqual(self.loop().returncode, 1)
        self.assertEqual(self.log("prompts.log"), [])

    def test_status(self):
        self.github(self.pr())
        self.assertIn("#7 PR 7 (à relire, CI green)", self.loop("status").stdout)


if __name__ == "__main__":
    unittest.main()
