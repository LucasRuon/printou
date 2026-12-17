#!/usr/bin/env python3
"""Monta as notas de uma release do Printou a partir dos pull requests mesclados desde a última tag.

Uso: python3 scripts/release-notes.py --tag v1.3.0 --sha256 <hash> [--repo dono/nome] [--head REF]

Cada pull request pode trazer uma seção "## Notas da release" (ou "## Release notes") com o texto
para quem usa o app. Pull requests sem a seção ficam de fora (docs, testes, ferramentas).
Se nenhum tiver a seção, as notas listam os títulos dos pull requests.
Lê os pull requests com o gh (GH_TOKEN no CI).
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
    """Acrescenta (#N) aos itens de primeiro nível que ainda não citam o pull request."""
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
    body = "\n".join(notes).strip() or "\n".join(titles) or "- Versão de manutenção."
    parts = [
        f"# Printou {version}",
        body,
        "## Instalar ou atualizar",
        f"```bash\ncurl -fsSL --retry 3 https://github.com/{repo}/releases/download/{tag}/install.sh | bash\n```",
        "O instalador fecha e substitui a cópia existente. Depois de atualizar, o macOS pode pedir de novo "
        "a permissão de Gravação de Tela. Requer macOS 26 ou mais recente e Apple Silicon.",
        f"SHA-256 do `Printou-{version}.dmg`: `{sha256}`",
    ]
    if previous:
        parts.append(f"**Todas as mudanças:** https://github.com/{repo}/compare/{previous}...{tag}")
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
