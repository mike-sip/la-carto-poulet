#!/usr/bin/env python3
"""La boucle : finds one improvement, builds it, checks it and opens a pull request. Design: tasks/loop-design.md.

    loop.py run      one full pass          loop.py dry      ideas only, builds nothing
    loop.py status   open PRs and journal   loop.py on|off   nightly pass (launchd, 2 am)

Agents only read or edit files. Git pushes and every GitHub call are made here, never by an agent.
Standard library only, and Python 3.9 (the one macOS ships).
"""
from __future__ import annotations

import datetime as dt
import fcntl
import json
import os
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROMPTS = Path(__file__).resolve().parent / "prompts"
STATE = ROOT / ".loop"
OWNER = "mike-sip"
REPO = f"{OWNER}/la-carto-poulet"
APP_ID = "6826685589"
LAUNCHD = "fr.lacartopoulet.boucle"

MAX_OPEN = 3
MAX_TRIES = 3
MAX_LINES = 500  # added + removed, tests excluded; the prompt aims at 300
PASS_MINUTES = 90
KINDS = ["ui", "amelioration", "ui", "feature"]  # one turn each, over and over

# The only paths an agent may change, then the exceptions inside them.
ALLOWED = ("LaCartoPoulet/", "LaCartoPouletWidget/", "LaCartoPouletTests/", "SPEC.md")
FORBIDDEN = (
    "LaCartoPoulet/Features/Account/",             # sign-in, blocked users, account deletion
    "LaCartoPoulet/Features/Restaurant/ReportSheet.swift",
    "LaCartoPoulet/Services/AuthService.swift",
    "LaCartoPoulet/Services/Supabase.swift",
)
MARK = "<!-- loop"                                 # the loop comments with Mike's account: this tells them apart
FIX_MARK = MARK + ":fix -->"
REPLY_MARK = MARK + ":reply {} -->"               # holds the time of the last request it answers


class Failure(Exception):
    """This pass can't go on. The message is written for Mike."""


deadline = time.monotonic() + PASS_MINUTES * 60
spent = 0.0


def safe_env() -> dict:
    """No secret from the shell reaches an agent or the code it wrote; Claude's own login is kept."""
    keep = {"ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_AUTH_TOKEN"}
    return {k: v for k, v in os.environ.items()
            if k in keep or not re.search(r"KEY|TOKEN|SECRET|PASSWORD|SUPABASE", k)}


