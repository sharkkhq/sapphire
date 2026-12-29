#!/usr/bin/env python3
"""Measure tracked documentation and whole-file task inputs from the working tree."""

import argparse
import html
import json
import posixpath
import re
import subprocess
from collections import Counter
from functools import cache
from pathlib import Path, PurePosixPath
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
MARKUP = {'.md', '.markdown', '.mdx', '.rst', '.adoc', '.org'}
HISTORY = {
    'RELEASE_NOTES.md', 'docs/draw2d-freeze-baseline.md', 'docs/hydro-complexity-audit.md',
    'docs/portable-migration.md', 'docs/rdna2-feature-audit.md',
    'docs/lexer-toml-fastpath.md', 'docs/defogger/ROADMAP.md',
}
# Work directories, activated skills, then required whole-document lookups.
TASKS = {
    'Sapphire': (['src'], ['sapphire'], ['docs/assembly-guidance.md']),
    'Hydro': (['tools/hydro'], ['hydro'], ['docs/hydro-language.md', 'docs/link-plan.md']),
    'std': (['std'], ['sapphire'], ['std/README.md']),
    'Bifrost': (['std/bifrost/drivers', 'tools/hydro'], ['hydro', 'sapphire'],
                ['docs/bifrost.md', 'docs/hydro-shaders.md']),
    'VAPOR': (['tools/sapphire_fuzz'], ['sapphire'],
              ['docs/fuzzing.md', 'docs/formal-verification.md', 'docs/testing.md']),
    'Defogger': (['tools/defogger'], ['defogger'],
                 ['tools/defogger/README.md', 'docs/defogger/ktr-format.md']),
    'Release': (['bootstrap'], ['sapphire'],
                ['bootstrap/README.md', 'docs/qualification.md', 'docs/release-packaging.md']),
}


def category(path):
    file = PurePosixPath(path)
    name = file.name.upper()
    if name in ('AGENTS.MD', 'SKILL.MD'):
        return 'agent_skill'
    if (path in HISTORY or path.startswith(('docs/benchmarks/', 'docs/milestone',
                                            'docs/defogger/research/'))
            or name.startswith(('CHANGELOG', 'RELEASE_NOTES'))):
        return 'historical'
    if file.stem.upper() == 'README':
        return 'readme'
    if (path.startswith('docs/') or file.suffix.lower() in MARKUP
            or name in {'CONTRIBUTING', 'LICENSE', 'COPYING', 'NOTICE', 'AUTHORS',
                        'GUIDE', 'SECURITY', 'INSTALL'}
            or (file.suffix.lower() == '.txt' and not path.startswith('tests/'))):
        return 'technical_doc'
    return None


