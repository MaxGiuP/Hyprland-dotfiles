#!/usr/bin/env python3
"""RSS/Atom headlines with bounded, local feed-supplied previews; no article scraping."""
import io
import re
import hashlib
import http.client
import ipaddress
import json
import os
from pathlib import Path
import signal
import socket
import ssl
import tempfile
import time
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime

def article_url(url):
    if not isinstance(url, str) or len(url) > 2048:
        return False
    try:
        p = urllib.parse.urlsplit(url)
        return p.scheme == 'https' and bool(p.hostname) and public_host(p.hostname) and not p.username and not p.password and p.port in (None, 443) and not any(ord(c) < 33 for c in url)
    except ValueError:
        return False

def clean_article_url(url):
    """Drop common campaign identifiers without changing story query parameters."""
    p = urllib.parse.urlsplit(url)
    query = [(k, v) for k, v in urllib.parse.parse_qsl(p.query, keep_blank_values=True)
             if not k.lower().startswith(('utm_', 'at_')) and k.lower() not in ('fbclid', 'gclid', 'mc_cid', 'mc_eid')]
    return urllib.parse.urlunsplit((p.scheme, p.netloc, p.path, urllib.parse.urlencode(query), p.fragment))

def plain(value):
    return re.sub(r'\s+', ' ', re.sub(r'<[^>]*>', '', value or '')).strip()[:300]

def parse_feed(data, feed_url):
    if len(data) > 1048576 or b'\x00' in data or re.search(br'<!\s*(?:DOCTYPE|ENTITY)', data, re.I):
        raise ValueError('Oversized feed or unsafe XML declaration')
    tree = ET.fromstring(data)
    local = lambda tag: tag.rsplit('}', 1)[-1]
    text = lambda node, name: next((e.text or '' for e in node if local(e.tag) == name), '')
    channel = next((e for e in tree if local(e.tag) == 'channel'), tree)
    source = plain(text(channel, 'title')) or urllib.parse.urlsplit(feed_url).hostname
    rows = []
    for entry in tree.iter():
        if local(entry.tag) not in ('item', 'entry'):
            continue
        link = text(entry, 'link')
        if not link:
            link = next((e.get('href', '') for e in entry if local(e.tag) == 'link' and e.get('rel', 'alternate') == 'alternate'), '')
        title = plain(text(entry, 'title'))
        if not title or not article_url(link):
            continue
        published = text(entry, 'pubDate') or text(entry, 'published') or text(entry, 'updated')
        image = ''
        for element in entry.iter():
            tag = local(element.tag)
            kind = element.get('type', '')
            is_image = (element.tag in ('{http://search.yahoo.com/mrss/}thumbnail', '{http://search.yahoo.com/mrss/}content')
                        and (tag == 'thumbnail' or element.get('medium') == 'image' or kind.startswith('image/')))
            is_image = is_image or (tag == 'enclosure' and kind.startswith('image/')) or (tag == 'link' and element.get('rel') == 'enclosure' and kind.startswith('image/'))
            candidate = element.get('url', '') or element.get('href', '')
            if is_image and article_url(candidate):
                image = candidate
                break
        rows.append({'title': title, 'url': clean_article_url(link), 'source': source, 'published': plain(published), 'feed': feed_url, 'imageUrl': image})
        if len(rows) >= 5:
            break
    return rows

DEFAULTS = ['https://feeds.bbci.co.uk/news/uk/rss.xml', 'https://feeds.bbci.co.uk/news/technology/rss.xml']
LIMIT = 1048576
TTL = 900

def public_host(host):
    host = host.lower().rstrip('.')
    if host == 'localhost' or host.endswith(('.localhost', '.local', '.internal', '.home', '.lan')):
        return False
    try:
        ip = ipaddress.ip_address(host)
        return ip.is_global and not ip.is_multicast
    except ValueError:
        return '.' in host and bool(re.fullmatch(r'[a-z0-9.-]+', host))

def validate_url(url):
    if not isinstance(url, str) or len(url) > 2048 or not article_url(url):
        raise ValueError('Only public HTTPS URLs on port 443 are allowed')
    p = urllib.parse.urlsplit(url)
    answers = socket.getaddrinfo(p.hostname, 443, type=socket.SOCK_STREAM)
    if not answers or any(not public_host(row[4][0]) for row in answers):
        raise ValueError('Feed hostname resolves to a non-public address')
    return p, answers