def run(*cmd: str, cwd: Path = ROOT, text: str | None = None, check: bool = True, env: dict | None = None):
    """Runs a command within what is left of the pass. A timeout kills its children too (xcodebuild has many)."""
    process = subprocess.Popen(cmd, cwd=cwd, env=env, text=True, start_new_session=True,
                               stdin=subprocess.PIPE if text is not None else subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        out, err = process.communicate(text, timeout=max(1, deadline - time.monotonic()))
    except BaseException as error:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()
        if isinstance(error, subprocess.TimeoutExpired):
            raise Failure(f"durée maximale atteinte ({PASS_MINUTES} min) pendant : {cmd[0]} {cmd[1]}") from None
        raise
    if check and process.returncode:
        raise Failure(f"{' '.join(cmd[:3])} a échoué : {(err or out).strip()[-600:]}")
    return subprocess.CompletedProcess(cmd, process.returncode, out, err)


def git(*args: str, cwd: Path = ROOT, **options) -> str:
    return run("git", *args, cwd=cwd, **options).stdout.strip()


def gh(*args: str, **options) -> str:
    return run("gh", *args, **options).stdout


# --- Journal ---------------------------------------------------------------------------------------------------------

def journal(line: str) -> None:
    STATE.mkdir(exist_ok=True)
    with open(STATE / "journal.md", "a") as file:
        file.write(f"- {dt.datetime.now():%Y-%m-%d %H:%M} {' '.join(line.split())}\n")


def read_journal(lines: int = 60) -> str:
    path = STATE / "journal.md"
    return "\n".join(path.read_text().splitlines()[-lines:]) if path.exists() else "(vide)"


def next_kind(peek: bool = False) -> str:
    """Turns are counted, not deduced from merged PRs: a kind without a good idea can't block the others."""
    path = STATE / "turn"
    turn = int(path.read_text()) if path.exists() else 0
    if not peek:
        STATE.mkdir(exist_ok=True)
        path.write_text(str(turn + 1))
    return KINDS[turn % len(KINDS)]


def notify(message: str) -> None:
    print(message)
    if shutil.which("osascript"):
        subprocess.run(["osascript", "-e", "on run argv", "-e",
                        'display notification (item 1 of argv) with title "La boucle du poulet"', "-e", "end run",
                        message], check=False, capture_output=True)


# --- Agents ----------------------------------------------------------------------------------------------------------

def obj(**properties) -> dict:
    return {"type": "object", "properties": properties, "required": list(properties), "additionalProperties": False}


def many(items: dict) -> dict:
    return {"type": "array", "items": items}


TEXT = {"type": "string"}
IDEA = obj(titre=TEXT, slug=TEXT, pourquoi=TEXT, quoi=TEXT, criteres=many(TEXT))
IDEAS = obj(idees=many(IDEA), a_decider=many(obj(titre=TEXT, raison=TEXT)))
CHOICE = obj(choix={"type": "integer"}, raison=TEXT, ecartees=TEXT)
BUILT = obj(resume=TEXT, reponse=TEXT, a_essayer=many(TEXT))
REVIEW = obj(problemes=many(obj(gravite={"type": "string", "enum": ["grave", "mineur"]}, description=TEXT)))

# Grep and Glob follow the Read rule: allowed bare, they could search the whole Mac.
READ = ["Read(./**)"]
EDIT = READ + [f"Edit(./{path}**)" if path.endswith("/") else f"Edit(./{path})" for path in ALLOWED] + [
    "Bash(make check-fast)", "Bash(make shots)", "Bash(git diff origin/main)", "Bash(git status)"]


def agent(prompt: str, schema: dict, cwd: Path, allowed: list[str], **values: str) -> dict:
    """One headless Claude Code session; returns its answer, checked against the schema by the CLI."""
    global spent
    text = (PROMPTS / f"{prompt}.md").read_text()
    # One pass over the template, so a value that holds "{{…}}" is never expanded.
    text = re.sub(r"\{\{(\w+)\}\}", lambda match: values[match[1]], text)
    command = ["claude", "-p", "--output-format", "json", "--json-schema", json.dumps(schema),
               "--permission-mode", "dontAsk", "--no-session-persistence",
               # Not my own settings: a permission I once granted by hand must not apply here.
               "--setting-sources", "project", "--strict-mcp-config",
               "--tools", ",".join(sorted({"Grep", "Glob"} | {rule.split("(")[0] for rule in allowed} | ({"Write"} if allowed == EDIT else set()))),
               "--allowedTools", *allowed]
    if allowed == EDIT:
        command += ["--disallowedTools", *[f"Edit(./{path}**)" if path.endswith("/") else f"Edit(./{path})" for path in FORBIDDEN]]
    if os.environ.get("LOOP_MODEL"):
        command += ["--model", os.environ["LOOP_MODEL"]]
    result = run(*command, cwd=cwd, text=text, check=False, env=safe_env())
    try:
        answer = json.loads(result.stdout)
    except ValueError:
        raise Failure(f"Claude n'a pas répondu ({prompt}) : {(result.stderr or result.stdout).strip()[-300:]}") from None
    spent += answer.get("total_cost_usd") or 0
    if answer.get("is_error") or not isinstance(answer.get("structured_output"), dict):
        raise Failure(f"Claude s'est arrêté sans réponse exploitable ({prompt}) : {str(answer.get('result'))[:300]}")
    return answer["structured_output"]


# --- Checks the script makes itself ----------------------------------------------------------------------------------

def is_allowed(path: str) -> bool:
    return path.startswith(ALLOWED) and not path.startswith(FORBIDDEN)


def rule_problems(tree: Path) -> list[str]:
    """What the committed branch breaks, compared with main."""
    names = [n for n in git("diff", "--no-renames", "--name-only", "-z", "origin/main...HEAD", cwd=tree).split("\0") if n]
    if not names:
        return ["Aucun changement."]
    problems = [f"Fichier interdit : {name}. Annule ce changement." for name in names if not is_allowed(name)]
    base = git("merge-base", "origin/main", "HEAD", cwd=tree)

    def tests(ref: str) -> int:
        found = run("git", "grep", "-hoE", "@Test|#expect|#require", ref, "--", "LaCartoPouletTests", cwd=tree, check=False)
        return len(found.stdout.splitlines())

    if tests("HEAD") < tests(base):
        problems.append("Il y a moins de tests ou de vérifications qu'avant. Remets-les.")
    size = 0
    for row in git("diff", "--no-renames", "--numstat", "origin/main...HEAD", cwd=tree).splitlines():
        added, removed, name = row.split("\t")
        if added != "-" and not name.startswith("LaCartoPouletTests/"):
            size += int(added) + int(removed)
    if size > MAX_LINES:
        problems.append(f"Changement trop gros : {size} lignes hors tests, {MAX_LINES} au maximum. Réduis-le.")
    added_lines = [line for line in git("diff", "origin/main...HEAD", cwd=tree).splitlines()
                   if line.startswith("+") and not line.startswith("+++")]
    if any(re.search(r"\.disabled\(|withKnownIssue|XCTSkip", line) for line in added_lines):
        problems.append("Un test est désactivé. Réactive-le.")
    if any(re.match(r"\+(<<<<<<<|>>>>>>>) ", line) for line in added_lines):
        problems.append("Il reste des marqueurs de conflit git.")
    return problems


def shots(tree: Path, name: str) -> Path | None:
    """Pictures of the main screens. Never blocks a pass: the PR says when they are missing."""
    source, target = tree / "build/shots", tree / "build" / name
    shutil.rmtree(source, ignore_errors=True)
    shutil.rmtree(target, ignore_errors=True)
    if run("make", "shots", cwd=tree, check=False, env=safe_env()).returncode or not list(source.glob("*.png")):
        return None
    source.rename(target)
    return target


def commit(tree: Path, message: str) -> None:
    git("add", "-A", cwd=tree)
    if git("status", "--porcelain", cwd=tree) or (Path(git("rev-parse", "--absolute-git-dir", cwd=tree)) / "MERGE_HEAD").exists():
        git("commit", "-q", "-m", message, cwd=tree)


def build(tree: Path, prompt: str, message: str, task: str) -> tuple[dict, list[str]]:
    """Agent, then our own checks, at most MAX_TRIES times. Returns the agent's answer and the minor remarks."""
    feedback = "(premier essai)"
    for attempt in range(1, MAX_TRIES + 1):
        built = agent(prompt, BUILT, tree, EDIT, tache=task, retour=feedback)
        commit(tree, message)
        # First of all: a forbidden file could be the Makefile the next line runs.
        problems = rule_problems(tree)
        if not problems:
            checks = run("make", "check-fast", cwd=tree, check=False, env=safe_env())
            if checks.returncode:
                problems = ["make check-fast échoue :\n" + (checks.stdout + checks.stderr)[-5000:]]
        minor = []
        if not problems:
            shots(tree, "apres")
            found = agent("relire", REVIEW, tree, READ, tache=task,
                          diff=git("diff", "origin/main...HEAD", cwd=tree)[:120_000])["problemes"]
            problems = [p["description"] for p in found if p["gravite"] == "grave"]
            minor = [p["description"] for p in found if p["gravite"] == "mineur"]
        if not problems:
            return built, minor
        print(f"essai {attempt}/{MAX_TRIES} : {problems[0][:200]}")
        feedback = "\n\n".join(problems)
    raise Failure(f"abandon après {MAX_TRIES} essais : {feedback[:400]}")


# --- GitHub ----------------------------------------------------------------------------------------------------------

def quiet(text: str) -> str:
    """Agent text goes public under Mike's name: it must not ping anyone, nor pass for one of our markers."""
    return re.sub(r"@(?=\w)", "@\u200b", text).replace("<!--", "&lt;!--")


def pull_requests(state: str, fields: str) -> list[dict]:
    found = json.loads(gh("pr", "list", "-R", REPO, "--label", "loop", "--state", state, "--limit", "100", "--json",
                          "number,title,isCrossRepository,headRefName," + fields))
    # The repo is public: never check out a stranger's branch, even mislabelled.
    return [pr for pr in found if not pr["isCrossRepository"] and pr["headRefName"].startswith("loop/")]


def ci_state(pr: dict) -> str:
    """'green', 'red' or 'pending'. Only our CI counts: a red Claude review may just be an expired token."""
    checks = [c for c in pr["statusCheckRollup"] or [] if c.get("workflowName") == "CI"]
    if any(c["conclusion"] in ("FAILURE", "TIMED_OUT", "STARTUP_FAILURE") for c in checks):
        return "red"
    done = checks and all(c["status"] == "COMPLETED" and c["conclusion"] in ("SUCCESS", "SKIPPED", "NEUTRAL") for c in checks)
    return "green" if done else "pending"


def comments(number: int) -> list[dict]:
    """Every comment made with Mike's account, oldest first; the loop's own are recognised by MARK."""
    pr = json.loads(gh("pr", "view", str(number), "-R", REPO, "--json", "comments,reviews"))
    found = [(c["author"], c["createdAt"], c["body"], "") for c in pr["comments"]]
    found += [(r["author"], r["submittedAt"], r["body"], "") for r in pr["reviews"] if r["submittedAt"]]
    inline = json.loads(gh("api", "--paginate", f"repos/{REPO}/pulls/{number}/comments"))
    found += [(c["user"], c["created_at"], c["body"], f"{c['path']} ligne {c.get('line') or '?'} : ") for c in inline]
    return sorted(({"at": at, "body": place + body, "mine": MARK in body} for author, at, body, place in found
                   if author and author["login"] == OWNER and body.strip()), key=lambda c: c["at"])


def pending(all_comments: list[dict]) -> tuple[list[dict], int]:
    """Mike's comments the loop hasn't answered yet, and how many repairs it has tried since his last one."""
    # Not the time of the reply: a comment posted while the pass was running is older than it, yet unread.
    answered = max((at for c in all_comments for at in re.findall(MARK + r":reply (\S+) -->", c["body"])), default="")
    todo = [c for c in all_comments if not c["mine"] and c["at"] > answered]
    last = max((c["at"] for c in all_comments if not c["mine"]), default="")
    return todo, sum(FIX_MARK in c["body"] and c["at"] > last for c in all_comments)


def say(number: int, mark: str, text: str) -> None:
    gh("pr", "comment", str(number), "-R", REPO, "--body-file", "-", text=f"{quiet(text)}\n\n{mark}")


def push(tree: Path, branch: str) -> None:
    git("push", "-q", "origin", f"HEAD:refs/heads/{branch}", cwd=tree, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})


