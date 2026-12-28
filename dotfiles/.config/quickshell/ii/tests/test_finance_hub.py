"""Tests for finance_hub.py (FX/crypto conversion, IBKR CSV parser, gateway probe)."""
from __future__ import annotations

from datetime import date
import importlib.util
import json
from pathlib import Path
import tempfile

BASE = Path(__file__).resolve().parents[1]
MOD_PATH = BASE / "scripts/desktop_expansion/finance_hub.py"


def _load():
    spec = importlib.util.spec_from_file_location("finance_hub", MOD_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_fetch_rates_and_cross_conversion():
    m = _load()
    prices = {
        "GBPUSD=X": 1.25,
        "EURUSD=X": 1.10,
        "AUDUSD=X": 0.65,
        "CHF=X": 0.88,
        "JPY=X": 150.0,
        "CAD=X": 1.35,
        "BTC-USD": 100000.0,
        "ETH-USD": 3500.0,
        "SOL-USD": 200.0,
    }
    calls = []

    def transport(url, timeout):
        calls.append(url)
        for ticker, price in prices.items():
            if ticker in url:
                return json.dumps({"chart": {"result": [{"meta": {"regularMarketPrice": price}}]}}).encode()
        raise ValueError("Unexpected ticker: " + url)

    with tempfile.TemporaryDirectory() as d:
        cache = Path(d) / "rates.json"
        rates = m.fetch_rates(cache_file=cache, request=transport, now=1000)
        assert not rates["stale"]
        assert abs(rates["usdPerUnit"]["GBP"] - 1.25) < 1e-6
        assert abs(rates["usdPerUnit"]["JPY"] - (1.0 / 150.0)) < 1e-8
        assert len(calls) == len(prices)

        # Second call hits cache without network.
        cached = m.fetch_rates(cache_file=cache, request=transport, now=1050)
        assert cached["cached"] is True
        assert len(calls) == len(prices)

        conv = m.convert_currency(100, "GBP", "EUR", rates_data=rates)
        assert abs(conv["result"] - (100 * 1.25 / 1.10)) < 1e-4
        assert conv["formatted"].startswith("100.00 GBP =")

        btc = m.convert_currency(1, "BTC", "GBP", rates_data=rates)
        assert abs(btc["result"] - 80000.0) < 1e-3

        # Offline fallback preserves stale cache.
        def fail(url, timeout):
            raise TimeoutError("offline")

        stale = m.fetch_rates(cache_file=cache, request=fail, now=5000)
        assert stale["stale"] is True
        assert abs(stale["usdPerUnit"]["GBP"] - 1.25) < 1e-6


def test_parse_ibkr_csv_extracts_nav_options_and_win_rate():
    m = _load()
    sample = """Statement,Header,Field Name,Field Value
Account Information,Header,Field Name,Field Value
Account Information,Data,Base Currency,GBP
Net Asset Value,Header,Asset Class,Prior Total,Current Total
Net Asset Value,Data,Total,18000.00,19250.50
Open Positions,Header,DataDiscriminator,Asset Category,Currency,Symbol,Quantity,Value,Cost Basis,Unrealized P/L
Open Positions,Data,Summary,Stocks,USD,QQQ,10,5100.00,4800.00,300.00
Open Positions,Data,Summary,Equity and Index Options,USD,XND 15JAN27 21000 P,-1,-240.00,-420.00,180.00
Open Positions,Data,Summary,Equity and Index Options,USD,QQQ 22JAN27 530 C,-2,-110.00,-90.00,-20.00
Trades,Header,DataDiscriminator,Asset Category,Currency,Symbol,Quantity,Realized P/L
Trades,Data,Order,Equity and Index Options,USD,XND 18DEC26 20500 P,1,320.00
Trades,Data,Order,Equity and Index Options,USD,XND 11DEC26 20800 P,1,180.00
Trades,Data,Order,Equity and Index Options,USD,QQQ 04DEC26 515 C,1,-100.00
Trades,Data,Order,Stocks,USD,AAPL,5,250.00
"""
    parsed = m.parse_ibkr_csv(sample, today=date(2027, 1, 1))
    assert parsed["baseCurrency"] == "GBP"
    assert parsed["navTotal"] == 19250.50
    assert parsed["openShortPuts"] == 1
    assert parsed["openShortCalls"] == 2
    assert parsed["closedOptionTrades"] == 3
    assert parsed["winningOptionTrades"] == 2
    assert parsed["realizedOptionPremium"] == 400.0
    assert parsed["totalRealizedPnl"] == 650.0
    assert parsed["optionWinRatePct"] == 66.7
    assert parsed["optionPositions"][0]["dte"] == 14
    assert parsed["stockPositions"][0]["symbol"] == "QQQ"


def test_probe_ibkr_gateway_closed_port():
    m = _load()
    res = m.probe_ibkr_gateway(host="127.0.0.1", timeout=0.01)
    assert isinstance(res["connected"], bool)
    assert "label" in res