class PublicHTTPS(http.client.HTTPSConnection):
    """Pin the validated address, retaining hostname for SNI/certificate validation.

    No proxy environment support and no second DNS lookup (rebinding protection).
    """
    def __init__(self, host, answers, timeout):
        super().__init__(host, timeout=timeout, context=ssl.create_default_context())
        self.answers = answers

    def connect(self):
        family, kind, proto, _, address = self.answers[0]
        sock = socket.socket(family, kind, proto)
        try:
            sock.settimeout(self.timeout)
            sock.connect(address)
            self.sock = self._context.wrap_socket(sock, server_hostname=self.host)
        except Exception:
            sock.close()
            raise

def deadline(signum, frame):
    raise TimeoutError('Feed timed out after 8 seconds')

def fetch_bytes(url, limit=LIMIT, seconds=8, image=False):
    previous = signal.signal(signal.SIGALRM, deadline)
    signal.setitimer(signal.ITIMER_REAL, seconds)
    try:
        for hop in range(5):
            p, answers = validate_url(url)
            connection = PublicHTTPS(p.hostname, answers, timeout=seconds)
            try:
                connection.request('GET', urllib.parse.urlunsplit(('', '', p.path or '/', p.query, '')),
                                   headers={'User-Agent': 'SidebarHeadlines/1.0', 'Accept': 'image/jpeg, image/png, image/webp' if image else 'application/rss+xml, application/atom+xml, application/xml, text/xml', 'Accept-Encoding': 'identity'})
                response = connection.getresponse()
                if response.status in (301, 302, 303, 307, 308):
                    location = response.getheader('Location')
                    if not location:
                        raise ValueError('Redirect missing location')
                    url = urllib.parse.urljoin(url, location)
                    continue  # EVERY redirect gets the same DNS/HTTPS validation.
                if response.status != 200:
                    raise ValueError('Feed returned HTTP ' + str(response.status))
                if response.getheader('Content-Encoding', 'identity') not in ('identity', ''):
                    raise ValueError('Compressed responses are not accepted')
                size = response.getheader('Content-Length')
                if size and int(size) > limit:
                    raise ValueError('Feed exceeds 1 MiB')
                data = response.read(limit + 1)
                if len(data) > limit:
                    raise ValueError('Feed exceeds 1 MiB')
                return data
            finally:
                connection.close()
        raise ValueError('Too many redirects')
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, previous)

def fetch(url):
    return parse_feed(fetch_bytes(url), url)


def prune_previews(directory):
    # A demand cancellation may interrupt the atomic write; discard orphan temps.
    for temporary in directory.glob('.preview-*'):
        temporary.unlink(missing_ok=True)
    files = sorted(directory.glob('*.jpg'), key=lambda p: p.lstat().st_mtime, reverse=True)
    total = 0
    for index, path in enumerate(files):
        size = path.lstat().st_size
        if path.is_symlink() or index >= 32 or total + size > 4 * LIMIT:
            path.unlink(missing_ok=True)
        else:
            total += size


def cache_preview(url, directory):
    """Reuse pinned HTTPS transport; never hand a remote URL to Qt's decoder.

    Pillow is optional: missing decoder simply gives the themed fallback.
    Strict header dimensions before decode, first frame only, normalized JPEG.
    """
    if not article_url(url):
        return ''
    path = directory/(hashlib.sha256(url.encode()).hexdigest()+'.jpg')
    try:
        from PIL import Image
        if path.is_symlink():
            return ''
        if path.exists() and path.stat().st_size <= 131072 and time.time()-path.stat().st_mtime < 86400:
            try:
                with Image.open(path) as cached:
                    if cached.format == 'JPEG' and 0 < cached.width <= 256 and 0 < cached.height <= 160:
                        cached.verify()
                        return path.as_uri()
            except (OSError, ValueError, SyntaxError):
                # Corruption must not suppress refresh for the cache's full TTL.
                path.unlink(missing_ok=True)
        data = fetch_bytes(url, 524288, 3, True)
        if len(data) > 524288:
            raise ValueError('Preview too large')
        with Image.open(io.BytesIO(data)) as image:
            if image.format not in ('JPEG', 'PNG', 'WEBP') or not (0 < image.width <= 4096 and 0 < image.height <= 4096) or image.width*image.height > 8000000:
                raise ValueError('Preview dimensions or format not allowed')
            image.seek(0)
            image.thumbnail((256, 160))
            normalized = image.convert('RGB')
            output = io.BytesIO()
            normalized.save(output, format='JPEG', quality=80)
        if output.tell() > 131072:
            raise ValueError('Normalized preview too large')
        fd, temporary = tempfile.mkstemp(dir=directory, prefix='.preview-')
        try:
            with os.fdopen(fd, 'wb') as target:
                target.write(output.getvalue())
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return path.as_uri()
    except Exception:
        return ''