def publish_shots(tree: Path, branch: str) -> str:
    """Puts changed pictures on the `loop-captures` branch, without a checkout, and returns their Markdown."""
    before, after = tree / "build/avant", tree / "build/apres"
    if not after.is_dir():
        return "Captures indisponibles pour ce passage."
    changed = [p for p in sorted(after.glob("*.png"))
               if not (before / p.name).exists() or (before / p.name).read_bytes() != p.read_bytes()]
    if not changed:
        return "Aucun des écrans capturés ne change."
    with tempfile.TemporaryDirectory() as folder:
        env = {**os.environ, "GIT_INDEX_FILE": f"{folder}/index", "GIT_TERMINAL_PROMPT": "0"}
        parent = []
        if git("ls-remote", "origin", "refs/heads/loop-captures"):
            git("fetch", "-q", "origin", "+refs/heads/loop-captures:refs/remotes/origin/loop-captures")
            parent = ["-p", "origin/loop-captures"]
            git("read-tree", "origin/loop-captures", env=env)
        rows = []
        for picture in changed:
            cells = [picture.stem]
            for side in (before, after):
                if not (side / picture.name).exists():
                    cells.append("nouveau")
                    continue
                path = f"{branch}/{side.name}-{picture.name}"
                blob = git("hash-object", "-w", str(side / picture.name))
                git("update-index", "--add", "--cacheinfo", f"100644,{blob},{path}", env=env)
                cells.append(f'<img width="240" src="https://raw.githubusercontent.com/{REPO}/SHA/{path}">')
            rows.append("| " + " | ".join(cells) + " |")
        sha = git("commit-tree", git("write-tree", env=env), *parent, "-m", f"Captures de {branch}")
        git("push", "-q", "origin", f"{sha}:refs/heads/loop-captures", env=env)
    return "| Écran | Avant | Après |\n|---|---|---|\n" + "\n".join(rows).replace("/SHA/", f"/{sha}/")


