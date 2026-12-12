from contextlib import closing
from datetime import date
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest

from cash_ledger.ledger import Ledger


class StatisticsTests(unittest.TestCase):
    def test_revision_statistics_keep_each_closing_date_and_forecast_the_open_period(self):
        june_close = date(2026, 6, 22)
        july_close = date(2026, 7, 26)
        august_close = date(2026, 8, 24)
        today = date(2026, 9, 3)
        with TemporaryDirectory() as temporary:
            ledger = Ledger(Path(temporary) / "dnevnik.sqlite3")
            ledger.save(date(2026, 6, 1), {"contract": "1", "interest": "600", "principal": "1000"})
            ledger.close_revision(ledger.revision_snapshot(june_close))
            ledger.save(june_close, {"marker": "1", "contract": "2", "interest": "100", "principal": "500", "gold": "5"})
            ledger.save(july_close, {"contract": "3", "interest": "230", "principal": "100"})
            ledger.close_revision(ledger.revision_snapshot(july_close))
            ledger.save(july_close, {"marker": "1", "contract": "4", "interest": "290", "principal": "100"})
            ledger.close_revision(ledger.revision_snapshot(august_close))
            ledger.save(today, {"contract": "5", "interest": "100", "principal": "200"})

            result = ledger.revision_statistics(2026, today)
            self.assertEqual([period.end for period in result.periods], [june_close, july_close, august_close, today])
            self.assertEqual([period.profit for period in result.periods], [60000, 33000, 29000, 10000])
            self.assertEqual([period.days for period in result.periods], [22, 34, 29, 10])
            self.assertEqual(result.periods[1].sales, {"gold": (10000, 500)})
            self.assertTrue(result.periods[-1].active)
            self.assertEqual(result.forecast.end, date(2026, 9, 24))
            self.assertEqual(result.forecast.profit, 31000)

            archive = ledger.close_revision(ledger.revision_snapshot(today))
            copied = Ledger(archive).revision_statistics(2026, today)
            self.assertEqual(copied, result)
            closed = ledger.revision_statistics(2026, today)
            self.assertEqual([period.profit for period in closed.periods], [60000, 33000, 29000, 10000, 0])
            self.assertEqual(closed.periods[0].start, date(2026, 6, 1))
            self.assertIsNone(closed.forecast)

            ledger.save(today, {"contract": "6", "interest": "12", "principal": "10"})
            ledger.close_revision(ledger.revision_snapshot(today))
            same_day = ledger.revision_statistics(2026, today).periods[-3:]
            self.assertEqual([(period.end, period.profit) for period in same_day],
                             [(today, 10000), (today, 1200), (today, 0)])
            archived_active = Ledger(archive).revision_statistics(2026, today).periods[-1]
            self.assertEqual((archived_active.end, archived_active.profit, archived_active.active), (today, 1200, True))

    def test_forecast_uses_the_previous_closing_day_at_month_and_year_boundaries(self):
        examples = (
            (date(2026, 1, 31), date(2026, 2, 1), "1", date(2026, 2, 28), 2800),
            (date(2028, 1, 31), date(2028, 2, 1), "1", date(2028, 2, 29), 2900),
            (date(2026, 12, 24), date(2027, 1, 1), "8", date(2027, 1, 24), 3100),
        )
        for last_close, today, interest, expected_end, expected_profit in examples:
            with self.subTest(last_close=last_close), TemporaryDirectory() as temporary:
                ledger = Ledger(Path(temporary) / "dnevnik.sqlite3")
                ledger.save(last_close, {"contract": "1", "interest": "1", "principal": "10"})
                ledger.close_revision(ledger.revision_snapshot(last_close))
                ledger.save(today, {"contract": "2", "interest": interest, "principal": "10"})

                forecast = ledger.revision_statistics(today.year, today).forecast
                self.assertIsNotNone(forecast)
                self.assertEqual((forecast.end, forecast.profit), (expected_end, expected_profit))
                self.assertIsNone(ledger.revision_statistics(today.year, expected_end).forecast)

    def test_correcting_only_interest_removes_it_from_profit_and_keeps_principal_in_cash(self):
        sold_on = date(2026, 11, 29)
        corrected_on = date(2026, 12, 3)
        with TemporaryDirectory() as temporary:
            ledger = Ledger(Path(temporary) / "dnevnik.sqlite3")
            marked_sale = {"marker": "1", "contract": "11", "interest": "40", "principal": "100", "gold": "5"}
            ledger.save(sold_on, marked_sale)
            ledger.save(sold_on, {"contract": "12", "interest": "25", "principal": "0", "income": "70"})
            ledger.save(corrected_on, {"contract": "13", "interest": "10", "principal": "50"})
            self.assertEqual(ledger.day(sold_on).summary["profit"], 6500)
            self.assertEqual(ledger.day(sold_on).summary["interest"], 2500)
            self.assertEqual(ledger.day(corrected_on).carried_cash, 23500)
            self.assertEqual(ledger.yearly_statistics(2026).profit[10:12], [6500, 1000])

            sale_id = ledger.day(sold_on).operation_ids[0]["contracts"]
            original = ledger.read_operation(sold_on, "contracts", sale_id)
            ledger.edit(sold_on, "contracts", sale_id, {**marked_sale, "interest": "0"}, original)
            self.assertEqual(ledger.day(sold_on).summary["profit"], 2500)
            self.assertEqual(ledger.day(corrected_on).carried_cash, 19500)
            self.assertEqual(ledger.read_operation(sold_on, "contracts", sale_id)["principal"].value, 10000)
            stats = ledger.yearly_statistics(2026)
            self.assertEqual(stats.profit[10:12], [2500, 1000])
            self.assertEqual(stats.sales[10]["gold"], (0, 500))
            archive = ledger.close_revision(ledger.revision_snapshot(corrected_on))
            self.assertEqual(Ledger(archive).yearly_statistics(2026), stats)

    def test_monthly_sales_use_interest_and_preserve_totals_across_revisions(self):
        sold_on = date(2026, 11, 29)
        later = date(2026, 12, 3)
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            ledger = Ledger(root / "dnevnik.sqlite3", archive_directory=root / "archives")
            for number, (kind, interest, principal, weight) in enumerate((
                ("gold", "40", "100", "5"), ("newGold", "60", "120", "7"),
                ("silver", "10", "15", "25"), ("newSilver", "12", "20", "16"),
                (None, "18", "50", None), ("gold", "0", "90", "3"),
            ), start=100):
                fields = {"marker": "1", "contract": str(number), "interest": interest, "principal": principal}
                if kind:
                    fields[kind] = weight
                ledger.save(sold_on, fields)
            ledger.save(sold_on, {"contract": "195", "interest": "7", "principal": "100"})
            ledger.save(later, {"income": "500"})
            ledger.save(later, {"marker": "1", "contract": "220", "interest": "23", "principal": "45"})

            before = ledger.yearly_statistics(2026)
            self.assertIsNone(before.incomplete_sales_through)
            self.assertEqual(before.sales[10], {
                "gold": (4000, 800), "newGold": (6000, 700), "silver": (1000, 2500),
                "newSilver": (1200, 1600), "other": (1800, 0),
            })
            self.assertEqual(before.sales[11], {"other": (2300, 0)})

            operation_id = ledger.day(sold_on).operation_ids[0]["contracts"]
            original = ledger.read_operation(sold_on, "contracts", operation_id)
            original_cash = ledger.day(later).summary["cash"]
            ledger.edit(sold_on, "contracts", operation_id,
                        {"marker": "1", "contract": "100", "interest": "0", "principal": "0", "gold": "5"}, original)
            corrected = ledger.yearly_statistics(2026)
            self.assertEqual(corrected.sales[10]["gold"], (0, 300))
            self.assertEqual(corrected.sales[11], before.sales[11])
            self.assertEqual(ledger.day(later).summary["cash"], original_cash - 14000)

            archive = ledger.close_revision(ledger.revision_snapshot(later))
            self.assertEqual(ledger.day(sold_on).rows, [])
            self.assertEqual(ledger.yearly_statistics(2026), corrected)
            self.assertEqual(Ledger(archive).yearly_statistics(2026), corrected)

            ledger.save(later, {"marker": "1", "contract": "230", "interest": "10", "principal": "40"})
            self.assertEqual(ledger.yearly_statistics(2026).sales[11]["other"], (3300, 0))
            self.assertEqual(ledger.close_revision(ledger.revision_snapshot(later)), archive)
            self.assertEqual(Ledger(archive).yearly_statistics(2026).sales[11]["other"], (3300, 0))

    def test_legacy_revisions_are_marked_incomplete_and_new_data_survives_restore(self):
        day = date(2026, 10, 30)
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            original_path = root / "legacy.sqlite3"
            original = Ledger(original_path)
            original.save(day, {"income": "200"})
            original.close_revision(original.revision_snapshot(day))
            with closing(sqlite3.connect(original_path)) as db, db:
                db.execute("DROP TABLE daily_workers")
                db.execute("DROP TABLE revision_starts")
                db.execute("DROP TABLE revision_monthly_profit")
                db.execute("DROP TABLE revision_monthly_sales")
                db.execute("PRAGMA user_version = 2")
            ledger = Ledger(root / "dnevnik.sqlite3", archive_directory=root / "archives")
            ledger.restore(original_path)
            self.assertEqual(ledger.yearly_statistics(2026).incomplete_sales_through, "2026-10")
            self.assertEqual(Ledger(original_path).yearly_statistics(2026).incomplete_profit_through, "2026-10")
            ledger.save(day, {"marker": "1", "contract": "202", "interest": "11", "principal": "50"})
            archive = ledger.close_revision(ledger.revision_snapshot(day))
            ledger.save(day, {"marker": "1", "contract": "205", "interest": "8", "principal": "20"})
            ledger.restore(archive)
            statistics = ledger.yearly_statistics(2026)
            self.assertEqual(statistics.incomplete_sales_through, "2026-10")
            self.assertEqual(statistics.incomplete_profit_through, "2026-10")
            self.assertEqual(statistics.sales[9], {"other": (1100, 0)})
            self.assertEqual(statistics.profit[9], 1100)

    def test_version_three_archive_keeps_sales_detail_and_flags_missing_total_profit(self):
        day = date(2026, 8, 24)
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            legacy = Ledger(root / "legacy.sqlite3")
            legacy.save(day, {"marker": "1", "contract": "11", "interest": "40", "principal": "100", "gold": "5"})
            legacy.close_revision(legacy.revision_snapshot(day))
            with closing(sqlite3.connect(legacy.path)) as db, db:
                db.execute("DROP TABLE daily_workers")
                db.execute("DROP TABLE revision_starts")
                db.execute("DROP TABLE revision_monthly_profit")
                db.execute("PRAGMA user_version = 3")

            ledger = Ledger(root / "dnevnik.sqlite3")
            ledger.restore(legacy.path)
            statistics = ledger.yearly_statistics(2026)
            self.assertIsNone(statistics.incomplete_sales_through)
            self.assertEqual(statistics.incomplete_profit_through, "2026-08")
            self.assertEqual(statistics.sales[7], {"gold": (4000, 500)})
            archived = ledger.revision_statistics(2026, day).periods[0]
            self.assertEqual(archived.profit, 4000)
            self.assertIsNone(archived.days)
            self.assertEqual(archived.sales, {"gold": (4000, 500)})


if __name__ == "__main__":
    unittest.main()
