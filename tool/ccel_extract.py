"""Reads passages out of CCEL's ThML files, exactly as CCEL prints them.

Used by tool/build_starter_notebooks.py. A passage is one `div` of a ThML file (an article of the
Summa, a chapter of a Father's treatise), optionally cut to numbered chapters or a paragraph range.
Nothing is reworded: paragraph text is the file's own, with runs of white space made one space,
and the editors' footnotes (`note` elements) and page markers left out.
"""
import re
import xml.etree.ElementTree as ET


class Source:
    """One ThML file, parsed once."""

    def __init__(self, path):
        self.root = ET.parse(path).getroot()
        self.divs = {el.get('id'): el for el in self.root.iter() if el.tag.startswith('div') and el.get('id')}
        self.paras = {el.get('id'): el for el in self.root.iter('p') if el.get('id')}

    def title(self, div_id):
        return clean(self.div(div_id).get('title') or '')

    def div(self, div_id):
        if div_id not in self.divs:
            raise KeyError(f'no division {div_id!r}')
        return self.divs[div_id]


def clean(text):
    return re.sub(r'\s+', ' ', text).strip()


def _text(el):
    """The text of [el] with `note` subtrees and page markers dropped."""
    out = []

    def walk(e):
        if e.tag in ('note', 'pb'):
            return
        if e.text:
            out.append(e.text)
        for c in e:
            walk(c)
            if c.tail:
                out.append(c.tail)
    walk(el)
    return clean(''.join(out))


def body_paragraphs(div):
    """(id, text) of each paragraph inside [div], in order, with its footnotes' paragraphs left out."""
    inside_note = set()
    for n in div.iter('note'):
        inside_note.update(id(p) for p in n.iter('p'))
    return [(p.get('id'), t) for p in div.iter('p') if id(p) not in inside_note and (t := _text(p))]


def passage_paragraphs(src, div_id, chapters=None, from_p=None, to_p=None):
    """The paragraphs of a passage.

    [chapters] = (first, last) keeps the numbered chapters first..last of a treatise whose
    paragraphs begin "8. ", "9. " and so on; a paragraph with no number belongs to the chapter
    before it. [from_p] and [to_p] keep paragraphs from one id to another, inclusive.
    """
    paras = body_paragraphs(src.div(div_id))
    if from_p or to_p:
        ids = [i for i, _ in paras]
        a = ids.index(from_p) if from_p else 0
        b = ids.index(to_p) if to_p else len(ids) - 1
        paras = paras[a:b + 1]
    if chapters:
        first, last = chapters
        kept, current = [], None
        for pid, text in paras:
            m = re.match(r'(\d+)\.\s', text)
            if m:
                current = int(m.group(1))
            if current is not None and first <= current <= last:
                kept.append((pid, text))
        paras = kept
    return paras
