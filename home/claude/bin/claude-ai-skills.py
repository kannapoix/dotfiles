"""Package Claude Code skills for claude.ai.

    claude-ai-skills pack SKILLS_DIR OUT_DIR NAME...

pack writes OUT_DIR/NAME/, the skill as claude.ai gets it, and
OUT_DIR/NAME.skill, that folder zipped, which the Claude desktop app
opens as an import. Frontmatter keys claude.ai rejects, such as
argument-hint, are dropped; the rest of SKILL.md is kept as written.
A skill claude.ai would refuse fails the run instead. claude.ai has no
upload API, so the upload stays a manual step.
"""

import re
import sys
import zipfile
from pathlib import Path

import yaml

# What claude.ai and the Skills API accept, per skill-creator's validator.
ALLOWED_KEYS = {
    "name", "description", "license", "allowed-tools", "metadata",
    "compatibility",
}
NAME = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")


def split(text):
    if not text.startswith("---\n"):
        return None, text
    end = text.find("\n---\n", 3)
    if end < 0:
        return None, text
    return text[4:end + 1], text[end + 5:]


def strip_keys(frontmatter):
    kept, keep = [], True
    for line in frontmatter.splitlines(keepends=True):
        if line[:1] not in (" ", "\t", "-", "#", "\n"):
            keep = line.split(":", 1)[0].strip() in ALLOWED_KEYS
        if keep:
            kept.append(line)
    return "".join(kept)


def validate(name, meta, files):
    if not isinstance(meta, dict):
        return "frontmatter is not a mapping"
    if meta.get("name") != name:
        return "frontmatter name differs from the folder name"
    if not NAME.fullmatch(name) or len(name) > 64:
        return "name is not 1-64 lowercase letters, digits, and hyphens"
    if "anthropic" in name or "claude" in name:
        return "name contains a reserved word"
    description = meta.get("description")
    if not isinstance(description, str) or not description.strip():
        return "description is missing"
    if len(description) > 1024:
        return "description is over 1024 characters"
    if "<" in description or ">" in description:
        return "description contains an angle bracket"
    if any(Path(path).name == "SKILL.md" for path in files):
        return "a nested SKILL.md is rejected on upload"
    return None


def read_files(folder):
    return {
        path.relative_to(folder).as_posix(): path.read_bytes()
        for path in sorted(folder.rglob("*"))
        if path.is_file()
    }


def pack(skills_dir, out_dir, names):
    out_dir.mkdir(parents=True, exist_ok=True)
    for name in names:
        files = read_files(skills_dir / name)
        frontmatter, body = split(files.pop("SKILL.md").decode())
        if frontmatter is None:
            sys.exit(f"{name}: SKILL.md has no frontmatter")
        frontmatter = strip_keys(frontmatter)
        error = validate(name, yaml.safe_load(frontmatter), files)
        if error:
            sys.exit(f"{name}: {error}")
        files["SKILL.md"] = f"---\n{frontmatter}---\n{body}".encode()
        # Store files carry mtime 1, which zip cannot encode; a fixed date
        # also keeps the archive reproducible.
        with zipfile.ZipFile(out_dir / f"{name}.skill", "w") as archive:
            for path, data in sorted(files.items()):
                target = out_dir / name / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
                info = zipfile.ZipInfo(f"{name}/{path}", (1980, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o644 << 16
                archive.writestr(info, data)


def main():
    if len(sys.argv) < 4 or sys.argv[1] != "pack":
        sys.exit(__doc__.split("\n\n")[1])
    pack(Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4:])


if __name__ == "__main__":
    main()