def bullets(items: list[str], empty: str) -> str:
    return "\n".join(f"- {quiet(item)}" for item in items) or empty


def wait_for_ci(number: int) -> str:
    """Follows CI until 5 minutes before the end of the pass; the next pass picks up what is left."""
    pause = float(os.environ.get("LOOP_POLL_SECONDS", "30"))
    while time.monotonic() < deadline - 300:
        time.sleep(pause)
        state = ci_state(json.loads(gh("pr", "view", str(number), "-R", REPO, "--json", "statusCheckRollup")))
        if state != "pending":
            return state
    return "pending"


def settle(number: int, title: str) -> None:
    state = wait_for_ci(number)
    if state == "green":
        gh("pr", "ready", str(number), "-R", REPO)
        notify(f"PR #{number} prête à relire : {title}")
    else:
        notify(f"PR #{number} : CI {'en échec' if state == 'red' else 'encore en cours'}, reprise au prochain passage")


# --- A pass ----------------------------------------------------------------------------------------------------------

class Tree:
    """A throwaway worktree, detached so that it never touches a branch of this checkout."""

    def __init__(self, ref: str):
        self.path = STATE / "work"
        self.ref = ref

    def __enter__(self) -> Path:
        self.__exit__()
        git("worktree", "add", "-q", "--detach", str(self.path), self.ref)
        return self.path

    def __exit__(self, *_) -> None:
        subprocess.run(["git", "worktree", "remove", "--force", str(self.path)], cwd=ROOT, capture_output=True)
        shutil.rmtree(self.path, ignore_errors=True)
        subprocess.run(["git", "worktree", "prune"], cwd=ROOT, capture_output=True)


