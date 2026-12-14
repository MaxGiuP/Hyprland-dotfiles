"""Deterministic market tests. No network calls or user cache writes."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "desktop_expansion"))
import markets


DAY = 86400
TODAY = 18000 * DAY


def chart(symbol="^FTSE", price=105, stamp=TODAY + 13 * 3600, days=None, closes=None, **metadata):
    return json.dumps({"chart": {"result": [{
        "meta": {
            "symbol": symbol, "instrumentType": "INDEX", "currency": "GBP",
            "longName": "FTSE 100", "exchangeTimezoneName": "Europe/London",
            "regularMarketPrice": price, "regularMarketTime": stamp,
            "chartPreviousClose": 73, **metadata,
        },
        "timestamp": days if days is not None else [TODAY - 2 * DAY, TODAY - DAY, TODAY],
        "indicators": {"quote": [{"close": closes if closes is not None else [91, 100, 104]}]},
    }]}}).encode()


class MarketQuotes(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.cache = Path(folder.name)
        self.now = TODAY + 14 * 3600

    def fetch(self, payload, **kwargs):
        return markets.fetch(["^FTSE"], self.cache, lambda url, timeout: payload, self.now, **kwargs)

    def test_current_day_is_replaced_once_and_period_start_is_ignored(self):
        item = self.fetch(chart())["quotes"][0]
        self.assertEqual(item["series"], [91, 100, 105])
        self.assertEqual(item["previousClose"], 100)
        self.assertAlmostEqual(item["changePercent"], 5)
        self.assertEqual(item["unit"], "points")
        self.assertFalse(item["stale"])

    def test_last_day_is_yesterday(self):
        item = self.fetch(chart(price=95, days=[TODAY - 2 * DAY, TODAY - DAY], closes=[91, 100]))["quotes"][0]
        self.assertEqual(item["series"], [91, 100, 95])
        self.assertAlmostEqual(item["changePercent"], -5)

    def test_date_uses_exchange_timezone(self):
        # Local midnight in Tokyo is 15:00 UTC. The last bar and the quote
        # share a trading date, even though they straddle midnight in UTC.
        item = self.fetch(chart(exchangeTimezoneName="Asia/Tokyo", stamp=TODAY + 3600,
                                days=[TODAY - DAY, TODAY - 3600], closes=[100, 104]))["quotes"][0]
        self.assertEqual(item["series"], [100, 105])
        self.assertEqual(item["previousClose"], 100)

    def test_bad_history_does_not_invent_a_daily_return(self):
        item = self.fetch(chart(closes=[0, None, 103]))["quotes"][0]
        self.assertEqual(item["series"], [105])
        self.assertIsNone(item["previousClose"])
        self.assertIsNone(item["changePercent"])

    def test_manual_refresh_and_failed_refresh(self):
        self.fetch(chart())
        self.assertEqual(self.fetch(chart(price=114))["quotes"][0]["price"], 105)
        self.assertEqual(self.fetch(chart(price=114), force=True)["quotes"][0]["price"], 114)
        stale = self.fetch(b"Bad response", force=True)
        self.assertTrue(stale["error"])
        self.assertTrue(stale["quotes"][0]["stale"])
        self.assertEqual(stale["quotes"][0]["series"][-1], 114)

    def test_partial_failure_and_stable_symbol_order(self):
        def transport(url, timeout):
            if "%5EIXIC?" in url:
                raise TimeoutError()
            return chart(symbol="^GSPC" if "%5EGSPC?" in url else "^FTSE")

        data = markets.fetch(["^GSPC", "^IXIC", "^FTSE", "^FTSE"], self.cache, transport, self.now)
        self.assertEqual([quote["symbol"] for quote in data["quotes"]], ["^GSPC", "^FTSE"])
        self.assertIn("^IXIC", data["error"])
        self.assertFalse(any(q["stale"] for q in data["quotes"]))

    def test_bounds_and_validation(self):
        for symbols in (["^FTSE"] * 9, ["../outside"]):
            calls = []
            data = markets.fetch(symbols, self.cache, lambda *args: calls.append(args), self.now)
            self.assertFalse(calls)
            self.assertEqual(data["quotes"], [])
            self.assertTrue(data["error"])
        self.assertEqual(self.fetch(chart(symbol="^OTHER"))["quotes"], [])


if __name__ == "__main__":
    unittest.main()
