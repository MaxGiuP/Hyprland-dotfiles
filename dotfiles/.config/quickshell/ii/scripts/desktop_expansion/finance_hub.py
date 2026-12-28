#!/usr/bin/env python3
"""Local FX/crypto converter & offline IBKR Activity Statement CSV parser.

Pure Python stdlib. No background daemons, no broker credentials required.
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import csv
from datetime import date, datetime
import json
import math
import os
from pathlib import Path
import re
import socket
import stat
import sys
import tempfile
import time
import urllib.request

FIAT = ("GBP", "EUR", "USD", "CHF", "JPY", "CAD", "AUD")
CRYPTO = ("BTC", "ETH", "SOL")
SUPPORTED_CODES = FIAT + CRYPTO

# Yahoo Finance ticker -> ("direct" if price is USD per 1 unit, "inverse" if units per 1 USD)
RATE_TICKERS: dict[str, tuple[str, str]] = {
    "GBP": ("GBPUSD=X", "direct"),
    "EUR": ("EURUSD=X", "direct"),
    "AUD": ("AUDUSD=X", "direct"),
    "CHF": ("CHF=X", "inverse"),
    "JPY": ("JPY=X", "inverse"),
    "CAD": ("CAD=X", "inverse"),
    "BTC": ("BTC-USD", "direct"),
    "ETH": ("ETH-USD", "direct"),
    "SOL": ("SOL-USD", "direct"),
}

CACHE_SECONDS = 900
MAX_BYTES = 262144
IBKR_PORTS = (
    (4001, "IB Gateway (Live)"),
    (4002, "IB Gateway (Paper)"),
    (7496, "TWS (Live)"),
    (7497, "TWS (Paper)"),
)
OPTION_DATE_RE = re.compile(r"\b(\d{2}[A-Z]{3}\d{2}|\d{4}-\d{2}-\d{2}|\d{8})\b")
OPTION_OCC_RE = re.compile(r"\b([A-Z]{1,6})\s*(\d{2})(\d{2})(\d{2})([CP])(\d+(?:\.\d+)?)\b")


def default_cache_file() -> Path:
    base = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache")))
    return base / "ii/finance-hub/rates.json"


def default_portfolio_file() -> Path:
    state = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
    return state / "quickshell/user/finance/ibkr_portfolio.json"


def _atomic_write(path: Path, data: dict, dir_mode: int = 0o700, file_mode: int = 0o600) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path.parent, dir_mode)
    except OSError:
        pass
    fd, tmp_name = tempfile.mkstemp(prefix=".fin-", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, allow_nan=False, indent=2)
        os.chmod(tmp_name, file_mode)
        os.replace(tmp_name, path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def _positive(value: object) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value > 0


def _transport(url: str, timeout: float = 6.0) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        payload = response.read(MAX_BYTES + 1)
        if len(payload) > MAX_BYTES:
            raise ValueError("Response too large")
        return payload


def _read_cached_rates(cache_file: Path) -> dict | None:
    try:
        data = json.loads(cache_file.read_text(encoding="utf-8"))
        rates = data.get("usdPerUnit")
        updated = data.get("updatedAt")
        if isinstance(rates, dict) and _positive(updated) and "USD" in rates:
            return data
    except (OSError, ValueError, TypeError):
        return None
    return None


def fetch_rates(
    cache_file: Path | None = None,
    request=_transport,
    now: float | None = None,
    force: bool = False,
) -> dict:
    now = time.time() if now is None else now
    cache = cache_file or default_cache_file()
    old = _read_cached_rates(cache)
    if old and not force and 0 <= now - float(old["updatedAt"]) < CACHE_SECONDS:
        return {**old, "stale": False, "cached": True}

    usd_per_unit: dict[str, float] = {"USD": 1.0}
    errors: list[str] = []

    def load_one(item: tuple[str, tuple[str, str]]) -> tuple[str, float | None, str | None]:
        code, (ticker, mode) = item
        url = f"https://query2.finance.yahoo.com/v8/finance/chart/{ticker}?interval=1d&range=1d"
        try:
            raw = json.loads(request(url, 6))
            meta = raw["chart"]["result"][0]["meta"]
            price = meta["regularMarketPrice"]
            if not _positive(price):
                raise ValueError("Invalid price")
            value = float(price) if mode == "direct" else 1.0 / float(price)
            return code, value, None
        except Exception as exc:
            return code, None, f"{code}: {type(exc).__name__}"

    with ThreadPoolExecutor(max_workers=4) as pool:
        for code, value, err in pool.map(load_one, RATE_TICKERS.items()):
            if value is not None:
                usd_per_unit[code] = value
            elif err:
                errors.append(err)

    if len(usd_per_unit) <= 1 and old:
        return {**old, "stale": True, "cached": True, "error": "; ".join(errors)}

    # Fill missing codes from previous cache when partial failure happens.
    if old and isinstance(old.get("usdPerUnit"), dict):
        for code, prev_val in old["usdPerUnit"].items():
            if code not in usd_per_unit and _positive(prev_val):
                usd_per_unit[code] = float(prev_val)

    result = {
        "provider": "Yahoo Finance (FX/Crypto)",
        "usdPerUnit": usd_per_unit,
        "updatedAt": now,
        "stale": bool(errors),
        "cached": False,
        "error": "; ".join(errors),
    }
    try:
        _atomic_write(cache, result)
    except OSError:
        pass
    return result


def _format_amount(value: float, code: str) -> str:
    if code in CRYPTO:
        if abs(value) < 1:
            return f"{value:.6f}".rstrip("0").rstrip(".") or "0"
        return f"{value:,.4f}".rstrip("0").rstrip(".")
    if code == "JPY":
        return f"{value:,.0f}"
    if abs(value) < 0.01 and value != 0:
        return f"{value:.6f}"
    return f"{value:,.2f}"


def convert_currency(
    amount: float,
    src: str,
    dst: str,
    rates_data: dict | None = None,
    cache_file: Path | None = None,
    request=_transport,
    now: float | None = None,
    force: bool = False,
) -> dict:
    src_code = str(src).strip().upper()
    dst_code = str(dst).strip().upper()
    if src_code not in SUPPORTED_CODES or dst_code not in SUPPORTED_CODES:
        raise ValueError(f"Unsupported currency pair: {src_code}/{dst_code}")
    amt = float(amount)
    if not math.isfinite(amt) or amt < 0:
        raise ValueError("Amount must be a finite non-negative number")

    data = rates_data if rates_data is not None else fetch_rates(cache_file, request, now, force)
    usd_map = data.get("usdPerUnit") or {}
    if src_code not in usd_map or dst_code not in usd_map:
        raise ValueError(f"Rate unavailable for {src_code}/{dst_code}")

    rate = float(usd_map[src_code]) / float(usd_map[dst_code])
    inv_rate = 1.0 / rate if rate > 0 else 0.0
    result_val = amt * rate
    return {
        "amount": amt,
        "from": src_code,
        "to": dst_code,
        "rate": rate,
        "inverseRate": inv_rate,
        "result": result_val,
        "formattedAmount": _format_amount(amt, src_code),
        "formattedResult": _format_amount(result_val, dst_code),
        "formatted": f"{_format_amount(amt, src_code)} {src_code} = {_format_amount(result_val, dst_code)} {dst_code}",
        "updatedAt": data.get("updatedAt", 0),
        "stale": bool(data.get("stale", False)),
        "error": data.get("error", ""),
    }


def _num(raw: object) -> float:
    text = str(raw or "").strip().replace(",", "").replace("$", "").replace("£", "").replace("€", "")
    if not text or text in ("--", "-", "N/A"):
        return 0.0
    try:
        val = float(text)
        return val if math.isfinite(val) else 0.0
    except ValueError:
        return 0.0


def _parse_option_expiry(symbol: str, today: date | None = None) -> dict:
    ref = today or date.today()
    expiry_date: date | None = None
    right = ""
    strike = ""

    occ = OPTION_OCC_RE.search(symbol.upper())
    if occ:
        yy, mm, dd, right, strike = occ.group(2), occ.group(3), occ.group(4), occ.group(5), occ.group(6)
        try:
            expiry_date = date(2000 + int(yy), int(mm), int(dd))
        except ValueError:
            expiry_date = None
    else:
        tokens = symbol.upper().split()
        for tok in tokens:
            if tok in ("C", "P"):
                right = tok
            elif re.fullmatch(r"\d+(?:\.\d+)?", tok) and not strike:
                strike = tok
            elif OPTION_DATE_RE.fullmatch(tok):
                for fmt in ("%d%b%y", "%Y-%m-%d", "%Y%m%d"):
                    try:
                        expiry_date = datetime.strptime(tok, fmt).date()
                        break
                    except ValueError:
                        continue

    dte = (expiry_date - ref).days if expiry_date else None
    return {
        "expiry": expiry_date.isoformat() if expiry_date else "",
        "dte": dte,
        "right": right,
        "strike": strike,
    }


def parse_ibkr_csv(csv_text: str, today: date | None = None) -> dict:
    """Parse an official IBKR Activity Statement CSV into a normalized summary."""
    headers: dict[str, list[str]] = {}
    base_currency = "GBP"
    nav_total = 0.0
    stock_positions: list[dict] = []
    option_positions: list[dict] = []
    total_realized_pnl = 0.0
    realized_option_premium = 0.0
    closed_option_trades = 0
    winning_option_trades = 0
    short_puts = 0
    short_calls = 0

    reader = csv.reader(csv_text.splitlines())
    for row in reader:
        if len(row) < 3:
            continue
        section = row[0].strip()
        kind = row[1].strip()
        if kind == "Header":
            headers[section] = [h.strip() for h in row[2:]]
            continue
        if kind != "Data":
            continue
        cols = headers.get(section)
        if not cols:
            continue
        record = {cols[i]: row[i + 2].strip() if i + 2 < len(row) else "" for i in range(len(cols))}

        if section == "Account Information":
            field = record.get("Field Name", "")
            if field == "Base Currency" and record.get("Field Value"):
                base_currency = record["Field Value"].upper()

        elif section == "Net Asset Value":
            asset_class = record.get("Asset Class", "").strip()
            if asset_class.lower().startswith("total"):
                val = _num(record.get("Current Total") or record.get("Total"))
                if val:
                    nav_total = val

        elif section == "Open Positions":
            discriminator = record.get("DataDiscriminator", "Summary")
            if discriminator and discriminator not in ("Summary", ""):
                continue
            category = record.get("Asset Category", "")
            symbol = record.get("Symbol", "")
            if not symbol:
                continue
            qty = _num(record.get("Quantity"))
            value = _num(record.get("Value"))
            cost_basis = _num(record.get("Cost Basis"))
            unrealized = _num(record.get("Unrealized P/L"))
            currency = record.get("Currency", base_currency) or base_currency
            if "option" in category.lower():
                opt_meta = _parse_option_expiry(symbol, today=today)
                if qty < 0:
                    if opt_meta["right"] == "P":
                        short_puts += int(abs(qty))
                    elif opt_meta["right"] == "C":
                        short_calls += int(abs(qty))
                option_positions.append({
                    "symbol": symbol,
                    "currency": currency,
                    "quantity": qty,
                    "value": round(value, 2),
                    "costBasis": round(cost_basis, 2),
                    "unrealizedPnl": round(unrealized, 2),
                    **opt_meta,
                })
            else:
                stock_positions.append({
                    "symbol": symbol,
                    "category": category or "Stocks",
                    "currency": currency,
                    "quantity": qty,
                    "value": round(value, 2),
                    "costBasis": round(cost_basis, 2),
                    "unrealizedPnl": round(unrealized, 2),
                })

        elif section == "Trades":
            if record.get("DataDiscriminator", "Order") != "Order":
                continue
            category = record.get("Asset Category", "")
            realized = _num(record.get("Realized P/L"))
            total_realized_pnl += realized
            if "option" in category.lower() and realized != 0.0:
                realized_option_premium += realized
                closed_option_trades += 1
                if realized > 0:
                    winning_option_trades += 1

    stock_positions.sort(key=lambda p: abs(p["value"]), reverse=True)
    option_positions.sort(key=lambda p: (p["dte"] is None, p["dte"] if p["dte"] is not None else 9999))
    win_rate = round((winning_option_trades / closed_option_trades) * 100.0, 1) if closed_option_trades else None

    if nav_total == 0.0 and (stock_positions or option_positions):
        nav_total = sum(p["value"] for p in stock_positions) + sum(p["value"] for p in option_positions)

    return {
        "baseCurrency": base_currency,
        "navTotal": round(nav_total, 2),
        "totalRealizedPnl": round(total_realized_pnl, 2),
        "realizedOptionPremium": round(realized_option_premium, 2),
        "closedOptionTrades": closed_option_trades,
        "winningOptionTrades": winning_option_trades,
        "optionWinRatePct": win_rate,
        "openShortPuts": short_puts,
        "openShortCalls": short_calls,
        "openOptionsCount": len(option_positions),
        "stockPositions": stock_positions[:20],
        "optionPositions": option_positions[:20],
        "importedAt": time.time(),
    }


def probe_ibkr_gateway(host: str = "127.0.0.1", timeout: float = 0.02) -> dict:
    for port, label in IBKR_PORTS:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        try:
            if sock.connect_ex((host, port)) == 0:
                return {"connected": True, "port": port, "label": label}
        except OSError:
            pass
        finally:
            sock.close()
    return {"connected": False, "port": None, "label": "Offline"}


def find_latest_csv(downloads_dir: Path | None = None) -> str:
    folder = downloads_dir or (Path.home() / "Downloads")
    if not folder.is_dir():
        return ""
    candidates = [p for p in folder.glob("*.csv") if p.is_file() and not p.is_symlink()]
    if not candidates:
        return ""
    candidates.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    return str(candidates[0])


def read_portfolio(portfolio_file: Path | None = None) -> dict | None:
    target = portfolio_file or default_portfolio_file()
    try:
        if not target.exists() or target.is_symlink():
            return None
        info = target.lstat()
        if not stat.S_ISREG(info.st_mode):
            return None
        return json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def dispatch(request: dict) -> dict:
    action = request.get("action", "portfolio")
    if action == "rates":
        return fetch_rates(force=bool(request.get("force", False)))
    if action == "convert":
        return convert_currency(
            request["amount"],
            request["from"],
            request["to"],
            force=bool(request.get("force", False)),
        )
    if action == "find_latest_csv":
        return {"path": find_latest_csv()}
    if action == "import_csv":
        raw_path = Path(str(request.get("path", "")).strip()).expanduser()
        if not raw_path.is_file() or raw_path.suffix.lower() != ".csv":
            raise ValueError("Choose an existing .csv IBKR Activity Statement")
        if raw_path.stat().st_size > 20 * 1024 * 1024:
            raise ValueError("CSV file exceeds 20 MB limit")
        parsed = parse_ibkr_csv(raw_path.read_text(encoding="utf-8-sig", errors="replace"))
        parsed["sourceFile"] = raw_path.name
        _atomic_write(default_portfolio_file(), parsed)
        return {"portfolio": parsed, "gateway": probe_ibkr_gateway()}
    if action == "clear_portfolio":
        default_portfolio_file().unlink(missing_ok=True)
        return {"portfolio": None, "gateway": probe_ibkr_gateway()}
    if action == "portfolio":
        return {"portfolio": read_portfolio(), "gateway": probe_ibkr_gateway()}
    raise ValueError(f"Unknown finance action: {action}")


def main() -> int:
    try:
        request = json.loads(sys.argv[1]) if len(sys.argv) > 1 else {"action": "portfolio"}
        print(json.dumps({"ok": True, "data": dispatch(request)}, allow_nan=False))
        return 0
    except (ValueError, OSError, KeyError, json.JSONDecodeError) as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
