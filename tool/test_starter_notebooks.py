import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ccel_extract as cx  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent

THML = '''<?xml version="1.0"?>
<ThML><ThML.body>
<div2 id="t" title="A treatise">
<h3>A treatise</h3>
<p id="t-p1">Chapter I.&#8212;Heading.<note id="n1"><p id="t-p2">An editor's footnote, not the author's.</p></note></p>
<p id="t-p3">1. First chapter, with a <scripRef passage="Heb. 11:1" parsed="vul|Heb|11|1|0|0">Heb. 11:1</scripRef> citation<note id="n2"><p id="t-p4">Footnote.</p></note>, and text after the note.</p>
<p id="t-p5">Still the first chapter,   on two
 lines.<pb n="9"/> Page break kept out.</p>
<p id="t-p6">2. Second chapter.</p>
<p id="t-p7">3. Third chapter.</p>
</div2>
</ThML.body></ThML>'''


class Extract(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        path = pathlib.Path(d.name) / 'x.xml'
        path.write_text(THML)
        self.src = cx.Source(path)

    def test_footnotes_are_left_out_and_text_after_them_is_kept(self):
        texts = [t for _, t in cx.passage_paragraphs(self.src, 't')]
        self.assertNotIn("An editor's footnote, not the author's.", ' '.join(texts))
        self.assertIn('First chapter, with a Heb. 11:1 citation, and text after the note.', texts[1])

    def test_white_space_is_one_space_and_nothing_is_reworded(self):
        texts = [t for _, t in cx.passage_paragraphs(self.src, 't')]
        self.assertEqual(texts[2], 'Still the first chapter, on two lines. Page break kept out.')

    def test_chapters_keep_unnumbered_paragraphs_with_the_chapter_before(self):
        kept = cx.passage_paragraphs(self.src, 't', chapters=(1, 2))
        self.assertEqual([i for i, _ in kept], ['t-p3', 't-p5', 't-p6'])

    def test_from_p_starts_at_a_paragraph(self):
        kept = cx.passage_paragraphs(self.src, 't', from_p='t-p3')
        self.assertEqual(kept[0][0], 't-p3')

    def test_unknown_division_is_an_error(self):
        with self.assertRaises(KeyError):
            self.src.div('nope')


class Shipped(unittest.TestCase):
    """The committed file, read as the builder's manifest says it is built."""

    def setUp(self):
        self.out = json.loads((ROOT / 'assets' / 'starter_notebooks.json').read_text())
        self.manifest = json.loads((ROOT / 'tool' / 'starter_notebooks.json').read_text())

    def test_every_manifest_notebook_and_reading_is_in_the_file(self):
        self.assertEqual([n['id'] for n in self.out['notebooks']],
                         [n['id'] for n in self.manifest['notebooks']])
        for built, wanted in zip(self.out['notebooks'], self.manifest['notebooks']):
            self.assertEqual(len(built['readings']), len(wanted['readings']), wanted['id'])

    def test_every_input_is_pinned_and_every_work_names_one(self):
        for name, spec in self.manifest['inputs'].items():
            self.assertRegex(spec['sha256'], r'^[0-9a-f]{64}$', name)
            self.assertTrue(spec['url'].startswith('https://ccel.org/'), name)
        for name, work in self.manifest['works'].items():
            self.assertIn(work['input'], self.manifest['inputs'], name)
            self.assertIn(work['era'], ('medieval', 'early church'), name)

    def test_a_medieval_work_is_never_filed_as_an_early_church_writer(self):
        for nb in self.out['notebooks']:
            for r in nb['readings']:
                if r['author'] == 'Thomas Aquinas':
                    self.assertEqual(r['era'], 'medieval')
                    self.assertIn('medieval', nb['about'])

    def test_no_reading_is_empty_and_none_loses_its_source(self):
        for nb in self.out['notebooks']:
            for r in nb['readings']:
                self.assertTrue(r['text'].strip(), r['title'])
                self.assertTrue(r['url'].startswith('https://ccel.org/'), r['title'])
                self.assertIn('ccel.org', r['source'])


if __name__ == '__main__':
    unittest.main()
