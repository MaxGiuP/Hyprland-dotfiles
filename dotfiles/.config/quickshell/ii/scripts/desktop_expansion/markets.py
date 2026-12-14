"""Bounded read-only public Yahoo Finance chart metadata. No portfolio access."""
import argparse,json,math,os,re,time,urllib.request
from pathlib import Path
from urllib.parse import quote
PROVIDER='Yahoo Finance (public chart)'
SYMBOL=re.compile(r'\^?[A-Z0-9][A-Z0-9.=-]{0,19}\Z')
def transport(url,timeout):
 with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'Mozilla/5.0'}),timeout=timeout) as response:
  data=response.read(262145)
  if len(data)>262144:raise ValueError('Response too large')
  return data
def fetch(symbols,cache,request=transport,now=None):
 now=time.time() if now is None else now
 cache.mkdir(parents=True,exist_ok=True)
 results=[];errors=[]
 if len(symbols)>8:
  return {'provider':PROVIDER,'quotes':[],'errors':['At most eight symbols'],'updatedAt':now,'error':'At most eight symbols'}
 for symbol in dict.fromkeys(symbols):
  if not SYMBOL.fullmatch(symbol):
   errors.append(symbol+': Invalid symbol');continue
  path=cache/(quote(symbol,safe='')+'.json');old=None
  try:
   old=json.loads(path.read_text())
   if 0 <= now-old['fetchedAt'] < 900:
    results.append(dict(old,stale=now-old['quotedAt']>86400));continue
  except (OSError,ValueError,KeyError,TypeError):old=None
  try:
   raw=json.loads(request('https://query2.finance.yahoo.com/v8/finance/chart/'+quote(symbol,safe='')+'?interval=1d&range=5d',8))
   meta=raw['chart']['result'][0]['meta']
   price=meta['regularMarketPrice'];stamp=meta['regularMarketTime']
   if meta['symbol']!=symbol or not isinstance(price,(int,float)) or not math.isfinite(price) or not isinstance(stamp,(int,float)) or stamp<=0 or not re.fullmatch('[A-Z]{3}',meta['currency']):raise ValueError('Invalid quote metadata')
   item={'symbol':symbol,'name':meta.get('longName',symbol),'price':price,'currency':meta['currency'],'quotedAt':stamp,'fetchedAt':now,'unit':'points' if meta.get('instrumentType')=='INDEX' else meta['currency'],'stale':now-stamp>86400}
   path.write_text(json.dumps(item));results.append(item)
  except Exception as exc:
   errors.append(symbol+': Unavailable ('+type(exc).__name__+')')
   if old:results.append(dict(old,stale=True))
 return {'provider':PROVIDER,'quotes':results,'errors':errors,'updatedAt':now,'error':'; '.join(errors)}
def main():
 parser=argparse.ArgumentParser();parser.add_argument('--symbols',default='^FTSE,^GSPC');args=parser.parse_args()
 cache=Path(os.environ.get('XDG_CACHE_HOME',str(Path.home()/'.cache')))/'ii/sidebar-markets'
 try:result=fetch(args.symbols.split(','),cache)
 except Exception as exc:result={'provider':PROVIDER,'quotes':[],'error':'Unavailable ('+type(exc).__name__+')','errors':[],'updatedAt':time.time()}
 print(json.dumps(result,allow_nan=False))
if __name__=='__main__':main()
