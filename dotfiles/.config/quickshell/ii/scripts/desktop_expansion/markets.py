"""Read a small public watchlist from Yahoo Finance's daily chart data."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import json
import math
import os
from pathlib import Path
import re
import tempfile
import time
from urllib.parse import quote
import urllib.request
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


PROVIDER = "Yahoo Finance (public chart)"
SYMBOL = re.compile(r"\^?[A-Z0-9][A-Z0-9.=-]{0,19}")
CACHE_SECONDS = 900
MAX_BYTES = 262144


def transport(url, timeout):
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        data = response.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            raise ValueError("Response too large")
        return data


def positive(value):
    return type(value) in (int, float) and math.isfinite(value) and value > 0


def trading_history(chart, price, stamp):
    meta = chart["meta"]
    try:
        zone = ZoneInfo(meta["exchangeTimezoneName"])
    except (KeyError, ValueError, ZoneInfoNotFoundError):
        zone = timezone(timedelta(seconds=meta.get("gmtoffset", 0)))

    # chartPreviousClose is the close before the requested month. Compare with
    # the last earlier trading session instead, even if today has no bar yet.
    quote_day = datetime.fromtimestamp(stamp, zone).date()
    closes = chart.get("indicators", {}).get("quote", [{}])[0].get("close") or []
    sessions = {}
    for when, close in zip(chart.get("timestamp") or [], closes):
        if positive(when):
            day = datetime.fromtimestamp(when, zone).date()
            if day < quote_day:
                sessions[day] = close if positive(close) else None
    history = [sessions[day] for day in sorted(sessions)[-31:]]
    previous = history[-1] if history else None
    return {
        "series": [p for p in history if p is not None] + [price],
        "previousClose": previous,
        "changePercent": (price - previous) * 100 / previous if previous else None,
    }


def parse_quote(chart, symbol, now):
    meta = chart["meta"]
    price = meta["regularMarketPrice"]
    stamp = meta["regularMarketTime"]
    currency = meta["currency"]
    if (meta["symbol"] != symbol or not positive(price) or not positive(stamp)
            or not re.fullmatch("[A-Z]{3}", currency)):
        raise ValueError("Invalid quote metadata")
    return {
        "symbol": symbol, "name": meta.get("longName") or meta.get("shortName") or symbol,
        "price": price, "currency": currency, "quotedAt": stamp, "fetchedAt": now,
        "unit": "points" if meta.get("instrumentType") == "INDEX" else currency,
        "stale": now - stamp > 86400,
        **trading_history(chart, price, stamp),
    }


def cached_quote(path, symbol):
    try:
        with path.open("rb") as stream:
            old = json.loads(stream.read(MAX_BYTES))
        if old["symbol"] != symbol or not positive(old["price"]) or not positive(old["quotedAt"]) or not positive(old["fetchedAt"]):
            return None
        series = old.get("series")
        if series is None:
            old["series"] = [old["price"]]
        elif not isinstance(series, list) or not series or series[-1] != old["price"]:
            return None
        return old
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        return None


def save_quote(path, item):
    # Closing the sidebar can stop the helper mid-write. Keep the last complete
    # file intact and still show a fresh price if caching is unavailable.
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as stream:
            json.dump(item, stream, allow_nan=False)
        os.replace(stream.name, path)
    except OSError:
        pass


def fetch(symbols, cache, request=transport, now=None, force=False):
    now = time.time() if now is None else now
    results, errors = [], []

    def lookup(symbol):
        if not SYMBOL.fullmatch(symbol):
            return None, symbol + ": Invalid symbol"
        encoded = quote(symbol, safe="")
        path = cache / (encoded + ".json")
        old = cached_quote(path, symbol)
        if old and not force and 0 <= now - old["fetchedAt"] < CACHE_SECONDS:
            return dict(old, stale=now - old["quotedAt"] > 86400), None
        try:
            url = f"https://query2.finance.yahoo.com/v8/finance/chart/{encoded}?interval=1d&range=1mo"
            raw = json.loads(request(url, 8))
            item = parse_quote(raw["chart"]["result"][0], symbol, now)
            save_quote(path, item)
            return item, None
        except Exception as exc:
            return dict(old, stale=True) if old else None, f"{symbol}: Unavailable ({type(exc).__name__})"

    if len(symbols) > 8:
        errors.append("At most eight symbols")
    else:
        # map preserves watchlist order while loading independent quotes together.
        with ThreadPoolExecutor(max_workers=4) as pool:
            for item, error in pool.map(lookup, dict.fromkeys(symbols)):
                if item:
                    results.append(item)
                if error:
                    errors.append(error)
    return {"provider": PROVIDER, "quotes": results, "errors": errors,
            "updatedAt": now, "error": "; ".join(errors)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--symbols", default="^FTSE,^GSPC,^IXIC")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    cache = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "ii/sidebar-markets"
    print(json.dumps(fetch(args.symbols.split(","), cache, force=args.force), allow_nan=False))


if __name__ == "__main__":
    main()
