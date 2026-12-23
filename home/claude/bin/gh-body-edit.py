"""Edit the body of a GitHub issue, pull request, or comment, with guards.

    gh-body-edit (issue|pr|comment) ID --replace OLD NEW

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
"""

import argparse
import difflib
import json
import re
import subprocess
import sys


def gh(args, stdin=None):
    proc = subprocess.run(["gh", *args], input=stdin, capture_output=True)
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr.decode("utf-8", "replace"))
        sys.exit(proc.returncode)
    return proc.stdout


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


def main():
    parser = argparse.ArgumentParser(
        prog="gh-body-edit",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("kind", choices=["issue", "pr", "comment"])
    parser.add_argument("ident", metavar="ID", help="number or URL")
    parser.add_argument("-R", "--repo", metavar="OWNER/REPO")
    parser.add_argument("--replace", nargs=2, metavar=("OLD", "NEW"),
                        required=True)
    args = parser.parse_args()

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
