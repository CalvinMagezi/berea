#!/usr/bin/env python3
"""Builds assets/starter_notebooks.json, the starter notebooks that ship inside the app, from
tool/starter_notebooks.json and CCEL's ThML files.

Every file CCEL serves is pinned by SHA-256 in the manifest, so the output is the same bytes
whenever it is built. A reading is the text of one named division of a CCEL file, nothing added
and nothing reworded (see tool/ccel_extract.py).

  build_starter_notebooks.py            writes assets/starter_notebooks.json
  build_starter_notebooks.py --check    builds in memory and exits 1 if the file differs
  --cache DIR                           where CCEL's files are kept (default build/ccel-cache);
                                        a missing file is downloaded and checked against its pin
"""
import argparse
import hashlib
import json
import pathlib
import re
import sys
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ccel_extract as cx  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / 'tool' / 'starter_notebooks.json'
OUT = ROOT / 'assets' / 'starter_notebooks.json'
CREDIT = 'Christian Classics Ethereal Library (ccel.org)'
# The most a shipped starter notebook may add to the app, so a phone on costly data never pays
# for a big list by surprise. The unit tests hold the file to it.
MAX_BYTES = 600_000


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def fetch(name, spec, cache):
    path = cache / f'{name}.xml'
    if not path.exists():
        cache.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(spec['url'], timeout=300) as r, open(path, 'wb') as f:
            f.write(r.read())
    got = sha256(path)
    if got != spec['sha256']:
        raise SystemExit(f'{path} is sha256:{got}, the manifest pins sha256:{spec["sha256"]}. '
                         'CCEL changed the file: read the diff, then update the pin on purpose.')
    return path


def heading_of(title):
    """'Article. 1 - Whether faith is a virtue?' -> 'Whether faith is a virtue?'"""
    return re.sub(r'^Article\.\s*\d+\s*-\s*', '', title).strip()


def reading(spec, works, sources):
    w = works[spec['work']]
    src = sources[w['input']]
    divs = spec.get('divs') or [spec['div']]
    paras = []
    for i, d in enumerate(divs):
        paras += cx.passage_paragraphs(
            src, d, chapters=tuple(spec['chapters']) if 'chapters' in spec else None,
            from_p=spec.get('from_p') if i == 0 else None)
    if not paras:
        raise SystemExit(f'{spec} selects no text')
    text = '\n\n'.join(t for _, t in paras)
    heading = heading_of(src.title(divs[0])) if w['era'] == 'medieval' else ''
    section = spec['cite'] + (f': {heading}' if heading else '')
    return {
        'title': f"{w['work']}, {section}",
        'author': w['author'],
        'years': w['years'],
        'era': w['era'],
        'work': w['work'],
        'section': section,
        'translation': w['translation'],
        'source': CREDIT,
        'url': f"{w['urlBase']}.{spec.get('url', divs[0])}.html",
        'text': text,
    }


def build(cache):
    m = json.loads(MANIFEST.read_text())
    sources = {n: cx.Source(fetch(n, s, cache)) for n, s in m['inputs'].items()}
    notebooks = []
    for nb in m['notebooks']:
        notebooks.append({
            'id': nb['id'],
            'title': nb['title'],
            'about': nb['about'],
            'selector': m['selector'],
            'passages': nb['passages'],
            'readings': [reading(r, m['works'], sources) for r in nb['readings']],
        })
    return json.dumps({'version': 1, 'credit': CREDIT, 'notebooks': notebooks},
                      ensure_ascii=False, indent=1) + '\n'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--cache', default=str(ROOT / 'build' / 'ccel-cache'))
    args = ap.parse_args()
    out = build(pathlib.Path(args.cache))
    size = len(out.encode())
    if args.check:
        if not OUT.exists() or OUT.read_text() != out:
            print(f'{OUT.relative_to(ROOT)} differs from what the manifest builds; rebuild it.', file=sys.stderr)
            return 1
        print(f'{OUT.relative_to(ROOT)} is up to date ({size} bytes).')
        return 0
    if size > MAX_BYTES:
        print(f'{size} bytes is over the {MAX_BYTES} byte budget.', file=sys.stderr)
        return 1
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(out)
    print(f'wrote {OUT.relative_to(ROOT)}: {size} bytes')
    return 0


sys.exit(main())