def cache_dir():
    directory = Path(os.environ.get('XDG_CACHE_HOME', str(Path.home()/'.cache')))/'illogical-impulse'/'sidebar-news'
    directory.parent.mkdir(parents=True, exist_ok=True)
    if directory.is_symlink():
        raise ValueError('Unsafe cache directory')
    directory.mkdir(mode=0o700, exist_ok=True)
    directory.chmod(0o700)
    return directory

def collect(feeds, force=False):
    if not isinstance(feeds, list) or len(feeds) > 2:
        raise ValueError('Choose at most two feed URLs')
    directory = cache_dir()
    states = []
    for url in dict.fromkeys(feeds):
        if not article_url(url):
            states.append({'url': str(url)[:2048], 'items': [], 'updated': 0, 'stale': True, 'error': 'Only public HTTPS feed URLs are allowed'})
            continue
        path = directory/(hashlib.sha256(url.encode()).hexdigest()+'.json')
        cached = {}
        try:
            if not path.is_symlink() and path.stat().st_size <= LIMIT:
                cached = json.loads(path.read_text())
                if (cached.get('url') != url or not isinstance(cached.get('items'), list)
                        or not isinstance(cached.get('updated'), (int, float))
                        or not 0 < cached['updated'] <= time.time()
                        or any(not isinstance(row, dict) or not article_url(row.get('url'))
                               or not isinstance(row.get('title'), str) for row in cached['items'])):
                    cached = {}
        except (OSError, ValueError, TypeError, AttributeError):
            cached = {}
        state = {'url': url, 'items': cached.get('items', [])[:5], 'updated': cached.get('updated', 0), 'stale': False, 'error': ''}
        if force or not state['updated'] or time.time()-state['updated'] >= TTL:
            try:
                rows = fetch(url)
                state.update(items=rows, updated=int(time.time()))
                fd, temp = tempfile.mkstemp(dir=directory)
                try:
                    with os.fdopen(fd, 'w') as output:
                        json.dump(state, output)
                    os.replace(temp, path)
                finally:
                    if os.path.exists(temp):
                        os.unlink(temp)
            except Exception as error:
                state.update(stale=True, error=plain(str(error)) or type(error).__name__)
        states.append(state)
    # Interleave rather than bury the second source; deduplicate and cap globally.
    items, seen = [], set()
    for index in range(5):
        for state in states:
            if index < len(state['items']):
                row = state['items'][index]
                if not isinstance(row, dict) or not article_url(row.get('url', '')) or row['url'] in seen:
                    continue
                seen.add(row['url'])
                items.append(dict(row, stale=state['stale'], updated=state['updated']))
    # Only visible rows are downloaded, and persisted arbitrary local paths ignored.
    previews = directory/'previews'
    if previews.is_symlink():
        raise ValueError('Unsafe preview cache directory')
    previews.mkdir(mode=0o700, exist_ok=True)
    prune_previews(previews)
    for row in items[:5]:
        row['image'] = cache_preview(row.get('imageUrl', ''), previews)
    prune_previews(previews)
    return {'items': items[:5], 'feeds': [{k:v for k,v in s.items() if k != 'items'} for s in states]}

if __name__ == '__main__':
    try:
        feeds = json.loads(sys.argv[1]) if len(sys.argv) > 1 else DEFAULTS
        print(json.dumps(collect(feeds, '--force' in sys.argv[2:])))
    except Exception as error:
        print(json.dumps({'items': [], 'feeds': [], 'error': plain(str(error))}))
        sys.exit(1)