def repair(prs: list[dict]) -> bool:
    """Handles the first open PR that needs work. True when one did: the pass ends there."""
    for pr in prs:  # costs nothing, so not a pass on its own
        if pr["isDraft"] and ci_state(pr) == "green" and pr["mergeable"] != "CONFLICTING":
            gh("pr", "ready", str(pr["number"]), "-R", REPO)
            notify(f"PR #{pr['number']} prête à relire : {pr['title']}")
    waiting = []
    for pr in prs:
        asked, fixes = pending(comments(pr["number"]))
        conflict = pr["mergeable"] == "CONFLICTING"
        if fixes >= MAX_TRIES:
            continue  # stuck: a new comment from Mike starts the count again
        if asked:
            waiting.append((0, pr["number"], pr, asked, conflict))
        elif conflict or ci_state(pr) == "red":
            waiting.append((1, pr["number"], pr, asked, conflict))
    if not waiting:
        return False
    _, number, pr, asked, conflict = min(waiting, key=lambda w: w[:2])
    print(f"Reprise de la PR #{number} : {pr['title']}")
    branch = pr["headRefName"]
    mark = REPLY_MARK.format(asked[-1]["at"]) if asked else FIX_MARK
    git("fetch", "-q", "origin", f"+refs/heads/{branch}:refs/remotes/origin/{branch}")
    with Tree(f"origin/{branch}") as tree:
        task = f"Pull request existante : {pr['title']}\n"
        if asked:
            task += "\nDemandes de Mike, à traiter toutes :\n" + "\n---\n".join(c["body"] for c in asked)
        if ci_state(pr) == "red":
            task += "\nLa CI échoue. Fin du journal :\n" + ci_log(branch)
        merge = run("git", "merge", "--no-edit", "origin/main", cwd=tree, check=False)
        if merge.returncode:
            task += "\nLa fusion de main crée des conflits, marqués dans les fichiers. Résous-les en gardant les deux intentions :\n"
            task += git("diff", "--name-only", "--diff-filter=U", cwd=tree)
        try:
            shots(tree, "avant") if not merge.returncode else None
            built, minor = build(tree, "corriger", f"Boucle : reprise de la PR #{number}", task)
            push(tree, branch)
        except Failure as failure:
            global deadline
            deadline = max(deadline, time.monotonic() + 60)  # out of time or not, say so on the PR
            # FIX_MARK even for Mike's requests: they stay unanswered, so the next pass tries again.
            say(number, FIX_MARK, f"Je n'ai pas réussi à corriger cette PR : {failure}\n\nRien n'a été poussé.")
            raise
        say(number, mark, f"{built['reponse']}\n\n**À essayer sur l'iPhone**\n{bullets(built['a_essayer'], 'Rien de particulier.')}"
            + (f"\n\n**Remarques mineures**\n{bullets(minor, '')}" if minor else ""))
        journal(f"PR #{number} reprise : {built['reponse'][:200]}")
    settle(number, pr["title"]) if pr["isDraft"] else notify(f"PR #{number} mise à jour : {pr['title']}")
    return True


