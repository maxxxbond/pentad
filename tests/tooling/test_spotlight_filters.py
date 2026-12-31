import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_spotlight as spotlight


def f(key, value, negate=False):
    return {'key': key, 'value': value, 'negate': negate}


class SpotlightFiltersTest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        self.root = Path(self.home.name)

    def put(self, rel, content=b'x', modified=100):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        os.utime(path, (modified, modified))
        return path

    def find(self, *filters, **kwargs):
        return spotlight.advanced_find_files(list(filters), self.root, **kwargs)

    def test_all_predicates_apply_before_limit_and_match_metadata(self):
        for i in range(90):
            self.put(f'Downloads/{i:02}.txt')
        self.put('Downloads/Summer Trip.PDF', b'a'*120, 200)
        self.put('Downloads/Summer Trip draft.pdf', b'a'*120, 201)
        self.put('Downloads/Summer Trip old.pdf', b'a'*120, 1)
        self.put('Documents/Summer Trip.pdf', b'a'*120, 200)
        self.put('Downloads/Summer Trip small.pdf', b'a', 200)
        query = [f('kind','pdf'),f('in','Downloads'),f('name','summer trip'),
                 f('term','draft',True),f('size',{'op':'>=', 'bytes':100}),f('modified', {'min':100000,'max':300000})]
        result = self.find(*query)
        self.assertEqual(result['total'], 1)
        self.assertEqual(result['files'][0]['name'], 'Summer Trip.PDF')
        self.assertFalse(result['partial'])
        self.assertEqual(result['files'][0]['size'],120)

    def test_total_and_ranking(self):
        for i in range(75):
            self.put(f'Documents/{i:02}.pdf', modified=i)
        result = self.find(f('ext',['pdf']))
        self.assertEqual(result['total'],75)
        self.assertEqual(len(result['files']), spotlight.MAX_FILES)
        self.assertEqual(result['files'][0]['name'],'74.pdf')
        self.assertFalse(result['partial'])

    def test_hidden_symlink_special_and_remote_trees_never_visited(self):
        self.put('.private/foo.pdf')
        self.put('Documents/.hidden.pdf')
        self.put('Documents/node_modules/foo.pdf')
        self.put('Documents/visible.pdf')
        self.put('Documents/mounted/foo.pdf')
        os.symlink(self.root/'Documents', self.root/'link')
        os.symlink(self.root/'Documents/visible.pdf', self.root/'Documents/link.pdf')
        os.mkfifo(self.root/'pipe.pdf')
        with patch.object(spotlight, 'advanced_mounts', return_value=[str(self.root/'Documents/mounted')]):
            result = self.find(f('kind','pdf'))
        self.assertEqual([x['name'] for x in result['files']], ['visible.pdf'])

    def test_partial_budget_and_invalid_scope(self):
        self.put('Documents/a.pdf')
        self.put('Pictures/b.png')
        self.assertTrue(self.find(f('kind','pdf'), entry_limit=1)['partial'])
        for value in ('/etc','../','Documents/.ssh'):
            with self.assertRaises(ValueError):
                self.find(f('in',value))
        with self.assertRaises(ValueError):
            self.find(f('size',{'op':'exec','bytes':1}))
        self.assertEqual(self.find(f('in','Pictures'), f('in','Documents'))['total'],0)

    def test_negated_folder_and_extension(self):
        self.put('Documents/work.pdf')
        self.put('Downloads/work.pdf')
        self.put('Documents/picture.png')
        result = self.find(f('in','Downloads',True),f('ext',['PDF'.lower(),'png']),f('ext',['png'],True))
        self.assertEqual([x['name'] for x in result['files']], ['work.pdf'])

    def test_suffix_only_for_filters_which_need_it(self):
        self.put('Folder.pdf/first.PDF', b'a'*120)
        self.put('plainfile', b'a'*120)
        self.put('report.txt', b'a'*120)
        with patch.object(spotlight, 'advanced_mounts', return_value=[]), \
                patch.object(spotlight, 'Path', wraps=Path) as suffix_probe:
            self.assertEqual(self.find(f('kind','file'))['total'],3)
            self.assertEqual(self.find(f('size',{'op':'>=', 'bytes':100}))['total'],3)
            self.assertEqual(self.find(f('kind','folder'))['total'],1)
            self.assertEqual(self.find(f('name','report'))['total'],1)
            self.assertEqual(suffix_probe.call_count,0)
            self.assertEqual([x['name'] for x in self.find(f('kind','pdf'))['files']], ['first.PDF'])
            self.assertEqual(suffix_probe.call_count,3)
            self.assertEqual([x['name'] for x in self.find(f('kind','other'))['files']], ['plainfile'])
            result=self.find(f('ext',['pdf'],True))
            self.assertCountEqual([x['name'] for x in result['files']], ['Folder.pdf','plainfile','report.txt'])

    def test_tied_casefolded_names_and_fixed_entry_limit(self):
        for name in ['STRASSE.pdf','Straße.pdf','strasse.pdf','z.pdf']:
            self.put(name, modified=100)
        result=self.find(f('kind','file'))
        self.assertEqual([row['name'] for row in result['files']],['STRASSE.pdf','Straße.pdf','strasse.pdf','z.pdf'])
        limited=self.find(f('kind','file'),entry_limit=2)
        self.assertTrue(limited['partial'])
        self.assertEqual(limited['total'],2)

    def test_helper_handle_uses_structured_filters(self):
        self.put('Documents/test.pdf')
        with patch.object(spotlight.Path,'home',return_value=self.root):
            result = spotlight.handle({'operation':'files-advanced','filters':[f('kind','pdf')]}, self.root, '')
        self.assertEqual(result['total'],1)


    def test_folder_choices_preserve_real_names_and_skip_remote_or_hidden(self):
        for name in ['Dokumente','My Projects','.secret','node_modules','remote']:
            (self.root/name).mkdir()
        self.put('file.pdf')
        os.symlink(self.root/'Dokumente',self.root/'linked')
        with patch.object(spotlight,'advanced_mounts',return_value=[str(self.root/'remote')]):
            self.assertEqual(spotlight.visible_home_folders(self.root),['Dokumente','My Projects'])
            with patch.object(spotlight.Path,'home',return_value=self.root):
                result=spotlight.handle({'operation':'folder-choices'},self.root,'')
            self.assertEqual(result['folders'],['Dokumente','My Projects'])
