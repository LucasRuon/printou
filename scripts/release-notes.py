#!/usr/bin/env python3
"""Collect release notes from pull requests merged since the previous tag.

Usage: python3 scripts/release-notes.py --tag v1.3.0 --sha256 <hash> [--repo owner/name] [--head REF]

List user-facing changes from each PR's "## Release notes" section (also
accepting the previous Portuguese heading). If no PR includes notes, fall
back to PR titles. Uses the GitHub CLI with GH_TOKEN in CI.
"""
import argparse
import json
import re
import subprocess
import sys

PR_SUBJECT = re.compile(r"^Merge pull request #(\d+)|\(#(\d+)\)$")
SECTION = re.compile(r"^##\s+(Notas da release|Release notes)\s*$", re.IGNORECASE)


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout.strip()


def previous_tag(head):
    try:
        return run("git", "describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", f"{head}^")
    except subprocess.CalledProcessError:
        return None


def pull_numbers(previous, head):
    span = f"{previous}..{head}" if previous else head
    numbers = []
    for subject in run("git", "log", "--first-parent", "--format=%s", span).splitlines():
        match = PR_SUBJECT.search(subject)
        if match:
            numbers.append(int(match.group(1) or match.group(2)))
    return sorted(set(numbers))


def release_section(body):
    lines, inside = [], False
    for line in (body or "").replace("\r\n", "\n").splitlines():
        if SECTION.match(line):
            inside = True
        elif inside and re.match(r"^##\s", line):
            break
        elif inside:
            lines.append(line)
    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    return lines


def cite(lines, number):
    """Append (#N) to top-level items that do not already cite the PR."""
    return [f"{line} (#{number})" if line.startswith("- ") and f"#{number}" not in line else line
            for line in lines]


def compose(repo, tag, sha256, previous, pulls):
    version = tag.lstrip("v")
    notes, titles = [], []
    for pull in pulls:
        section = cite(release_section(pull["body"]), pull["number"])
        if section:
            notes += section + [""]
        titles.append(f"- {pull['title']} (#{pull['number']})")
    body = "\n".join(notes).strip() or "\n".join(titles) or "- Maintenance release."
    parts = [
        f"# Printou {version}",
        body,
        "## Install or update",
        f"```bash\ncurl -fsSL --retry 3 https://github.com/{repo}/releases/download/{tag}/install.sh | bash\n```",
        "The installer closes and replaces the existing copy. When updating from a differently signed version, macOS may ask for "
        "Screen Recording permission again. Updates signed with the same certificate preserve permissions. Requires macOS 26 or later and Apple Silicon.",
        f"SHA-256 of `Printou-{version}.dmg`: `{sha256}`",
    ]
    if previous:
        parts.append(f"**Full changelog** https://github.com/{repo}/compare/{previous}...{tag}")
    return "\n\n".join(parts) + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tag", required=True)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--repo", default="LucasRuon/printou")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args()

    previous = previous_tag(args.head)
    pulls = [json.loads(run("gh", "pr", "view", str(number), "--repo", args.repo,
                            "--json", "number,title,body"))
             for number in pull_numbers(previous, args.head)]
    sys.stdout.write(compose(args.repo, args.tag, args.sha256, previous, pulls))


if __name__ == "__main__":
    main()