def tokenizer(choice):
    if choice != 'estimate':
        try:
            import tiktoken
        except ModuleNotFoundError:
            if choice != 'auto':
                raise
        else:
            name = 'cl100k_base' if choice == 'auto' else choice
            encoding = tiktoken.get_encoding(name)
            return name, lambda text, size, words: len(encoding.encode_ordinary(text))
    return 'estimate: max(ceil(bytes/4), ceil(4*words/3))', lambda text, size, words: max(
        (size + 3) // 4, (4 * words + 2) // 3)


@cache
def content(path):
    return (ROOT / path).read_bytes().decode('utf-8')


def metrics(path, count):
    text = content(path)
    size = len(text.encode('utf-8'))
    words = len(text.split())
    lines = text.count('\n') + int(bool(text) and not text.endswith('\n'))
    return dict(bytes=size, lines=lines, words=words, tokens=count(text, size, words))


def markdown(text):
    """Yield prose lines with source positions, skipping fenced code examples."""
    fence = None
    for number, line in enumerate(text.splitlines(), 1):
        if fence:
            if line.strip().startswith(fence) and not line.strip().strip(fence[0]):
                fence = None
            continue
        start = re.match(r' {0,3}(`{3,}|~{3,})', line)
        if start:
            fence = start[1]
        else:
            yield number, line


@cache
def anchors(path):
    result = set()
    for _, line in markdown(content(path)):
        result.update(re.findall(r'<[\w-]+\s+[^>]*?(?:id|name)=["\']([^"\']+)', line))
        heading = re.match(r' {0,3}#{1,6}\s+(.+)', line)
        if heading:
            title = re.sub(r'\s+#+\s*$', '', heading[1])
            title = re.sub(r'\[([^]]+)\]\([^)]+\)', r'\1', title)
            slug = re.sub(r'[^\w -]', '', html.unescape(title).strip().lower()).replace(' ', '-')
            key = slug
            index = 0
            while key in result:
                index += 1
                key = f'{slug}-{index}'
            result.add(key)
    return result


LINK = re.compile(r'(?:\]\(\s*|^ {0,3}\[[^]]+\]:\s*)(?:<([^>]+)>|((?:[^\s()]|\([^()]*\))+))')


def links(path):
    for number, line in markdown(content(path)):
        line = re.sub(r'(`+).*?\1', '', line)
        for match in LINK.finditer(line):
            url = html.unescape(match[1] or match[2])
            if not re.match(r'^(?:[a-zA-Z][\w+.-]*:|//)', url):
                yield number, url


def link_error(source, url, files, directories):
    location, _, fragment = url.partition('#')
    location = unquote(location.split('?')[0])
    fragment = unquote(fragment)
    target = source
    if location:
        target = posixpath.normpath(posixpath.join(posixpath.dirname(source), location)).lstrip('/') or '.'
    if target in directories:
        if not fragment:
            return None
        target = posixpath.normpath(posixpath.join(target, 'README.md'))
    if target not in files:
        return 'missing path'
    if not fragment:
        return None
    lines = re.fullmatch(r'L(\d+)(?:-L?(\d+))?', fragment)
    if lines:
        start, end = int(lines[1]), int(lines[2] or lines[1])
        if 1 <= start <= end <= len(content(target).splitlines()):
            return None
    elif fragment in anchors(target):
        return None
    return 'missing anchor'


def task_inputs(directories, skills, lookups, docs):
    paths = []
    for directory in directories:
        folder = PurePosixPath(directory)
        for parent in [*reversed(folder.parents), folder]:
            guide = str(parent / 'AGENTS.md')
            if guide in docs:
                paths.append(guide)
    paths.extend(f'skills/{skill}/SKILL.md' for skill in skills)
    return list(dict.fromkeys(paths + lookups))


def measure(choice):
    method, count = tokenizer(choice)
    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT)
    files = set(tracked.decode().rstrip('\0').split('\0'))
    directories = {str(parent) for path in files for parent in PurePosixPath(path).parents}
    docs = {}
    broken = []
    checked = 0
    for path in sorted(files):
        kind = category(path)
        if not kind:
            continue
        docs[path] = dict(category=kind, **metrics(path, count))
        if PurePosixPath(path).suffix.lower() in ('.md', '.markdown', '.mdx'):
            for number, url in links(path):
                checked += 1
                error = link_error(path, url, files, directories)
                if error:
                    broken.append(dict(path=path, line=number, url=url, error=error))
    tasks = {}
    for name, recipe in TASKS.items():
        inputs = task_inputs(*recipe, docs)
        tasks[name] = dict(inputs=inputs, tokens=sum(docs[p]['tokens'] for p in inputs))
    totals = {key: sum(row[key] for row in docs.values()) for key in ('bytes', 'lines', 'words', 'tokens')}
    return dict(tokenizer=method, files=len(docs), categories=Counter(d['category'] for d in docs.values()),
                totals=totals, tasks=tasks, links_checked=checked, broken_links=broken, documents=docs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', action='store_true', help='include per-file metrics and task inputs')
    parser.add_argument('--check', action='store_true', help='exit 1 for broken internal links or anchors')
    parser.add_argument('--tokenizer', choices=['auto', 'estimate', 'cl100k_base', 'o200k_base'],
                        default='auto', help='auto uses cl100k_base when installed, otherwise estimate')
    args = parser.parse_args()
    report = measure(args.tokenizer)
    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True))
    else:
        print(f"{report['files']} documents: {dict(report['categories'])}")
        print(report['tokenizer'], report['totals'])
        for name, task in report['tasks'].items():
            print(f"{name}: {task['tokens']} tokens")
        print(f"{len(report['broken_links'])} broken of {report['links_checked']} internal links")
        for issue in report['broken_links']:
            print('{path}:{line}: {error}: {url}'.format(**issue))
    return int(args.check and bool(report['broken_links']))


if __name__ == '__main__':
    raise SystemExit(main())