def ci_log(branch: str) -> str:
    runs = json.loads(gh("run", "list", "-R", REPO, "--branch", branch, "--workflow", "ci.yml", "--status", "failure",
                         "--limit", "1", "--json", "databaseId"))
    if not runs:
        return "(introuvable)"
    return run("gh", "run", "view", str(runs[0]["databaseId"]), "-R", REPO, "--log-failed", check=False).stdout[-6000:]


def app_store_reviews() -> str:
    """Latest public French reviews. Best effort: Apple's feed is old and sometimes empty."""
    url = f"https://itunes.apple.com/fr/rss/customerreviews/id={APP_ID}/sortBy=mostRecent/json"
    try:
        with urllib.request.urlopen(os.environ.get("LOOP_REVIEWS_URL", url), timeout=20) as reply:
            entries = json.load(reply)["feed"].get("entry", [])
        entries = entries if isinstance(entries, list) else [entries]
        lines = [f"{e['im:rating']['label']}/5 {e['title']['label']} : {e['content']['label'][:500]}"
                 for e in entries if "im:rating" in e]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return "(indisponibles)"
    return "\n".join(lines[:40]) or "(aucun)"


def history() -> str:
    """What became of earlier ideas. Closed without a merge means refused, and Mike's comments say why."""
    lines = []
    for pr in pull_requests("all", "state,mergedAt,comments"):
        verdict = {"MERGED": f"fusionnée le {(pr['mergedAt'] or '')[:10]}", "CLOSED": "REFUSÉE", "OPEN": "en attente"}[pr["state"]]
        why = [c["body"][:300] for c in pr["comments"] if (c["author"] or {}).get("login") == OWNER and MARK not in c["body"]]
        lines.append(f"#{pr['number']} {pr['title']} : {verdict}. {' / '.join(why)}")
    return "\n".join(lines) or "(aucune)"


