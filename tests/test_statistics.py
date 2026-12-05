from contextlib import closing
from datetime import date
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest

from cash_ledger.ledger import Ledger


class StatisticsTests(unittest.TestCase):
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

            before, incomplete = ledger.monthly_sales(2026)
            self.assertIsNone(incomplete)
            self.assertEqual(before[10], {
                "gold": (4000, 800), "newGold": (6000, 700), "silver": (1000, 2500),
                "newSilver": (1200, 1600), "other": (1800, 0),
            })
            self.assertEqual(before[11], {"other": (2300, 0)})

            operation_id = ledger.day(sold_on).operation_ids[0]["contracts"]
            original = ledger.read_operation(sold_on, "contracts", operation_id)
            original_cash = ledger.day(later).summary["cash"]
            ledger.edit(sold_on, "contracts", operation_id,
                        {"marker": "1", "contract": "100", "interest": "0", "principal": "0", "gold": "5"}, original)
            corrected, _ = ledger.monthly_sales(2026)
            self.assertEqual(corrected[10]["gold"], (0, 300))
            self.assertEqual(corrected[11], before[11])
            self.assertEqual(ledger.day(later).summary["cash"], original_cash - 14000)

            archive = ledger.close_revision(ledger.revision_snapshot(later))
            self.assertEqual(ledger.day(sold_on).rows, [])
            self.assertEqual(ledger.monthly_sales(2026), (corrected, None))
            self.assertEqual(Ledger(archive).monthly_sales(2026), (corrected, None))

            ledger.save(later, {"marker": "1", "contract": "230", "interest": "10", "principal": "40"})
            self.assertEqual(ledger.monthly_sales(2026)[0][11]["other"], (3300, 0))
            self.assertEqual(ledger.close_revision(ledger.revision_snapshot(later)), archive)
            self.assertEqual(Ledger(archive).monthly_sales(2026)[0][11]["other"], (3300, 0))

    def test_legacy_revisions_are_marked_incomplete_and_new_data_survives_restore(self):
        day = date(2026, 10, 30)
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            original_path = root / "legacy.sqlite3"
            original = Ledger(original_path)
            original.save(day, {"income": "200"})
            original.close_revision(original.revision_snapshot(day))
            with closing(sqlite3.connect(original_path)) as db, db:
                db.execute("DROP TABLE revision_monthly_sales")
                db.execute("PRAGMA user_version = 2")
            ledger = Ledger(root / "dnevnik.sqlite3", archive_directory=root / "archives")
            ledger.restore(original_path)
            self.assertEqual(ledger.monthly_sales(2026)[1], "2026-10")
            self.assertEqual(Ledger(original_path).monthly_sales(2026)[1], "2026-10")
            ledger.save(day, {"marker": "1", "contract": "202", "interest": "11", "principal": "50"})
            archive = ledger.close_revision(ledger.revision_snapshot(day))
            ledger.save(day, {"marker": "1", "contract": "205", "interest": "8", "principal": "20"})
            ledger.restore(archive)
            months, incomplete = ledger.monthly_sales(2026)
            self.assertEqual(incomplete, "2026-10")
            self.assertEqual(months[9], {"other": (1100, 0)})


if __name__ == "__main__":
    unittest.main()
