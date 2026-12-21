import json, os, sqlite3, subprocess, tempfile, unittest
from pathlib import Path
STAGE=Path(__file__).resolve().parents[1]
HELPER=STAGE/'scripts/desktop_expansion/file_index.py'
class IndexTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(); self.r=Path(self.tmp.name); self.root=self.r/'selected';self.root.mkdir();self.cache=self.r/'cache'
  self.p={'enabled':True,'roots':[str(self.root)],'exclusions':[]}
 def tearDown(self):self.tmp.cleanup()
 def call(self, action, text='', prefs=None):
  x=subprocess.run(['python',str(HELPER),action,json.dumps(self.p if prefs is None else prefs),text],env={**os.environ,'XDG_CACHE_HOME':str(self.cache)},text=True,capture_output=True)
  self.assertEqual(x.returncode,0,x.stderr);return json.loads(x.stdout)
 def test_real_fts_rebuild_query(self):
  (self.root/'notes.md').write_text('A unique telescope discovery')
  self.assertTrue(HELPER.exists(),'index helper missing')
  self.assertTrue(self.call('rebuild')['ok'])
  rows=self.call('query','telescope')['results'];self.assertEqual(len(rows),1);self.assertEqual(rows[0]['title'],'notes.md');self.assertIn('telescope',rows[0]['preview'])
  db=next(self.cache.rglob('*.sqlite'));self.assertEqual(db.stat().st_mode&0o777,0o600)
  with sqlite3.connect(db) as c:self.assertIn('fts5',c.execute("select sql from sqlite_master where name='files'").fetchone()[0])
 def test_scope_secrets_symlinks_limits_and_disabled(self):
  (self.root/'good.txt').write_text('constellation public notes')
  (self.root/'credentials.txt').write_text('constellation')
  (self.root/'innocent.txt').write_text('password = constellation')
  (self.root/'.git').mkdir();(self.root/'.git/hidden.txt').write_text('constellation')
  (self.root/'skip.txt').write_text('constellation');self.p['exclusions']=['skip*']
  (self.root/'binary.png').write_text('constellation')
  (self.root/'huge.txt').write_text('constellation'*100000)
  outside=self.r/'outside.txt';outside.write_text('constellation');(self.root/'linked.txt').symlink_to(outside)
  self.call('rebuild');rows=self.call('query','constellation')['results']
  self.assertEqual([r['title'] for r in rows],['good.txt'])
  self.assertEqual(self.call('query','constellation',{'enabled':False})['results'],[])
  self.assertEqual(self.call('rebuild',prefs={'enabled':False})['status'],'Disabled')
  self.p['roots']=[str(Path.home())];self.assertFalse(self.call('rebuild')['ok'])
 def test_rebuild_invalidates_rename_delete_update_and_policy(self):
  p=self.root/'old.txt';p.write_text('telescope');self.call('rebuild')
  p.rename(self.root/'new.txt');self.call('rebuild');self.assertEqual(self.call('query','telescope')['results'][0]['title'],'new.txt')
  (self.root/'new.txt').write_text('galaxy');self.call('rebuild');self.assertEqual(self.call('query','telescope')['results'],[])
  self.assertEqual(len(self.call('query','galaxy')['results']),1)
  self.p['exclusions']=['*'];self.assertEqual(self.call('query','galaxy')['results'],[])
  self.p['exclusions']=[];(self.root/'new.txt').unlink();self.call('rebuild');self.assertEqual(self.call('query','galaxy')['results'],[])
 def test_filename_only_count_and_injection(self):
  (self.root/'galaxy.txt').write_text('telescope');self.p['filenameOnly']=True;self.call('rebuild')
  self.assertEqual(self.call('query','telescope')['results'],[])
  self.assertEqual(self.call('query','galaxy')['results'][0]['preview'],'')
  self.assertTrue(self.call('query','\" OR 1=1; --')['ok'])
  self.p['maxFiles']=1;(self.root/'second.txt').write_text('more');self.assertEqual(self.call('rebuild')['count'],1)
 def test_cancelled_rebuild_keeps_previous_index_and_removes_partial_cache(self):
  import time
  (self.root/'original.txt').write_text('telescope');self.call('rebuild')
  for i in range(600):(self.root/f'{i}.txt').write_text('galaxy '*4096)
  process=subprocess.Popen(['python',str(HELPER),'rebuild',json.dumps(self.p)],env={**os.environ,'XDG_CACHE_HOME':str(self.cache)},stdout=subprocess.PIPE,text=True)
  end=time.monotonic()+3
  while time.monotonic()<end and process.poll() is None:
   if list((self.cache/'ii-file-search').glob('rebuild-*.sqlite')):break
   time.sleep(0.001)
  self.assertIsNone(process.poll(),'rebuild finished before cancel test could interrupt')
  process.terminate();process.communicate(timeout=3)
  self.assertEqual(len(self.call('query','telescope')['results']),1)
  self.assertEqual(list((self.cache/'ii-file-search').glob('rebuild-*.sqlite')),[])
 def test_sensitive_names_and_key_variants_excluded(self):
  for name in ['env.txt','api_key.txt','cookies.txt','vault.txt']:(self.root/name).write_text('galaxy')
  self.call('rebuild');self.assertEqual(self.call('query','galaxy')['results'],[])
 def test_clear_without_valid_roots_removes_index_and_leaves_files(self):
  p=self.root/'notes.txt';p.write_text('galaxy');self.call('rebuild')
  self.p['roots']=[];response=self.call('clear');self.assertTrue(response['ok']);self.assertFalse((self.cache/'ii-file-search/index.sqlite').exists());self.assertTrue(p.exists())
 def test_newly_modified_files_are_hidden_until_rebuild(self):
  p=self.root/'notes.txt';p.write_text('galaxy');self.call('rebuild');p.write_text('password = galaxy');self.assertEqual(self.call('query','galaxy')['results'],[])
 def test_empty_roots_symlink_directory_and_permissions(self):
  self.p['roots']=[];self.assertFalse(self.call('rebuild')['ok'])
  self.p['roots']=[str(self.root)];outside=self.r/'outside';outside.mkdir();(outside/'notes.txt').write_text('galaxy');(self.root/'linked').symlink_to(outside,target_is_directory=True)
  self.call('rebuild');self.assertEqual(self.call('query','galaxy')['results'],[]);self.assertEqual((self.cache/'ii-file-search').stat().st_mode&0o777,0o700)
 def test_home_ancestors_and_broad_system_scopes_rejected_without_crawling(self):
  import importlib.util
  from unittest.mock import patch
  spec=importlib.util.spec_from_file_location('index_scope_regression',HELPER);assert spec is not None and spec.loader is not None;module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
  home=self.r/'fixturehome';home.mkdir();project=home/'Projects';project.mkdir()
  with patch.object(module.Path,'home',return_value=home):
   for forbidden in [home,self.r,Path('/tmp'),Path('/'),Path('/usr'),Path('/etc'),Path('/proc')]:
    with self.subTest(root=str(forbidden)),self.assertRaises(ValueError):module.policy({'roots':[str(forbidden)]})
   self.assertEqual(module.policy({'roots':[str(project)]})['roots'],[str(project)])
 def test_disabled_never_creates_cache(self):
  self.call('rebuild',prefs={'enabled':False});self.call('query','anything',{'enabled':False});self.assertFalse(self.cache.exists())
if __name__=='__main__':unittest.main()
