"""Edit the body of a GitHub issue, pull request, or comment, with guards.

    gh-body-edit (issue|pr|comment) ID --replace OLD NEW
    gh-body-edit pr ID --relink-commits

ID is a number or URL. For a comment, it is the comment's id, or its URL
(...#issuecomment-<id>); this covers comments on issues and the
conversation comments of pull requests.

OLD and NEW are files. The text of OLD must occur exactly once in the
body, or the run aborts. To insert or delete lines, put the line next
to them in both files, so no blank line is left. NEW may be empty. The
body is fetched again right before writing and must still match the
copy that was edited, or the run aborts, since the person may edit on
the web at the same time. The body's line endings (CRLF after a web
edit) are kept: the files are read as LF and converted, and their final
newline is not part of the text. After writing, the body is fetched once
more and compared with what was written. Output is one line: OK,
ABORT: <reason>, or FAIL.

--relink-commits points the body's links to the pull request's own
commits (.../pull/<N>/commits/<sha>) at the commits the pull request has
now, after a force push. Each old commit is matched to a current one by
subject, else by patch id; the short SHA shown in the link text changes
with the URL. A link to a file at a commit (.../blob/<sha>/...) that is
neither the pull request's nor on its base branch is repinned the same
way when the file is identical at the old and the new commit, so its
line anchor still points at the same lines; a file that differs aborts
the run, naming the link: fix it with --replace first. The pairs are
printed to stderr first, and if any old commit has no match the run
aborts and writes nothing.
"""

import argparse
import difflib
import json
import re
import subprocess
import sys
import urllib.parse


def run(cmd, stdin=None):
    proc = subprocess.run(cmd, input=stdin, capture_output=True)
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr.decode("utf-8", "replace"))
        sys.exit(proc.returncode)
    return proc.stdout


def gh(args, stdin=None):
    return run(["gh", *args], stdin)


def try_run(cmd, stdin=None):
    proc = subprocess.run(cmd, input=stdin, capture_output=True)
    return proc.stdout if proc.returncode == 0 else None


def comment_path(ident, repo):
    m = re.search(r"github\.com/([^/]+/[^/]+)/(?:issues|pull)/\d+"
                  r"#issuecomment-(\d+)", ident)
    if m:
        return f"repos/{m[1]}/issues/comments/{m[2]}"
    if not ident.isdigit():
        abort(f"not a comment id or comment URL: {ident}")
    # gh api fills {owner}/{repo} from the current directory's repository.
    return f"repos/{repo or '{owner}/{repo}'}/issues/comments/{ident}"


def fetch(kind, ident, repo):
    if kind == "comment":
        return json.loads(gh(["api", comment_path(ident, repo)]))["body"]
    flags = ["--repo", repo] if repo else []
    out = gh([kind, "view", ident, *flags, "--json", "body"])
    return json.loads(out)["body"]


def write(kind, ident, repo, body):
    if kind == "comment":
        gh(["api", "-X", "PATCH", comment_path(ident, repo),
            "-H", "Content-Type: application/json", "--input", "-"],
           stdin=json.dumps({"body": body}).encode("utf-8"))
        return
    flags = ["--repo", repo] if repo else []
    gh([kind, "edit", ident, *flags, "--body-file", "-"],
       stdin=body.encode("utf-8"))


def read_text(path, eol, required):
    text = open(path, "rb").read().decode("utf-8").replace("\r\n", "\n")
    if text.endswith("\n"):
        text = text[:-1]
    if required and not text:
        abort(f"{path} is empty")
    return text.replace("\n", eol)


def abort(reason):
    print(f"ABORT: {reason}")
    sys.exit(1)


def show_diff(old, new, old_name, new_name):
    lines = difflib.unified_diff(
        old.splitlines(keepends=True), new.splitlines(keepends=True),
        old_name, new_name)
    sys.stderr.writelines(lines)


def replace(body, old, new):
    count = body.count(old)
    if count != 1:
        abort(f"OLD found {count} times")
    return body.replace(old, new, 1)


def commit_subject(owner_repo, sha):
    # The old commits are usually still in the local repository after a
    # force push; GitHub keeps serving them by SHA as well.
    out = try_run(["git", "log", "-1", "--format=%s", sha])
    if out is not None:
        return out.decode("utf-8").strip()
    out = gh(["api", f"repos/{owner_repo}/commits/{sha}",
              "--jq", ".commit.message"])
    return out.decode("utf-8").split("\n", 1)[0].strip()


def patch_id(owner_repo, sha):
    diff = try_run(["git", "show", "--format=", sha])
    if diff is None:
        diff = gh(["api", "-H", "Accept: application/vnd.github.diff",
                   f"repos/{owner_repo}/commits/{sha}"])
    out = run(["git", "patch-id", "--stable"], stdin=diff).decode()
    return out.split()[0] if out.strip() else None


def file_oid(owner_repo, sha, path):
    out = try_run(["git", "rev-parse", "--verify", "-q", f"{sha}:{path}"])
    if out is None:
        out = try_run(["gh", "api", f"repos/{owner_repo}/contents/"
                       + urllib.parse.quote(path) + f"?ref={sha}",
                       "--jq", ".sha"])
    if out is None:
        return None
    return out.decode().strip() or None


