"""Tests for tool/data_packs.py against a pretend GitHub. Run: python3 -m unittest tool/test_data_packs.py"""
import hashlib
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import data_packs as d  # noqa: E402


class FakeGitHub:
    """Just enough of the releases API for status and publish."""

    def __init__(self, releases=None, tags=()):
        self.releases = releases or []
        self.tags = set(tags)
        self.log = []
        self.latest = 'v0.9.2'
        self.drift_latest = False

    def rel(self, tag, assets, draft=False):
        r = {'id': len(self.releases) + 1, 'tag_name': tag, 'draft': draft,
             'assets': [{'name': n, 'digest': f'sha256:{s}', 'browser_download_url': f'https://x/{tag}/{n}'}
                        for n, s in assets.items()]}
        self.releases.append(r)
        return r

    def api(self, path, *a):
        if path.endswith('/releases/latest'):
            return {'tag_name': self.latest}
        rid = int(path.rsplit('/', 1)[1])
        return next(r for r in self.releases if r['id'] == rid)

    def gh(self, *args, check=True):
        self.log.append(args)
        out = subprocess.CompletedProcess(args, 0, '', '')
        if args[:2] == ('api', '-X') and args[2] == 'DELETE':
            rid = int(args[3].rsplit('/', 1)[1])
            self.releases = [r for r in self.releases if r['id'] != rid]
        elif args[:2] == ('api', '-X') and args[2] == 'PATCH':
            rid = int(args[3].rsplit('/', 1)[1])
            next(r for r in self.releases if r['id'] == rid)['draft'] = False
            if self.drift_latest:
                self.latest = 'topics-2'
        elif args[0] == 'api' and '/git/ref/tags/' in args[1]:
            out.returncode = 0 if args[1].rsplit('/', 1)[1] in self.tags else 1
        elif args[0] == 'release' and args[1] == 'create':
            files = [pathlib.Path(a) for a in args if a.endswith(('.sqlite', '.gz'))]
            self.rel(args[2], {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}, draft=True)
        return out


class DataPacks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.good = b'pretend topics pack'
        self.sha = hashlib.sha256(self.good).hexdigest()
        self.fake = FakeGitHub()
        self.saved = (d.gh, d.api, d.all_releases, d.sha256_url, d.OUT, d.read_pins, d.time.sleep)
        d.gh, d.api = self.fake.gh, self.fake.api
        d.all_releases = lambda: list(self.fake.releases)
        d.sha256_url = lambda url: self.sha
        d.OUT = pathlib.Path(self.tmp.name)
        d.read_pins = lambda root=None: {'topics-2': {'topics.sqlite': self.sha}}
        d.time.sleep = lambda s: None
        self.addCleanup(lambda: (setattr(d, 'gh', self.saved[0]), setattr(d, 'api', self.saved[1]),
                                 setattr(d, 'all_releases', self.saved[2]), setattr(d, 'sha256_url', self.saved[3]),
                                 setattr(d, 'OUT', self.saved[4]), setattr(d, 'read_pins', self.saved[5]),
                                 setattr(d.time, 'sleep', self.saved[6])))

    def built(self, data=None):
        f = d.OUT / 'topics-2' / 'topics.sqlite'
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(data or self.good)

    def test_real_pins_parse(self):
        pins = self.saved[5]()
        self.assertTrue(any('topics.sqlite' in a for a in pins.values()))
        self.assertIn('lexicon-1', pins)
        self.assertIn('commentary-1', pins)
        for assets in pins.values():
            for sha in assets.values():
                self.assertRegex(sha, r'^[0-9a-f]{64}$')

    def test_missing_published_and_wrong(self):
        packs = d.read_pins()
        self.assertEqual(d.tag_state('topics-2', packs['topics-2'], [])[0], 'missing')
        self.fake.rel('topics-2', {'topics.sqlite': self.sha})
        self.assertEqual(d.tag_state('topics-2', packs['topics-2'], self.fake.releases)[0], 'ok')
        self.fake.releases[0]['assets'][0]['digest'] = 'sha256:' + '0' * 64
        kind, why = d.tag_state('topics-2', packs['topics-2'], self.fake.releases)
        self.assertEqual(kind, 'bad')
        self.assertIn('pins', why[0])

    def test_a_draft_is_not_published_and_a_bare_tag_is_bad(self):
        packs = d.read_pins()
        self.fake.rel('topics-2', {'topics.sqlite': self.sha}, draft=True)
        self.assertEqual(d.tag_state('topics-2', packs['topics-2'], self.fake.releases)[0], 'missing')
        self.fake.tags.add('topics-2')
        self.assertEqual(d.tag_state('topics-2', packs['topics-2'], [])[0], 'bad')

    def test_publish_creates_a_release_that_is_not_latest_and_replaces_a_stale_draft(self):
        self.built()
        self.fake.rel('topics-2', {'topics.sqlite': 'f' * 64}, draft=True)
        self.assertEqual(d.cmd_publish(None), 0)
        self.assertEqual([r['draft'] for r in self.fake.releases], [False])
        patch = next(a for a in self.fake.log if a[:3] == ('api', '-X', 'PATCH'))
        self.assertIn('make_latest=false', patch)
        self.assertEqual(self.fake.latest, 'v0.9.2')
        # Run again: nothing is missing now, so nothing is created.
        n = len(self.fake.log)
        self.assertEqual(d.cmd_publish(None), 0)
        self.assertFalse([a for a in self.fake.log[n:] if a[:2] == ('release', 'create')])

    def test_publish_stops_when_the_file_is_not_the_pinned_one(self):
        self.built(b'something else')
        self.assertEqual(d.cmd_publish(None), 1)
        self.assertTrue(all(r['draft'] for r in self.fake.releases))

    def test_publish_refuses_to_move_latest(self):
        self.built()
        self.fake.drift_latest = True
        self.assertEqual(d.cmd_publish(None), 1)

    def test_build_reports_a_pack_ci_cannot_build(self):
        d.read_pins = lambda root=None: {'lexicon-3': {'lexicon-lsj.sqlite': self.sha}}
        self.assertEqual(d.cmd_build(None), 1)

    def test_build_checks_the_hash_before_anything_is_published(self):
        saved = d.BUILDERS
        d.BUILDERS = {'topics.sqlite': {'cwd': '.', 'cmd': [sys.executable, '-c',
                      'import sys; open(sys.argv[1], "wb").write(b"drifted")', '{out}']}}
        self.addCleanup(lambda: setattr(d, 'BUILDERS', saved))
        self.assertEqual(d.cmd_build(None), 1)
        d.BUILDERS['topics.sqlite']['cmd'][-2] = 'import sys; open(sys.argv[1], "wb").write(b"pretend topics pack")'
        self.assertEqual(d.cmd_build(None), 0)


if __name__ == '__main__':
    unittest.main()
