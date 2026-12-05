#!/usr/bin/env python3
"""Publishes the optional data packs the app downloads (topics, lexicon, commentary) from CI.

The app pins each pack by release tag and SHA-256 in lib/app_state.dart and
lib/commentary_packs.dart. This script reads those pins, so they are the one place that says
what must exist, and makes GitHub agree with them:

  status   Says, per release tag, whether it is published with the pinned bytes. Exits 1 when a
           published release holds different bytes from the pin (a pack is never overwritten:
           change the tag instead). --require-published also exits 1 for a tag not published yet.
  build    Builds every missing pack that CI knows how to build and checks its SHA-256 against
           the pin before anything is published. Exits 1 on a mismatch or an unbuildable pack.
  publish  Publishes each built pack as a data release (never "latest"): a draft with the file,
           wait for GitHub's own SHA-256 of it, compare with the pin, publish, then download it
           the way the app does and compare once more.

Everything is idempotent: a tag already published with the pinned bytes is left alone, and a draft
a failed run left behind is removed and made again. See docs/releasing.md ("Data packs").
"""
import argparse
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
REPO = os.environ.get('GITHUB_REPOSITORY', 'CalvinMagezi/berea')
OUT = ROOT / 'build' / 'data-packs'

# How CI builds a pack, by the file name the app downloads. A pack that is not listed here (the
# lexicon packs read an upstream branch that moves; the commentary packs are eight files built
# together) is published by hand once, and this script only checks it from then on.
BUILDERS = {
    'topics.sqlite': {
        'cwd': 'packages/harness',
        'cmd': ['dart', 'run', 'bin/build_topics_pack.dart', '--out', '{out}', '--bible', '{bible}'],
    },
}

TITLES = {
    'topics': 'Topics pack',
    'lexicon': 'Greek lexicon pack',
    'commentary': 'Commentary packs',
}

DESCRIPTIONS = {
    'topics.sqlite': (
        "Nave's Topical Bible (Orville J. Nave, 1903) and Torrey's New Topical Textbook "
        '(R. A. Torrey, 1897) as lists of passages, with the topics that cite each chapter. '
        'Both are public domain (CrossWire SWORD modules Nave and Torrey, pinned by SHA-256 in '
        '`packages/harness/bin/build_topics_pack.dart`).'
    ),
}


def read_pins(root=ROOT):
    """{tag: {file name: sha256}} for every pack the app is built to download."""
    packs = {}
    app = (root / 'lib/app_state.dart').read_text()
    for m in re.finditer(r"static const (\w+)PackUrl = '\$_releases/([^/']+)/([^']+)';", app):
        name, tag, asset = m.groups()
        s = re.search(rf"static const {name}PackSha256 = '([0-9a-f]{{64}})';", app)
        if not s:
            raise SystemExit(f'lib/app_state.dart has {name}PackUrl but no {name}PackSha256.')
        packs.setdefault(tag, {})[asset] = s.group(1)
    com = (root / 'lib/commentary_packs.dart').read_text()
    t = re.search(r"commentaryReleaseUrl = '[^']*/releases/download/([^/']+)'", com)
    if t:
        for m in re.finditer(r"'(\w+)': PackPin\('([0-9a-f]{64})'", com):
            packs.setdefault(t.group(1), {})[f'commentary-{m.group(1)}.sqlite.gz'] = m.group(2)
    if not packs:
        raise SystemExit('Found no pinned packs in lib/; tool/data_packs.py no longer matches the code.')
    return packs