def blob_path(rest):
    return urllib.parse.unquote(re.split(r"[#?]", rest[1:], maxsplit=1)[0])


def on_base(owner_repo, base, sha):
    out = try_run(["gh", "api", f"repos/{owner_repo}/compare/{base}...{sha}",
                   "--jq", ".status"])
    return out is not None and out.decode().strip() in ("behind", "identical")


def match_commits(owner_repo, stale, current):
    pairs, subjects, taken, pids = {}, {}, set(), {}
    for sha in stale:
        subject = commit_subject(owner_repo, sha)
        subjects[sha] = subject
        same = [oid for oid, s in current.items()
                if s == subject and oid not in taken]
        if len(same) != 1:
            if not pids:
                pids = {oid: patch_id(owner_repo, oid) for oid in current}
            pid = patch_id(owner_repo, sha)
            same = [oid for oid, p in pids.items()
                    if pid and p == pid and oid not in taken]
        if len(same) == 1:
            pairs[sha] = same[0]
            taken.add(same[0])
    return pairs, subjects


def swap_sha(m, new):
    # m[1] is the markdown link text with its "](", when there is one; a
    # short SHA in it is a prefix of the old one and changes with the URL.
    old = m[3].lower()
    text = re.sub(
        r"\b[0-9a-f]{7,40}\b",
        lambda s: new[:len(s[0])] if old.startswith(s[0]) else s[0],
        m[1] or "")
    return text + m[0][len(m[1] or ""):].replace(m[3], new, 1)


def relink(ident, repo):
    flags = ["--repo", repo] if repo else []
    pr = json.loads(gh(["pr", "view", ident, *flags, "--json",
                        "body,url,number,commits,baseRefName"]))
    owner_repo = re.search(r"github\.com/([^/]+/[^/]+)/pull/",
                           pr["url"])[1]
    prefix = r"(\[[^\]\n]*\]\()?(https://github\.com/" + re.escape(owner_repo)
    commit_link = re.compile(
        prefix + r"/pull/" + str(pr["number"]) + r"/commits/)([0-9a-f]{40})",
        re.IGNORECASE)
    blob_link = re.compile(prefix + r"/blob/)([0-9a-f]{40})(/[^\s)]*)",
                           re.IGNORECASE)
    body = pr["body"]
    current = {c["oid"]: c["messageHeadline"] for c in pr["commits"]}

    stale_blobs = [m for m in blob_link.finditer(body)
                   if m[3].lower() not in current
                   and not on_base(owner_repo, pr["baseRefName"], m[3])]
    stale = list(dict.fromkeys(
        [m[3].lower() for m in commit_link.finditer(body)
         if m[3].lower() not in current]
        + [m[3].lower() for m in stale_blobs]))
    if not stale:
        print("OK: no change")
        sys.exit(0)
    pairs, subjects = match_commits(owner_repo, stale, current)
    for sha in stale:
        if sha in pairs:
            sys.stderr.write(
                f"{sha[:7]} -> {pairs[sha][:7]}  {subjects[sha]}\n")
    unmatched = [f"{sha[:7]} ({subjects[sha]})" for sha in stale
                 if sha not in pairs]
    if unmatched:
        abort("no current commit matches " + ", ".join(unmatched))

    def same_file(m):
        old, path = m[3].lower(), blob_path(m[4])
        oid = file_oid(owner_repo, old, path)
        return oid is not None and oid == file_oid(owner_repo, pairs[old],
                                                   path)

    changed = list(dict.fromkeys(
        m[2] + m[3] + m[4] for m in stale_blobs if not same_file(m)))
    if changed:
        abort("links to a file that changed between the old commit and "
              "its match: " + ", ".join(changed)
              + "; fix them with --replace first")
    new = commit_link.sub(lambda m: swap_sha(m, pairs[m[3].lower()]), body)
    return body, blob_link.sub(
        lambda m: swap_sha(m, pairs[m[3].lower()])
        if m[3].lower() in pairs else m[0], new)


def main():
    parser = argparse.ArgumentParser(
        prog="gh-body-edit",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("kind", choices=["issue", "pr", "comment"])
    parser.add_argument("ident", metavar="ID", help="number or URL")
    parser.add_argument("-R", "--repo", metavar="OWNER/REPO")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--replace", nargs=2, metavar=("OLD", "NEW"))
    group.add_argument("--relink-commits", action="store_true")
    args = parser.parse_args()

    if args.relink_commits:
        if args.kind != "pr":
            abort("--relink-commits works on a pull request only")
        base, body = relink(args.ident, args.repo)
    else:
        base = fetch(args.kind, args.ident, args.repo)
        eol = "\r\n" if "\r\n" in base else "\n"
        old = read_text(args.replace[0], eol, required=True)
        new = read_text(args.replace[1], eol, required=False)
        body = replace(base, old, new)
    if body == base:
        print("OK: no change")
        return

    again = fetch(args.kind, args.ident, args.repo)
    if again != base:
        show_diff(base, again, "fetched", "now")
        abort("body changed since fetch")
    write(args.kind, args.ident, args.repo, body)
    after = fetch(args.kind, args.ident, args.repo)
    if after != body:
        show_diff(body, after, "written", "fetched")
        print("FAIL: body after write differs from what was written")
        sys.exit(1)
    print("OK")


if __name__ == "__main__":
    main()
