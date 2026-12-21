import importlib.util
from pathlib import Path
import unittest
P=Path(__file__).resolve().parents[1]/'scripts/desktop_expansion/news_feed.py'
class News(unittest.TestCase):
 def test_rss_plain_safe_five(self):
  self.assertTrue(P.exists(), 'RSS backend missing')
  spec=importlib.util.spec_from_file_location('news_feed',P);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  xml=b'<rss><channel><title>BBC UK</title><item><title>News &amp; tech</title><link>https://www.bbc.co.uk/news/a</link><pubDate>Sun, 11 Oct 2026 10:00:00 GMT</pubDate></item><item><title>Bad</title><link>javascript:alert(1)</link></item></channel></rss>'
  rows=m.parse_feed(xml,'https://feeds.bbci.co.uk/news/rss.xml')
  self.assertEqual(len(rows),1);self.assertEqual(rows[0]['title'],'News & tech');self.assertEqual(rows[0]['source'],'BBC UK');self.assertTrue(rows[0]['published'])
 def module(self):
  spec=importlib.util.spec_from_file_location('news_feed',P);assert spec and spec.loader;m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
 def test_public_validation_redirect_limits_and_cache(self):
  import socket, tempfile, json, os
  from unittest.mock import patch
  m=self.module();self.assertTrue(hasattr(m,'collect'),'Safe fetch/cache missing')
  answers=lambda *args,**kw: [(socket.AF_INET,socket.SOCK_STREAM,6,'',('93.184.216.34',443))]
  with patch.object(m.socket,'getaddrinfo',answers):
   for bad in ['http://example.com/feed','https://localhost/feed','https://127.0.0.1/feed','https://[::1]/feed','https://a:b@example.com/feed','https://example.com:444/feed']:
    with self.assertRaises(ValueError,msg=bad):m.validate_url(bad)
   with patch.object(m.socket,'getaddrinfo',return_value=[(socket.AF_INET,socket.SOCK_STREAM,6,'',('10.0.0.1',443))]):
    with self.assertRaises(ValueError):m.validate_url('https://example.com/')
   class Response:
    status=200
    def getheader(self,key,default=None):return default
    def read(self,n):return b'<rss><channel><title>Fixture</title><item><title>Safe</title><link>https://example.com/a</link></item></channel></rss>'
   class Connection:
    def __init__(self,*a,**k):self.sock=type('S',(),{'settimeout':lambda *a:None})()
    def request(self,*a,**k):pass
    def getresponse(self):return Response()
    def close(self):pass
   with patch.object(m,'PublicHTTPS',Connection):
    self.assertEqual(m.fetch('https://example.com/rss')[0]['title'],'Safe')
    with patch.object(Response,'status',302),patch.object(Response,'getheader',return_value='http://127.0.0.1/'):
     with self.assertRaises(ValueError):m.fetch('https://example.com/rss')
   with tempfile.TemporaryDirectory() as d:
    with patch.dict(os.environ,{'XDG_CACHE_HOME':d}),patch.object(m,'fetch',return_value=[{'title':'Last good','url':'https://example.com/a'}]) as fetch:
     a=m.collect(['https://example.com/rss']);self.assertFalse(a['feeds'][0]['stale']);self.assertEqual(fetch.call_count,1)
     m.collect(['https://example.com/rss']);self.assertEqual(fetch.call_count,1)
     files=list(Path(d).rglob('*.json'));self.assertEqual(len(files),1);self.assertEqual(files[0].stat().st_mode & 0o777,0o600)
     record=json.loads(files[0].read_text());record['updated']=1;files[0].write_text(json.dumps(record))
    with patch.dict(os.environ,{'XDG_CACHE_HOME':d}),patch.object(m,'fetch',side_effect=TimeoutError('timed out')):
     result=m.collect(['https://example.com/rss']);self.assertEqual(result['items'][0]['title'],'Last good');self.assertTrue(result['feeds'][0]['stale']);self.assertIn('timed out',result['feeds'][0]['error'])
 def test_atom_and_xml_attacks(self):
  m=self.module()
  for xml in [b'<!DOCTYPE rss [<!ENTITY x "attack">]><rss/>',b'<!ENTITY x SYSTEM "file:///etc/passwd"><rss/>',b'a'*1048577]:
   with self.assertRaises(ValueError):m.parse_feed(xml,'https://example.com/')
  rows=m.parse_feed(b'<feed xmlns="http://www.w3.org/2005/Atom"><title>Tech</title><entry><title>&lt;b&gt;Plain&lt;/b&gt;</title><link href="https://example.com/a"/><updated>2026-10-11T10:00:00Z</updated></entry></feed>','https://example.com/')
  self.assertEqual(rows[0]['title'],'Plain');self.assertEqual(rows[0]['source'],'Tech')
 def test_tracking_removed_public_articles_and_global_cap(self):
  m=self.module();self.assertTrue(hasattr(m,'clean_article_url'),'Tracker removal missing')
  url='https://example.com/a?at_medium=RSS&utm_source=x&story=42&fbclid=secret'
  self.assertEqual(m.clean_article_url(url),'https://example.com/a?story=42')
  for bad in ['https://localhost/a','https://192.168.2.2/a','https://[::1]/a','https://example.com/a\n']:
   self.assertFalse(m.article_url(bad),bad)
  with self.assertRaises(ValueError):m.parse_feed('<!DOCTYPE rss><rss/>'.encode('utf-16'),'https://example.com/rss')
  import tempfile, os
  from unittest.mock import patch
  with tempfile.TemporaryDirectory() as d,patch.dict(os.environ,{'XDG_CACHE_HOME':d}),patch.object(m,'fetch',side_effect=lambda url:[{'title':str(i),'url':url+'/'+str(i)} for i in range(5)]):
   data=m.collect(['https://example.com/uk','https://example.com/tech'])
   self.assertEqual(len(data['items']),5);self.assertEqual(data['items'][1]['url'],'https://example.com/tech/0')
 def test_transport_bounds_and_redirect_dns(self):
  m=self.module()
  import socket
  from unittest.mock import patch
  public=[(socket.AF_INET,socket.SOCK_STREAM,6,'',('93.184.216.34',443))]
  private=[(socket.AF_INET,socket.SOCK_STREAM,6,'',('192.168.1.10',443))]
  class R:
   status=200
   headers={}
   data=b'<rss/>'
   def getheader(self,k,default=None):return self.headers.get(k,default)
   def read(self,n):return self.data[:n]
  class C:
   def __init__(self,*a,**kw):self.timeout=kw['timeout']
   def request(self,*a,**kw):pass
   def getresponse(self):return R()
   def close(self):pass
  with patch.object(m.socket,'getaddrinfo',return_value=public),patch.object(m,'PublicHTTPS',C):
   for headers in [{'Content-Length':'1048577'},{'Content-Encoding':'gzip'}]:
    with patch.object(R,'headers',headers),self.assertRaises(ValueError):m.fetch('https://example.com/rss')
   with patch.object(R,'data',b'a'*1048577),self.assertRaises(ValueError):m.fetch('https://example.com/rss')
   with patch.object(R,'status',302),patch.object(R,'headers',{'Location':'https://example.org/private'}),patch.object(m.socket,'getaddrinfo',side_effect=[public,private]),self.assertRaises(ValueError):m.fetch('https://example.com/rss')
   with patch.object(R,'status',302),patch.object(R,'headers',{'Location':'https://example.com/again'}),self.assertRaises(ValueError):m.fetch('https://example.com/rss')
   with patch.object(C,'getresponse',side_effect=TimeoutError('network timed out')),self.assertRaises(TimeoutError):m.fetch('https://example.com/rss')
 def test_real_tls_http_rss_fixture(self):
  import http.server, ssl, socket, threading, subprocess, tempfile
  from unittest.mock import patch
  m=self.module()
  with tempfile.TemporaryDirectory() as d:
   d=Path(d);cert=d/'cert.pem';key=d/'key.pem'
   subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1','-keyout',str(key),'-out',str(cert),'-subj','/CN=example.com','-addext','subjectAltName=DNS:example.com'],check=True,capture_output=True)
   class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*a):pass
    def do_GET(self):
     self.send_response(200);self.send_header('Content-Type','application/rss+xml');self.end_headers()
     self.wfile.write(b'<rss><channel><title>TLS fixture</title><item><title>Real socket headline</title><link>https://example.com/article</link></item></channel></rss>')
   server=http.server.HTTPServer(('127.0.0.1',0),Handler)
   context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(cert,key)
   server.socket=context.wrap_socket(server.socket,server_side=True)
   worker=threading.Thread(target=server.serve_forever,daemon=True);worker.start()
   real=m.PublicHTTPS
   captured=[]
   class FixtureHTTPS(real):
    def __init__(self,host,answers,timeout):
     captured.append((host,answers[0][4][0],timeout))
     super().__init__(host,[(socket.AF_INET,socket.SOCK_STREAM,6,'',server.server_address)],timeout)
     self._context=ssl.create_default_context(cafile=str(cert))
   try:
    with patch.object(m.socket,'getaddrinfo',return_value=[(socket.AF_INET,socket.SOCK_STREAM,6,'',('93.184.216.34',443))]),patch.object(m,'PublicHTTPS',FixtureHTTPS):
     result=m.fetch('https://example.com/rss');self.assertEqual(result[0]['title'],'Real socket headline')
     self.assertEqual(captured,[('example.com','93.184.216.34',8)])
   finally:
    server.shutdown();server.server_close();worker.join()
 def test_malformed_cache_does_not_break_or_open_unsafe_items(self):
  import tempfile, os, json, time
  from unittest.mock import patch
  m=self.module();url='https://example.com/rss'
  with tempfile.TemporaryDirectory() as d,patch.dict(os.environ,{'XDG_CACHE_HOME':d}),patch.object(m,'fetch',return_value=[{'title':'Good','url':'https://example.com/a'}]) as fetch:
   m.collect([url]);path=next(Path(d).rglob('*.json'))
   for updated in ['bad',float('nan'),time.time()+999999]:
    path.write_text(json.dumps({'url':url,'updated':updated,'items':[{'title':'Unsafe','url':{'not':'a url'}}]}))
    result=m.collect([url]);self.assertEqual(result['items'][0]['title'],'Good')
   self.assertEqual(fetch.call_count,4)
if __name__=='__main__':unittest.main()