def gh(*args, check=True):
    r = subprocess.run(['gh', *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f'gh {" ".join(args)} failed:\n{r.stderr.strip()}')
    return r


def api(path, *args):
    return json.loads(gh('api', path, *args).stdout)


def all_releases():
    out, page = [], 1
    while True:
        batch = api(f'repos/{REPO}/releases?per_page=100&page={page}')
        out += batch
        if len(batch) < 100:
            return out
        page += 1


def sha256_url(url):
    h = hashlib.sha256()
    with urllib.request.urlopen(url, timeout=600) as r:
        while chunk := r.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def tag_state(tag, assets, releases):
    """('ok' | 'missing' | 'bad', [reasons]) for one tag against its pins."""
    rels = [r for r in releases if r['tag_name'] == tag]
    published = [r for r in rels if not r['draft']]
    if published:
        by = {a['name']: a for a in published[0]['assets']}
        problems = []
        for name, want in assets.items():
            a = by.get(name)
            if a is None:
                problems.append(f'{name} is not on the {tag} release')
                continue
            got = (a.get('digest') or '').removeprefix('sha256:') or sha256_url(a['browser_download_url'])
            if got != want:
                problems.append(f'{name} on {tag} is sha256:{got}, the app pins sha256:{want}')
        return ('bad', problems) if problems else ('ok', [])
    if gh('api', f'repos/{REPO}/git/ref/tags/{tag}', check=False).returncode == 0:
        return ('bad', [f'git tag {tag} exists but has no published release; remove the tag or publish it by hand'])
    return ('missing', [])


def write_output(name, value):
    path = os.environ.get('GITHUB_OUTPUT')
    if path:
        with open(path, 'a') as f:
            f.write(f'{name}={value}\n')


def summary(text):
    path = os.environ.get('GITHUB_STEP_SUMMARY')
    if path:
        with open(path, 'a') as f:
            f.write(text + '\n')


def states(packs):
    releases = all_releases()
    return {tag: tag_state(tag, assets, releases) for tag, assets in packs.items()}


def cmd_status(args):
    packs = read_pins()
    st = states(packs)
    bad = {t: s[1] for t, s in st.items() if s[0] == 'bad'}
    missing = [t for t, s in st.items() if s[0] == 'missing']
    lines = []
    for tag in sorted(packs):
        kind = st[tag][0]
        label = {'ok': 'published, matches the pins', 'missing': 'NOT published yet', 'bad': 'WRONG'}[kind]
        lines.append(f'- `{tag}`: {label} ({", ".join(sorted(packs[tag]))})')
        lines += [f'    - {p}' for p in st[tag][1]]
    print('\n'.join(l.replace('`', '') for l in lines))
    summary('### Data packs\n' + '\n'.join(lines))
    write_output('missing', ' '.join(missing))
    if bad:
        print('\nA published pack differs from what the app pins. Packs are never overwritten: '
              'build the new file, publish it under a new tag (topics-3), and point the app at it.', file=sys.stderr)
        return 1
    if missing and args.require_published:
        print(f'\nThe app points at {", ".join(missing)}, which is not published. '
              'The Data packs workflow publishes it after the pin is merged to main; '
              'run it from the Actions tab if it has not.', file=sys.stderr)
        return 1
    return 0


def missing_tags(packs):
    return [t for t, s in states(packs).items() if s[0] == 'missing']


def cmd_build(args):
    packs = read_pins()
    failed = False
    for tag in missing_tags(packs):
        for name, want in packs[tag].items():
            builder = BUILDERS.get(name)
            if builder is None:
                print(f'::error::{tag}/{name} is pinned but not published, and CI has no builder for it. '
                      'Build it with the script named in README.md, upload it to a data release '
                      f'tagged {tag}, then run this workflow again.', file=sys.stderr)
                failed = True
                continue
            out = OUT / tag / name
            out.parent.mkdir(parents=True, exist_ok=True)
            cmd = [c.format(out=out, bible=ROOT / 'assets/berea.sqlite') for c in builder['cmd']]
            print(f'Building {tag}/{name}: {" ".join(cmd)}', flush=True)
            if subprocess.run(cmd, cwd=ROOT / builder['cwd']).returncode != 0:
                print(f'::error::The build of {tag}/{name} failed.', file=sys.stderr)
                failed = True
                continue
            got = sha256_file(out)
            if got != want:
                print(f'::error::CI built {tag}/{name} as sha256:{got} ({out.stat().st_size} bytes) but the app '
                      f'pins sha256:{want}. Nothing was published. If this build is the right one, set the pin '
                      f'in lib/app_state.dart to {got} (the built file is attached to this run).', file=sys.stderr)
                failed = True
                continue
            print(f'{tag}/{name} is sha256:{got}, the same as the pin.')
    return 1 if failed else 0


def notes(tag, assets):
    files = '\n'.join(f'- `{n}`: SHA-256 `{s}`' for n, s in sorted(assets.items()))
    about = ' '.join(DESCRIPTIONS[n] for n in sorted(assets) if n in DESCRIPTIONS)
    return (
        f'Optional data for Berea. Berea downloads it only when you ask, and installs it only if it '
        f'matches the SHA-256 it was built to expect.\n\n{about}\n\n{files}\n\n'
        f'Built and published by the Data packs workflow from commit {os.environ.get("GITHUB_SHA", "unknown")}.\n\n'
        'This release contains data only, no app build.\n'
    )


def cmd_publish(args):
    packs = read_pins()
    sha = os.environ.get('GITHUB_SHA') or gh('api', f'repos/{REPO}/commits/HEAD', '--jq', '.sha').stdout.strip()
    latest_before = api(f'repos/{REPO}/releases/latest')['tag_name']
    for tag in missing_tags(packs):
        assets = packs[tag]
        files = [OUT / tag / n for n in assets]
        if not all(f.exists() for f in files):
            print(f'::error::{tag} was not built, so it is not published.', file=sys.stderr)
            return 1
        for r in all_releases():
            if r['tag_name'] == tag and r['draft']:
                print(f'Removing the draft ({r["id"]}) an earlier run left for {tag}.')
                gh('api', '-X', 'DELETE', f'repos/{REPO}/releases/{r["id"]}')
        notes_file = OUT / tag / 'NOTES.md'
        notes_file.write_text(notes(tag, assets))
        title = f'{TITLES.get(tag.rsplit("-", 1)[0], tag)} (data)'
        gh('release', 'create', tag, '--draft', '--target', sha, '--title', title,
           '--notes-file', str(notes_file), *map(str, files))
        draft = next(r for r in all_releases() if r['tag_name'] == tag and r['draft'])
        # The app installs only a file whose SHA-256 GitHub published; wait for it and compare.
        for name, want in assets.items():
            got = ''
            for _ in range(10):
                got = next((a.get('digest') or '' for a in api(f'repos/{REPO}/releases/{draft["id"]}')['assets']
                            if a['name'] == name), '')
                if got == f'sha256:{want}':
                    break
                time.sleep(6)
            if got != f'sha256:{want}':
                print(f'::error::GitHub lists "{got}" for {tag}/{name}, expected sha256:{want}. '
                      'Left as a draft; nothing is published.', file=sys.stderr)
                return 1
        # Never "latest": the site and the in-app update look at releases/latest for the app.
        gh('api', '-X', 'PATCH', f'repos/{REPO}/releases/{draft["id"]}',
           '-F', 'draft=false', '-F', 'prerelease=false', '-f', 'make_latest=false', '--silent')
        print(f'Published https://github.com/{REPO}/releases/tag/{tag}')
        for name, want in assets.items():
            got = sha256_url(f'https://github.com/{REPO}/releases/download/{tag}/{name}')
            if got != want:
                print(f'::error::The public download of {tag}/{name} is sha256:{got}, not {want}.', file=sys.stderr)
                return 1
            print(f'{tag}/{name} downloads as sha256:{got}.')
        summary(f'Published `{tag}`: ' + ', '.join(f'`{n}`' for n in assets))
        latest = api(f'repos/{REPO}/releases/latest')['tag_name']
        if latest != latest_before:
            print(f'::error::releases/latest moved from {latest_before} to {latest}; it must stay the app.',
                  file=sys.stderr)
            return 1
    return 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='cmd', required=True)
    s = sub.add_parser('status')
    s.add_argument('--require-published', action='store_true')
    s.set_defaults(fn=cmd_status)
    sub.add_parser('build').set_defaults(fn=cmd_build)
    sub.add_parser('publish').set_defaults(fn=cmd_publish)
    args = p.parse_args()
    sys.exit(args.fn(args))


if __name__ == '__main__':
    main()
