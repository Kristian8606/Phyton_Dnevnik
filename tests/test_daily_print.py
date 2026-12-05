import os
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtGui import QGuiApplication
from PySide6.QtPrintSupport import QPrinter

from cash_ledger.daily_print import DailyPrint
from cash_ledger.ledger import Ledger
from cash_ledger.preferences import Preferences
from cash_ledger.table_print import _printer


class DailyPrintTests(unittest.TestCase):
    def test_scheduled_print_sends_only_one_document_for_the_day_across_restarts(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            settings = root / "settings.ini"
            path = root / "ledger.sqlite3"
            output = root / "printed.pdf"
            ledger = Ledger(path)
            ledger.save(datetime(2026, 12, 3).date(), {"income": "25"})
            ledger.save(datetime(2026, 12, 4).date(), {"income": "150"})
            preferences = Preferences(settings)
            job = DailyPrint(settings, preferences, lambda: path)
            printer = _printer()
            printer.setOutputFormat(QPrinter.OutputFormat.PdfFormat)
            printer.setOutputFileName(str(output))
            with patch("cash_ledger.daily_print.automatic_printer", return_value=printer) as printer_for_job:
                job.check(datetime(2026, 12, 4, 18))
                printer_for_job.assert_not_called()
                self.assertTrue(preferences.setDailyPrintTime("24:00"))
                self.assertEqual(preferences.dailyPrintTime, "")
                self.assertEqual(preferences.setDailyPrintTime("18:00"), "")
                job.check(datetime(2026, 12, 4, 17, 59))
                printer_for_job.assert_not_called()
                job.check(datetime(2026, 12, 4, 18))
                self.assertTrue(output.read_bytes().startswith(b"%PDF-"))
                self.assertIn("04.12.2026", printer.docName())
                job.check(datetime(2026, 12, 4, 18, 30))
                restarted = DailyPrint(settings, Preferences(settings), lambda: path)
                restarted.check(datetime(2026, 12, 4, 20))
                restarted.check(datetime(2026, 12, 5, 18))
                printer_for_job.assert_called_once()