def find_idea(tree: Path, kind: str) -> dict | None:
    pictures = shots(tree, "avant") if kind == "ui" else None
    allowed = READ + (["WebFetch(domain:developer.apple.com)"] if kind == "ui" else [])
    known = {"passe": history(), "journal": read_journal(), "aujourdhui": dt.date.today().isoformat()}
    found = agent("chercher", IDEAS, tree, allowed, consigne=(PROMPTS / f"type-{kind}.md").read_text(), avis=app_store_reviews(),
                  captures=f"Captures des écrans actuels dans {pictures.relative_to(tree)}/ : regarde-les toutes."
                  if pictures else "Pas de captures pour ce passage.", **known)
    seen = read_journal(100_000)
    for idea in found["a_decider"]:
        if idea["titre"] not in seen:
            journal(f"À DÉCIDER : {idea['titre']} ({idea['raison']})")
    ideas = found["idees"]
    for number, idea in enumerate(ideas):
        print(f"{number}. {idea['titre']}\n   {idea['pourquoi']}")
    if not ideas:
        return None
    choice = agent("choisir", CHOICE, tree, READ, type=kind, idees=json.dumps(ideas, ensure_ascii=False, indent=1), **known)
    print(f"Choix : {choice['choix']}. {choice['raison']}")
    if not 0 <= choice["choix"] < len(ideas):
        journal(f"[{kind}] aucune idée retenue : {choice['raison']}")
        return None
    return {**ideas[choice["choix"]], "raison": choice["raison"], "ecartees": choice["ecartees"]}


def invent(kind: str) -> None:
    with Tree("origin/main") as tree:
        idea = find_idea(tree, kind)
        if not idea:
            return notify("Aucune idée assez bonne cette fois, rien n'a été codé")
        if not (tree / "build/avant").is_dir():
            shots(tree, "avant")
        slug = re.sub(r"[^a-z0-9]+", "-", idea["slug"].lower()).strip("-")[:40] or "idee"
        branch = f"loop/{dt.datetime.now():%Y%m%d-%H%M}-{slug}"
        title = quiet(" ".join(idea["titre"].split()))[:100]
        task = "\n\n".join([idea["titre"], idea["pourquoi"], idea["quoi"], "Critères :\n" + "\n".join(f"- {c}" for c in idea["criteres"])])
        try:
            built, minor = build(tree, "construire", title, task)
        except Failure as failure:
            raise Failure(f"[{kind}] {idea['titre']} : {failure}") from None
        # One commit for Mike to read, whatever the number of tries.
        git("reset", "-q", "--soft", "origin/main", cwd=tree)
        commit(tree, title)
        try:
            pictures = publish_shots(tree, branch)
        except Failure as failure:
            pictures = f"Captures non publiées : {quiet(str(failure))}"
        body = "\n\n".join([
            quiet(built["resume"]),
            "## Pourquoi\n" + quiet(f"{idea['pourquoi']}\n\n{idea['raison']}"),
            "## Écarté\n" + (quiet(idea["ecartees"]) or "Rien."),
            "## Captures\n" + pictures,
            "## À essayer sur l'iPhone\n" + bullets(built["a_essayer"], "Rien de particulier."),
            "## Remarques mineures de la relecture\n" + bullets(minor, "Aucune."),
            "---\nPR ouverte par la boucle (`scripts/loop`). Commente pour demander un changement ; ferme-la, avec la raison, "
            "pour qu'elle ne repropose pas l'idée.",
        ])
        for label, color in (("loop", "FFC425"), (f"loop:{kind}", "8A4B0F")):
            gh("label", "create", label, "-R", REPO, "--force", "--color", color)
        push(tree, branch)
        url = gh("pr", "create", "-R", REPO, "--draft", "--base", "main", "--head", branch, "--title", title,
                 "--label", "loop", "--label", f"loop:{kind}", "--body-file", "-", text=body).strip().splitlines()[-1]
        journal(f"[{kind}] {idea['titre']} : {url}")
    settle(int(url.rsplit("/", 1)[1]), title)


