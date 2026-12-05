"""Send the day's saved operations to the printer once after the chosen time."""

from datetime import datetime, timedelta
from hashlib import sha256
from os.path import normcase
from pathlib import Path
import sqlite3

from PySide6.QtCore import QLockFile, QSettings

from .desktop import operation_print_data
from .i18n import localized
from .ledger import Ledger, ValidationError
from .table_print import _print_table, automatic_printer


class DailyPrint:
    def __init__(self, settings: Path, preferences, database_for_session):
        self._settings = QSettings(str(settings), QSettings.Format.IniFormat)
        self._lock = QLockFile(str(settings.with_suffix(".daily-print.lock")))
        self._lock.setStaleLockTime(0)
        self._preferences = preferences
        self._database_for_session = database_for_session
        self._last_check = None
        self._completed_day = None

    def check(self, now: datetime):
        scheduled = self._preferences.dailyPrintTime
        minute = now.strftime("%H:%M")
        check = (now.date(), minute, scheduled)
        if not scheduled or minute < scheduled or check == self._last_check:
            return
        self._last_check = check
        # A midnight print closes the day that just ended.
        day = now.date() - timedelta(days=1) if scheduled == "00:00" else now.date()
        if self._completed_day == day:
            return
        if not self._lock.tryLock(0):
            return
        try:
            self._settings.sync()
            database = self._database_for_session().resolve()
            if not database.is_file():
                return
            identifier = sha256(normcase(str(database)).encode()).hexdigest()
            key = f"printing/lastDay/{identifier}"
            if self._settings.value(key, "", type=str) >= day.isoformat():
                self._completed_day = day
                return
            data = operation_print_data(Ledger(database), day, day)
            if data is None:
                return
            printer = automatic_printer()
            printer.setDocName(localized("Дневник · {date}").format(date=day.strftime("%d.%m.%Y")))

            # Claim the day before sending to avoid duplicate jobs after a restart.
            self._settings.setValue(key, day.isoformat())
            self._settings.sync()
            if self._settings.status() != QSettings.Status.NoError:
                self._settings.remove(key)
                raise OSError(localized("Настройката не можа да се запази."))
            self._completed_day = day
            _print_table(printer, *data)
            self._preferences.report_daily_print(
                localized("Автоматичният печат е изпратен за {date}.").format(date=day.strftime("%d.%m.%Y")))
        except (OSError, sqlite3.Error, ValidationError) as error:
            self._preferences.report_daily_print(localized("Автоматичният печат не успя.") + " " + str(error))
        finally:
            self._lock.unlock()
