import importlib.util,json,tempfile,unittest
from pathlib import Path
BASE=Path(__file__).resolve().parents[2]
class MarketsTests(unittest.TestCase):
 def test_verified_metadata_transport(self):
  self.assertTrue((BASE/'scripts/desktop_expansion/markets.py').exists(), 'markets backend missing')
  spec=importlib.util.spec_from_file_location('markets',BASE/'scripts/desktop_expansion/markets.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  calls=[]
  def transport(url,timeout):
   calls.append((url,timeout));return json.dumps({'chart':{'result':[{'meta':{'symbol':'^FTSE','currency':'GBP','longName':'FTSE 100','regularMarketPrice':10552.05,'regularMarketTime':1791560129,'instrumentType':'INDEX'}}],'error':None}}).encode()
  with tempfile.TemporaryDirectory() as cache:
   r=m.fetch(['^FTSE'],Path(cache),transport,1791560200)
   self.assertEqual(r['quotes'][0]['price'],10552.05);self.assertEqual(r['quotes'][0]['unit'],'points');self.assertEqual(calls[0][1],8)
   m.fetch(['^FTSE'],Path(cache),transport,1791560300);self.assertEqual(len(calls),1)
 def test_rejects_injection_and_reports_unknown(self):
  spec=importlib.util.spec_from_file_location('markets',BASE/'scripts/desktop_expansion/markets.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  with tempfile.TemporaryDirectory() as cache:
   calls=[]
   def bad(url,timeout):calls.append(url);return b'{"chart":{"result":null,"error":{"description":"No data found"}}}'
   r=m.fetch(['https://evil.invalid','FAKE'],Path(cache),bad,1000)
   self.assertEqual(len(calls),1);self.assertEqual(len(r['quotes']),0);self.assertEqual(len(r['errors']),2)
 def test_stale_cache_survives_provider_failure(self):
  spec=importlib.util.spec_from_file_location('markets',BASE/'scripts/desktop_expansion/markets.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  with tempfile.TemporaryDirectory() as cache:
   p=Path(cache)/'%5EFTSE.json';p.write_text(json.dumps({'symbol':'^FTSE','price':10,'quotedAt':100,'fetchedAt':100}))
   def blocked(url,timeout):raise TimeoutError('blocked')
   r=m.fetch(['^FTSE'],Path(cache),blocked,1100)
   self.assertTrue(r['quotes'][0]['stale']);self.assertIn('Unavailable',r['error'])
if __name__=='__main__':unittest.main()