def one_pass(dry: bool) -> None:
    for tool in ("git", "gh", "claude", "make"):
        if not shutil.which(tool):
            raise Failure(f"{tool} est introuvable")
    git("fetch", "-q", "origin", "+refs/heads/main:refs/remotes/origin/main")
    if dry:
        with Tree("origin/main") as tree:
            find_idea(tree, next_kind(peek=True))
        return
    prs = pull_requests("open", "isDraft,mergeable,statusCheckRollup")
    if repair(prs):
        return
    if len(prs) >= MAX_OPEN:
        return notify(f"{len(prs)} PR t'attendent : la boucle n'en ouvre pas d'autre")
    invent(next_kind())


def status() -> None:
    for pr in pull_requests("open", "isDraft,mergeable,statusCheckRollup"):
        print(f"#{pr['number']} {pr['title']} ({'brouillon' if pr['isDraft'] else 'à relire'}, CI {ci_state(pr)})")
    print(f"\nProchain type : {next_kind(peek=True)}\n\nDerniers passages :\n{read_journal(10)}")
    print("\nÀ décider :\n" + ("\n".join(l for l in read_journal(100_000).splitlines() if "À DÉCIDER" in l) or "(rien)"))


def schedule(on: bool) -> None:
    path = Path.home() / "Library/LaunchAgents" / f"{LAUNCHD}.plist"
    domain = f"gui/{os.getuid()}"
    subprocess.run(["launchctl", "bootout", f"{domain}/{LAUNCHD}"], capture_output=True)
    if not on:
        path.unlink(missing_ok=True)
        return print("Passage de nuit coupé.")
    STATE.mkdir(exist_ok=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    log = str(STATE / "nuit.log")
    path.write_bytes(plistlib.dumps({
        "Label": LAUNCHD, "WorkingDirectory": str(ROOT), "StandardOutPath": log, "StandardErrorPath": log,
        # caffeinate: the Mac stays awake for the pass. launchd starts a missed one when the Mac wakes up.
        "ProgramArguments": ["/usr/bin/caffeinate", "-i", sys.executable, str(Path(__file__).resolve()), "run"],
        "EnvironmentVariables": {"PATH": os.environ["PATH"], "LANG": "fr_FR.UTF-8",
                                 **{k: os.environ[k] for k in ("SIMULATOR", "LOOP_MODEL") if k in os.environ}},
        "StartCalendarInterval": {"Hour": 2, "Minute": 0},
    }))
    run("launchctl", "bootstrap", domain, str(path))
    print("Un passage chaque nuit à 2 h. `make loop-off` pour couper.")


def main() -> int:
    command = sys.argv[1] if len(sys.argv) == 2 else ""
    if command not in ("run", "dry", "status", "on", "off"):
        print(__doc__)
        return 2
    if command == "status":
        status()
        return 0
    if command in ("on", "off"):
        schedule(command == "on")
        return 0
    STATE.mkdir(exist_ok=True)
    with open(STATE / "lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            print("Un passage est déjà en cours.")
            return 1
        try:
            one_pass(dry=command == "dry")
            return 0
        except Failure as failure:
            journal(f"ÉCHEC {failure}")
            notify(f"Passage arrêté : {str(failure)[:300]}")
            return 1
        finally:
            if spent:
                journal(f"coût estimé du passage : {spent:.2f} $ (équivalent API)")


if __name__ == "__main__":
    sys.exit(main())
