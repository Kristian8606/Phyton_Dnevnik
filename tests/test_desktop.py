import os
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_BACKEND", "software")

from datetime import date, datetime, timedelta
from math import ceil
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtCore import QObject, QPointF, Qt, qInstallMessageHandler
from PySide6.QtPrintSupport import QPrinter
from PySide6.QtQuick import QQuickItem, QQuickWindow
from PySide6.QtGui import QFont, QFontMetricsF, QGuiApplication
from PySide6.QtTest import QTest

from cash_ledger.desktop import make_window
from cash_ledger.demo import prepare_demo
from cash_ledger.ledger import Ledger
from cash_ledger.preferences import Preferences
from cash_ledger.session import DesktopSession
from cash_ledger.snapshots import AUTOMATIC_ARCHIVE_NAME, backup_before_update
from cash_ledger.table_print import _print_table, _printer


def visual_item(root: QQuickItem, name: str) -> QQuickItem | None:
    if root.objectName() == name:
        return root
    return next((found for item in root.childItems() if (found := visual_item(item, name))), None)


class DesktopTests(unittest.TestCase):
    def test_past_entry_uses_a_separate_window_without_reusing_todays_draft(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        past = today - timedelta(days=2)
        other = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "ledger.sqlite3"
            ledger = Ledger(path)
            ledger.save(past, {"income": "25"})
            ledger.save(other, {"income": "10"})
            engine, controller = make_window(path, session_enabled=True, active_username="Ани")
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                app.processEvents()

                def click(name, target=window):
                    item = visual_item(target.contentItem(), name)
                    self.assertIsNotNone(item, name)
                    self.assertTrue(item.isVisible(), name)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(target, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    QTest.qWait(30)

                income = visual_item(root, "entry_income")
                save = visual_item(root, "saveOperationButton")
                self.assertEqual(controller.goTo(past.isoformat()), "")
                self.assertEqual(save.property("text"), "Запиши за днес")
                income.setProperty("text", "100")
                income.forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                self.assertEqual(controller.dateIso, today.isoformat())
                self.assertEqual(ledger.day(today).rows[0]["income"].value, 10000)
                self.assertEqual(ledger.day(past).summary["cash"], 2500)

                income.setProperty("text", "55 Незавършен запис за днес")
                self.assertEqual(controller.goTo(past.isoformat()), "")
                click("beginPastEntry")
                past_window = window.findChild(QQuickWindow, "pastEntryWindow")
                self.assertIsNotNone(past_window)
                self.assertTrue(past_window.isVisible())
                self.assertEqual(past_window.property("targetDate"), controller.dateText)
                self.assertEqual(income.property("text"), "55 Незавършен запис за днес")
                self.assertEqual(save.property("text"), "Запиши за днес")
                past_income = visual_item(past_window.contentItem(), "pastEntry_income")
                self.assertEqual(past_income.property("text"), "")
                past_income.setProperty("text", "35 Пропуснат приход")
                past_income.forceActiveFocus()
                QTest.keyClick(past_window, Qt.Key.Key_Return)
                QTest.qWait(30)
                self.assertTrue(past_window.isVisible())
                self.assertEqual(ledger.day(past).summary["cash"], 2500)

                self.assertEqual(controller.goTo(other.isoformat()), "")
                self.assertFalse(past_window.isVisible())
                self.assertEqual(save.property("text"), "Запиши за днес")
                self.assertEqual(income.property("text"), "55 Незавършен запис за днес")
                click("beginPastEntry")
                self.assertEqual(past_income.property("text"), "")
                click("cancelPastEntry", past_window)

                self.assertEqual(controller.goTo(past.isoformat()), "")
                click("beginPastEntry")
                self.assertEqual(past_income.property("text"), "35 Пропуснат приход")
                self.assertEqual(visual_item(past_window.contentItem(), "savePastEntry").property("text"),
                                 f"Запиши за {past:%d.%m}")
                click("savePastEntry", past_window)
                self.assertFalse(past_window.isVisible())
                self.assertEqual(controller.dateIso, past.isoformat())
                self.assertEqual(save.property("text"), "Запиши за днес")
                self.assertEqual(income.property("text"), "55 Незавършен запис за днес")
                self.assertEqual(ledger.day(past).summary["cash"], 6000)
                self.assertEqual(ledger.day(past).rows[1]["income"].note, "Пропуснат приход")
                self.assertEqual(ledger.day(today).carried_cash, 7000)
                self.assertEqual(ledger.workers_between(past, today), {today.isoformat(): ["Ани"]})
                self.assertEqual(Ledger(ledger.automatic_archive_path()).day(past).summary["cash"], 6000)

                self.assertEqual(controller.goTo(other.isoformat()), "")
                self.assertFalse(controller.savePastDraft(past.isoformat(), {"income": "1"})["ok"])
                self.assertEqual(controller.goTo(past.isoformat()), "")
                ledger.close_revision(ledger.revision_snapshot(other))
                denied = controller.savePastDraft(past.isoformat(), {"income": "1"})
                self.assertFalse(denied["ok"])
                self.assertIn("приключен период", denied["message"])
                self.assertFalse(ledger.day(past).rows)
            finally:
                window.close()

    def test_midnight_signs_out_and_restores_pending_work_only_for_the_same_user(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        before_midnight = datetime(2026, 12, 4, 23, 59)
        now = before_midnight

        class LocalClock(datetime):
            @classmethod
            def now(cls):
                return now

        class LocalDate(date):
            @classmethod
            def today(cls):
                return now.date()

        with TemporaryDirectory() as temporary, patch("cash_ledger.session.datetime", LocalClock), \
                patch("cash_ledger.desktop.date", LocalDate):
            root = Path(temporary)
            path = root / "ledger.sqlite3"
            ledger = Ledger(path)
            ledger.save(now.date(), {"income": "25", "cost": "10 Стара бележка"})
            session = DesktopSession(root, lambda: path)
            self.assertTrue(session.start())
            session.beginRegistration("administrator")
            self.assertEqual(session.submit("Ани", "demo-admin-password", "4826"), "")
            gate = session._access_engine.rootObjects()[0]

            try:
                journal = session._work_engine.rootObjects()[0]
                contents = journal.contentItem()
                app.processEvents()
                self.assertIsNone(journal.findChild(QObject, "dailyPrintMenuItem"))
                tabs = journal.findChild(QObject, "navigationTabs")
                tabs.setProperty("currentIndex", 2)
                QTest.qWait(30)
                manual = visual_item(contents, "manualPrintCard")
                automatic = visual_item(contents, "dailyPrintCard")
                self.assertTrue(manual.isVisible() and automatic.isVisible())
                self.assertGreater(automatic.mapToScene(QPointF()).y(),
                                   manual.mapToScene(QPointF(0, manual.height())).y())
                self.assertFalse(journal.findChild(QObject, "dailyPrintEnabled").property("checked"))
                journal.findChild(QObject, "dailyPrintEnabled").setProperty("checked", True)
                journal.findChild(QObject, "dailyPrintTime").setProperty("text", "00:00")
                journal.findChild(QObject, "saveDailyPrintSchedule").clicked.emit()
                QTest.qWait(30)
                self.assertEqual(session._preferences.dailyPrintTime, "00:00")
                self.assertTrue(automatic.isVisible())
                tabs.setProperty("currentIndex", 0)
                visual_item(contents, "entry_income").setProperty("text", "12 Незавършен запис")
                operation_id = ledger.day(now.date()).operation_ids[0]["cash_movements"]
                journal.openOperation("cash_movements", str(operation_id), "cost")
                QTest.qWait(30)
                visual_item(contents, "edit_cost").setProperty("text", "10 Нова бележка")

                output = root / "midnight.pdf"
                printer = _printer()
                printer.setOutputFormat(QPrinter.OutputFormat.PdfFormat)
                printer.setOutputFileName(str(output))
                with patch("cash_ledger.daily_print.automatic_printer", return_value=printer):
                    now += timedelta(minutes=1)
                    QTest.qWait(1200)
                self.assertIsNone(session._work_engine)
                self.assertTrue(gate.isVisible())
                self.assertTrue(output.read_bytes().startswith(b"%PDF-"))
                self.assertIn("04.12.2026", printer.docName())
                self.assertEqual(ledger.day(before_midnight.date()).rows[0]["cost"].note, "Стара бележка")
                self.assertFalse(ledger.day(now.date()).rows)

                session.beginRegistration("user")
                self.assertEqual(session.submit("Борис", "demo-user-password", "0000"), "")
                self.assertEqual(session.submit("Борис", "demo-user-password", ""), "")
                other = session._work_engine.rootObjects()[0]
                app.processEvents()
                self.assertEqual(visual_item(other.contentItem(), "entry_income").property("text"), "")
                session.sign_out()
                self.assertEqual(session.submit("АНИ", "demo-admin-password", ""), "")
                journal = session._work_engine.rootObjects()[0]
                QTest.qWait(50)
                self.assertEqual(journal.property("controller").dateIso, now.date().isoformat())
                self.assertEqual(visual_item(journal.contentItem(), "entry_income").property("text"),
                                 "12 Незавършен запис")
                editor = visual_item(journal.contentItem(), "edit_cost")
                self.assertEqual(editor.property("text"), "10 Нова бележка")
                editor.forceActiveFocus()
                QTest.keyClick(journal, Qt.Key.Key_Return)
                self.assertEqual(ledger.day(before_midnight.date()).rows[0]["cost"].note, "Стара бележка")
                password = journal.findChild(QObject, "pastEditAdministratorPassword")
                self.assertTrue(password.property("visible"))
                password.setProperty("text", "demo-admin-password")
                QTest.keyClick(journal, Qt.Key.Key_Return)
                self.assertEqual(ledger.day(before_midnight.date()).rows[0]["cost"].note, "Нова бележка")
            finally:
                session.sign_out()
                gate.close()
                app.processEvents()

    def test_monthly_daily_average_uses_calendar_days_and_elapsed_days_in_the_current_month(self):
        app = QGuiApplication.instance() or QGuiApplication([])

        class LocalDate(date):
            @classmethod
            def today(cls):
                return cls(2028, 3, 3)

        with TemporaryDirectory() as temporary, patch("cash_ledger.desktop.date", LocalDate):
            path = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(path)
            ledger.save(date(2028, 1, 1), {"contract": "11", "interest": "155", "principal": "100"})
            ledger.save(date(2028, 2, 29), {"marker": "1", "contract": "12", "interest": "290", "principal": "0"})
            ledger.save(date(2028, 3, 1), {"contract": "13", "interest": "20", "principal": "100"})
            engine, controller = make_window(path, visible=False)
            try:
                report = controller.salesStatistics(2028)
                months = report["months"]
                self.assertEqual([month["profit"]["dailyAverage"] for month in months[:3]], [500, 1000, 667])
                self.assertTrue(months[3]["future"])
            finally:
                engine.rootObjects()[0].close()

    def test_statistics_shows_old_and_new_metal_weights_to_the_right_of_profit(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(path)
            ledger.save(today, {"marker": "1", "contract": "11", "interest": "40", "principal": "100", "gold": "5"})
            ledger.save(today, {"marker": "1", "contract": "13", "interest": "12", "principal": "50", "newGold": "2"})
            ledger.save(today, {"marker": "1", "contract": "14", "interest": "8", "principal": "20", "newSilver": "3,5"})
            ledger.save(today, {"marker": "1", "contract": "16", "interest": "0", "principal": "25", "silver": "1,25"})
            ledger.save(today, {"marker": "1", "contract": "12", "interest": "18", "principal": "90"})
            ledger.save(today, {"contract": "15", "interest": "15", "principal": "50", "income": "200"})
            prior_year_end = date(today.year - 1, 12, 30)
            ledger.save(prior_year_end, {"contract": "17", "interest": "30", "principal": "50"})
            ledger.close_revision(ledger.revision_snapshot(prior_year_end))
            engine, controller = make_window(path)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                app.processEvents()
                tab = visual_item(root, "statisticsTab")
                point = tab.mapToScene(QPointF(tab.width() / 2, tab.height() / 2))
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point.toPoint())
                app.processEvents()
                self.assertTrue(visual_item(root, "statisticsScreen").isVisible())
                overview = visual_item(root, "statisticsOverview")
                gold = visual_item(root, "statisticsGold")
                silver = visual_item(root, "statisticsSilver")
                electronics = visual_item(root, "statisticsElectronics")
                self.assertTrue(all(chart.isVisible() for chart in (overview, gold, silver, electronics)))
                month = controller.salesStatistics(today.year)["months"][today.month - 1]
                self.assertEqual(month["profit"]["total"], 9300)
                self.assertEqual(month["profit"]["other"], 1800)
                self.assertEqual(month["weight"]["totalGold"], 700)
                self.assertEqual(month["weight"]["totalSilver"], 475)
                self.assertIsNone(visual_item(root, "statisticsMeasure"))
                for chart, keys, amounts in (
                    (gold, ("gold", "newGold"), [4000, 1200, 500, 200]),
                    (silver, ("silver", "newSilver"), [0, 800, 125, 350]),
                ):
                    bar_names = (*keys, *("weight_" + key for key in keys))
                    bars = [visual_item(chart, "statisticsBar_0_" + name) for name in bar_names]
                    self.assertTrue(all(bar is not None for bar in bars), bar_names)
                    self.assertEqual([bar.property("amount") for bar in bars], amounts)
                    positions = [bar.mapToScene(QPointF()).x() for bar in bars]
                    self.assertEqual(positions, sorted(set(positions)))
                    self.assertTrue(all(bar.isVisible() for bar in bars[2:]))
                    self.assertTrue(chart.property("hasSecondaryScale"))
                self.assertFalse(overview.property("hasSecondaryScale"))
                self.assertEqual(overview.property("series").toVariant()[1]["key"], "dailyAverage")
                self.assertEqual(overview.property("secondaryUnit"), "€/ден")
                self.assertFalse(electronics.property("hasSecondaryScale"))
                total_bar = visual_item(overview, "statisticsBar_0_total")
                average_track = visual_item(overview, "statisticsDailyAverageTrack")
                self.assertIsNotNone(average_track)
                self.assertIsNone(visual_item(overview, "statisticsBar_0_dailyAverage"))
                self.assertTrue(visual_item(average_track, "statisticsAveragePoint_0").isVisible())
                self.assertLess(average_track.property("maximum"), total_bar.property("maximum"))
                average = controller.periodStatistics(today.year)["periods"][0]["profit"]["dailyAverage"]
                label = visual_item(average_track, "statisticsAverageValue_0")
                self.assertIsNotNone(label)
                self.assertEqual(label.property("text"), f"{average // 100},{average % 100:02d} €")
                self.assertEqual(visual_item(overview, "statisticsDailyAverageUnit").property("text"), "€/ден")
                self.assertEqual(visual_item(overview, "statisticsPeriodProfit_0").property("text"), "93 €")
                for chart in (gold, silver, electronics):
                    self.assertIsNone(visual_item(chart, "statisticsPeriodProfit_0"))

                tabs = window.findChild(QObject, "navigationTabs")
                tabs.setProperty("currentIndex", 0)
                statistics = visual_item(root, "statisticsScreen")
                statistics.setProperty("selectedYear", today.year - 1)
                tabs.setProperty("currentIndex", 3)
                self.assertEqual(visual_item(root, "statisticsYear").property("displayText"), str(today.year - 1))
            finally:
                window.close()

    def test_two_day_statistics_keep_small_positive_values_visible_at_the_minimum_window_size(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        yesterday = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(path)
            ledger.save(yesterday, {"marker": "1", "contract": "11", "interest": "800",
                                     "principal": "100", "gold": "5"})
            ledger.save(today, {"marker": "1", "contract": "12", "interest": "0,30",
                                "principal": "20", "newGold": "1"})
            ledger.save(today, {"marker": "1", "contract": "13", "interest": "0",
                                "principal": "100", "silver": "9"})
            ledger.save(today, {"marker": "1", "contract": "14", "interest": "18", "principal": "50"})
            engine, controller = make_window(path)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(760, 520)
                window.findChild(QObject, "navigationTabs").setProperty("currentIndex", 3)
                app.processEvents()
                gold = visual_item(root, "statisticsGold")
                new_gold = visual_item(gold, "statisticsBar_0_newGold")
                self.assertEqual(new_gold.property("amount"), 30)
                self.assertLess(new_gold.height(), 1)
                marker = visual_item(new_gold, "statisticsSmallBarMarker")
                self.assertIsNotNone(marker)
                self.assertTrue(marker.isVisible())
                self.assertGreaterEqual(marker.height(), 2)

                silver = visual_item(root, "statisticsSilver")
                self.assertFalse(visual_item(silver, "statisticsBar_0_silver").isVisible())
                self.assertTrue(visual_item(silver, "statisticsBar_0_weight_silver").isVisible())
                electronics = visual_item(root, "statisticsElectronics")
                self.assertEqual(visual_item(electronics, "statisticsBar_0_other").property("amount"), 1800)
                scroll_bar = visual_item(root, "statisticsScrollBar")
                self.assertTrue(scroll_bar.property("contentItem").opacity() > 0)
                scroll_bar.setProperty("position", 1 - scroll_bar.property("size"))
                app.processEvents()
                self.assertLessEqual(electronics.mapToScene(QPointF(0, electronics.height())).y(), window.height())
            finally:
                window.close()

    def test_metal_grams_use_one_scale_and_stay_below_the_larger_amount_per_period(self):
        app = QGuiApplication.instance() or QGuiApplication([])

        class LocalDate(date):
            @classmethod
            def today(cls):
                return cls(2026, 2, 10)

        closed = date(2026, 1, 25)
        today = LocalDate.today()
        with TemporaryDirectory() as temporary, patch("cash_ledger.desktop.date", LocalDate):
            database = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(database)
            ledger.save(closed, {"marker": "1", "contract": "11", "interest": "100",
                                 "principal": "100", "gold": "2"})
            ledger.close_revision(ledger.revision_snapshot(closed))
            ledger.save(today, {"marker": "1", "contract": "12", "interest": "20",
                                "principal": "100", "newGold": "3"})
            ledger.save(today, {"marker": "1", "contract": "13", "interest": "0",
                                "principal": "100", "silver": "10"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(1400, 735)
                window.findChild(QObject, "navigationTabs").setProperty("currentIndex", 3)
                app.processEvents()
                gold = visual_item(root, "statisticsGold")
                old_amount = visual_item(gold, "statisticsBar_0_gold")
                new_amount = visual_item(gold, "statisticsBar_1_newGold")
                first_weight = visual_item(gold, "statisticsBar_0_weight_gold")
                second_weight = visual_item(gold, "statisticsBar_1_weight_newGold")
                self.assertEqual(first_weight.property("maximum"), second_weight.property("maximum"))
                self.assertGreater(first_weight.height(), 0)
                self.assertAlmostEqual(second_weight.height() / first_weight.height(), 1.5)
                self.assertLessEqual(first_weight.height(), old_amount.height() * 0.8)
                self.assertLessEqual(second_weight.height(), new_amount.height() * 0.8)

                silver = visual_item(root, "statisticsSilver")
                weight_without_profit = visual_item(silver, "statisticsBar_1_weight_silver")
                self.assertTrue(weight_without_profit.isVisible())
                self.assertGreater(weight_without_profit.height(), 0)
            finally:
                window.close()

    def test_open_journal_rolls_over_at_midnight_and_carries_the_cash(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        first_day = date(2026, 11, 25)
        current_day = first_day

        class LocalDate(date):
            @classmethod
            def today(cls):
                return current_day

        with TemporaryDirectory() as temporary, patch("cash_ledger.desktop.date", LocalDate):
            path = Path(temporary) / "ledger.sqlite3"
            ledger = Ledger(path)
            ledger.save(first_day, {"income": "1225", "cost": "25"})
            engine, controller = make_window(path, session_enabled=True, active_username="Ива",
                                             verify_admin_password=lambda password: password == "admin-password")
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                income = visual_item(window.contentItem(), "entry_income")
                income.setProperty("text", "10")
                self.assertEqual(controller.dateIso, first_day.isoformat())
                self.assertEqual(controller.dayWorkers, ["Ива"])
                self.assertEqual(controller.rows.rowCount(), 1)
                operation_id = ledger.day(first_day).operation_ids[0]["cash_movements"]
                self.assertTrue(controller.openEdit("cash_movements", str(operation_id))["ok"])

                current_day += timedelta(days=1)
                QTest.qWait(1250)

                self.assertEqual(controller.dateIso, current_day.isoformat())
                self.assertTrue(controller.isToday)
                self.assertEqual(controller.rows.rowCount(), 0)
                self.assertEqual(controller.dayWorkers, [])
                self.assertEqual(controller.summary["carried"], "1\u00a0200,00 €")
                self.assertEqual(controller.summary["cash"], controller.summary["carried"])
                self.assertEqual(income.property("text"), "10")
                self.assertEqual(len(ledger.day(first_day).rows), 1)
                self.assertEqual(ledger.revision_history(), [])

                self.assertFalse(controller.saveEdit({"income": "1250", "cost": "25"})["ok"])
                self.assertTrue(controller.saveEdit({"income": "1250", "cost": "25"}, "admin-password")["ok"])
                self.assertEqual(controller.dateIso, current_day.isoformat())
                self.assertEqual(controller.rows.rowCount(), 0)
                self.assertEqual(controller.summary["carried"], "1\u00a0225,00 €")
                self.assertEqual(controller.dayWorkers, ["Ива"])
            finally:
                window.close()

    def test_changing_language_translates_the_open_journal_without_losing_the_draft(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            path = Path(temporary)
            preferences = Preferences(path / "settings.ini")
            engine, controller = make_window(path / "ledger.sqlite3", preferences=preferences)
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                save = visual_item(window.contentItem(), "saveOperationButton")
                income = visual_item(window.contentItem(), "entry_income")
                self.assertEqual(save.property("text"), "Запиши")
                income.setProperty("text", "19 Бележка")
                self.assertEqual(preferences.setLanguage("en"), "")
                self.assertEqual(save.property("text"), "Save")
                self.assertEqual(income.property("placeholderText"), "In.")
                self.assertEqual(income.property("text"), "19 Бележка")
                self.assertGreaterEqual(income.property("background").property("radius"), 10)
                self.assertEqual(controller.saveDraft({})["message"], "Enter at least one transaction.")
                self.assertEqual(Preferences(path / "settings.ini").language, "en")
            finally:
                preferences.setLanguage("bg")
                window.close()

    def test_settings_theme_persists_and_archive_actions_are_available(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            engine, controller = make_window(database)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                app.processEvents()

                def click(name):
                    control = visual_item(window.contentItem(), name)
                    self.assertIsNotNone(control, name)
                    point = control.mapToScene(QPointF(control.width() / 2, control.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    app.processEvents()

                def open_theme_menu():
                    click("settingsButton")
                    settings = window.findChild(QObject, "settingsMenu")
                    self.assertIsNotNone(settings)
                    self.assertTrue(settings.property("opened"))
                    QTest.keyClick(window, Qt.Key.Key_Down)
                    QTest.keyClick(window, Qt.Key.Key_Right)
                    QTest.qWait(60)
                    theme = window.findChild(QObject, "themeMenu")
                    self.assertIsNotNone(theme)
                    self.assertTrue(theme.property("opened"))

                open_theme_menu()
                click("theme_dark")
                self.assertTrue(window.property("dark"))
                open_theme_menu()
                self.assertTrue(visual_item(window.contentItem(), "theme_dark").property("checked"))
                click("theme_light")
                self.assertFalse(window.property("dark"))
                open_theme_menu()
                click("theme_dark")

                click("settingsButton")
                QTest.keyClick(window, Qt.Key.Key_Down)
                QTest.keyClick(window, Qt.Key.Key_Down)
                QTest.keyClick(window, Qt.Key.Key_Right)
                QTest.qWait(60)
                archive = window.findChild(QObject, "archiveMenu")
                self.assertIsNotNone(archive)
                self.assertTrue(archive.property("opened"))
                for name in ("createArchiveMenuItem", "restoreArchiveMenuItem"):
                    self.assertIsNotNone(visual_item(window.contentItem(), name))
            finally:
                engine.rootObjects()[0].close()

            reopened, controller = make_window(database)
            try:
                self.assertTrue(reopened.rootObjects()[0].property("dark"))
            finally:
                reopened.rootObjects()[0].close()

    def test_reference_prices_are_shared_across_days_and_hidden_when_empty(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "dnevnik.sqlite3"

            def item(window, name):
                result = visual_item(window.contentItem(), name)
                self.assertIsNotNone(result, name)
                return result

            def click(window, name):
                control = item(window, name)
                point = control.mapToScene(QPointF(control.width() / 2, control.height() / 2))
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point.toPoint())
                app.processEvents()

            def open_prices(window):
                click(window, "settingsButton")
                click(window, "referencePricesMenuItem")
                QTest.qWait(40)

            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                window.resize(760, 520)
                app.processEvents()
                self.assertFalse(item(window, "referencePricesPanel").isVisible())
                open_prices(window)
                item(window, "referencePriceInput_buy").setProperty("text", "95 €/г")
                item(window, "referencePriceInput_pledge").setProperty("text", "90 €/г")
                item(window, "referencePriceInput_sellOld").setProperty("text", "105 €/г")
                item(window, "referencePriceInput_sellNew").setProperty("text", "по етикет")
                click(window, "saveReferencePrices")
                self.assertTrue(item(window, "referencePricesPanel").isVisible())
                self.assertEqual(item(window, "referencePriceValue_buy").property("text"), "95 €/г")
                self.assertEqual(item(window, "referencePriceValue_sellNew").property("text"), "по етикет")
                self.assertEqual(controller.goTo((date.today() - timedelta(days=1)).isoformat()), "")
                self.assertEqual(item(window, "referencePriceValue_pledge").property("text"), "90 €/г")
            finally:
                window.close()

            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                self.assertEqual(item(window, "referencePriceValue_sellOld").property("text"), "105 €/г")
                open_prices(window)
                for key in ("buy", "pledge", "sellOld", "sellNew"):
                    item(window, f"referencePriceInput_{key}").setProperty("text", "")
                click(window, "saveReferencePrices")
                self.assertFalse(item(window, "referencePricesPanel").isVisible())
            finally:
                window.close()

    def test_revision_tab_shows_the_current_cash_and_preserves_the_draft(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            Ledger(database).save(date.today(), {"income": "1225"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                root = window.contentItem()
                tabs = visual_item(root, "navigationTabs")
                self.assertIsNotNone(tabs)
                self.assertEqual(tabs.property("currentIndex"), 0)
                draft = visual_item(root, "entry_income")
                draft.setProperty("text", "50")

                def click(name):
                    item = visual_item(root, name)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    app.processEvents()

                click("revisionsTab")
                self.assertTrue(window.property("showingRevisions"))
                self.assertEqual(tabs.property("currentIndex"), 1)
                closing = visual_item(root, "revision_closing")
                self.assertEqual(closing.property("value") + " €", controller.summary["cash"])
                click("operationsTab")
                self.assertFalse(window.property("showingRevisions"))
                self.assertEqual(tabs.property("currentIndex"), 0)
                self.assertEqual(draft.property("text"), "50")
                visual_item(root, "operationsTab").forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Right)
                self.assertEqual(tabs.property("currentIndex"), 1)
                self.assertEqual(closing.property("value") + " €", controller.summary["cash"])
            finally:
                window.close()

    def test_revision_history_lists_compact_rows_from_oldest_to_newest(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "dnevnik.sqlite3"
            store = Ledger(database)
            for offset, income in ((2, "100"), (1, "25")):
                day = today - timedelta(days=offset)
                store.save(day, {"income": income})
                store.close_revision(store.revision_snapshot(day))
            store.save(today, {"income": "10"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.findChild(QObject, "navigationTabs").setProperty("currentIndex", 1)
                QTest.qWait(40)
                report = window.property("revisionReport")
                self.assertEqual([row["closing"] for row in report["history"]], ["100,00", "125,00"])
                current = visual_item(root, "revision_closing")
                self.assertEqual(current.property("value"), "135,00")
                self.assertLessEqual(current.height(), 24)
                history = visual_item(root, "closedRevisionList")
                self.assertEqual(history.property("count"), 2)
                last_closed_bottom = history.mapToScene(QPointF(0, 2 * current.height())).y()
                gap = current.mapToScene(QPointF()).y() - last_closed_bottom
                self.assertGreaterEqual(gap, 0)
                self.assertLess(gap, 35)
            finally:
                window.close()

    def test_administrator_authorizes_a_new_period_for_the_signed_in_operator(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            archives = database.parent / "Архиви"
            store = Ledger(database, archive_directory=archives)
            today = date.today()
            store.save(today, {"income": "1225 Захранване"})
            engine, controller = make_window(
                database, session_enabled=True, active_username="operator", archive_directory=archives,
                verify_admin=lambda username, password: (username, password) == ("admin", "test-secret")
            )
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                root = window.contentItem()
                def click(name):
                    item = visual_item(root, name)
                    self.assertIsNotNone(item, name)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    app.processEvents()

                click("revisionsTab")
                button = visual_item(root, "closeRevisionButton")
                self.assertEqual(button.property("text"), "Нов период")
                self.assertTrue(button.property("visible"))
                self.assertFalse(controller.isAdministrator)
                click("closeRevisionButton")
                username = visual_item(root, "revisionUsername")
                self.assertIsNotNone(username)
                password = visual_item(root, "revisionPassword")
                for name, secret in (("друг", "test-secret"), ("admin", "wrong"), ("", "test-secret")):
                    username.setProperty("text", name)
                    password.setProperty("text", secret)
                    click("confirmCloseRevision")
                    self.assertEqual(len(store.day(date.today()).rows), 1)
                    self.assertEqual(store.revision_history(), [])
                username.setProperty("text", "admin")
                password.setProperty("text", "test-secret")
                click("confirmCloseRevision")

                self.assertEqual(store.day(date.today()).rows, [])
                self.assertEqual(store.day(date.today()).carried_cash, 122500)
                self.assertEqual(len(window.property("revisionReport")["history"]), 1)
                self.assertIn("Автоматичният архив е обновен", window.property("revisionFeedback"))
                self.assertFalse(visual_item(root, "closeRevisionButton").property("enabled"))
                click("operationsTab")
                self.assertEqual(controller.summary["carried"], "1\u00a0225,00 €")

                backup = store.automatic_archive_path()
                before_close = Ledger(backup)
                self.assertEqual([row["income"].note for row in before_close.day(today).rows], ["Захранване"])
                self.assertEqual(before_close.revision_history(), [])
                self.assertTrue(controller.saveDraft({"income": "30 Нов запис"})["ok"])
                after_first_save = Ledger(backup)
                saved_day = after_first_save.day(today)
                self.assertEqual(saved_day.carried_cash, 122500)
                self.assertEqual(saved_day.summary["cash"], 125500)
                self.assertEqual([row["income"].note for row in saved_day.rows], ["Нов запис"])
                self.assertEqual(after_first_save.revision_history(), store.revision_history())
                self.assertEqual(list(archives.iterdir()), [backup])
            finally:
                window.close()

    def test_sidebar_shows_only_marked_sales_interest_below_interest_for_the_selected_day(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        yesterday = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(database)
            for number, interest, principal, weight in (
                ("11", "40", "100", {"gold": "5"}),
                ("12", "0", "50", {"newGold": "2"}),
                ("13", "10", "30", {"silver": "3"}),
                ("14", "5", "25", {"newSilver": "3,5"}),
                ("15", "15", "55", {}),
                ("16", "0", "0", {"silver": "2"}),
            ):
                ledger.save(today, {"contract": number, "marker": "1", "interest": interest,
                                    "principal": principal, **weight})
            ledger.save(today, {"contract": "17", "interest": "20", "principal": "300", "income": "1000"})
            ledger.save(yesterday, {"contract": "18", "marker": "-", "interest": "4", "principal": "10"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                app.processEvents()
                sales = visual_item(root, "summaryValue_saleInterest")
                interest = visual_item(root, "summaryValue_interest")
                self.assertIsNotNone(sales)
                self.assertTrue(sales.isVisible())
                self.assertGreater(sales.mapToScene(QPointF()).y(), interest.mapToScene(QPointF()).y())
                self.assertEqual(sales.property("text"), "70,00 €")
                self.assertEqual(interest.property("text"), "20,00 €")
                self.assertEqual(controller.summary["cash"], "1\u00a0664,00 €")
                self.assertEqual(controller.goTo(yesterday.isoformat()), "")
                self.assertEqual(sales.property("text"), "4,00 €")
                self.assertEqual(controller.goTo((yesterday - timedelta(days=1)).isoformat()), "")
                self.assertEqual(sales.property("text"), "0,00 €")
            finally:
                window.close()

    def test_save_remains_below_the_table_without_the_cash_summary(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            data = directory / "Local"
            database = data / "Dnevnik" / "dnevnik.sqlite3"
            archives = directory / "Архиви"
            engine, controller = make_window(database, archive_directory=archives)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                window.resize(1350, 650)
                app.processEvents()
                root = window.contentItem()
                field = visual_item(root, "entry_income")
                button = visual_item(root, "saveOperationButton")
                self.assertIsNotNone(button)
                self.assertIsNone(visual_item(root, "cashReportButton"))
                labels = [item.property("text") for item in window.findChildren(QObject)]
                for label in ("Постъпления", "Плащания", "Движение за деня"):
                    self.assertNotIn(label, labels)
                point = button.mapToScene(QPointF(button.width() / 2, button.height() / 2))
                self.assertGreater(point.y(), field.mapToScene(QPointF(0, field.height())).y())
                field.setProperty("text", "25")
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                 point.toPoint())
                backup = archives / AUTOMATIC_ARCHIVE_NAME
                self.assertTrue(backup.is_file())
                self.assertEqual(Ledger(backup).day(date.today()).summary["cash"], 2500)
                ledger = Ledger(database)
                operation_id = ledger.day(date.today()).operation_ids[0]["cash_movements"]
                self.assertTrue(controller.openEdit("cash_movements", str(operation_id))["ok"])
                self.assertTrue(controller.saveEdit({"income": "35"})["ok"])
                self.assertEqual(Ledger(backup).day(date.today()).summary["cash"], 3500)
                ledger.save(date.today(), {"income": "10"})
                self.assertEqual(backup_before_update(data, archives), backup)
                self.assertEqual(Ledger(backup).day(date.today()).summary["cash"], 4500)
                self.assertEqual(list(archives.iterdir()), [backup])

                with patch("cash_ledger.desktop.replace_archive", side_effect=OSError):
                    result = controller.saveDraft({"income": "10"})
                self.assertTrue(result["ok"])
                self.assertTrue(result["warning"])
                self.assertEqual(ledger.day(date.today()).summary["cash"], 5500)
                self.assertEqual(Ledger(backup).day(date.today()).summary["cash"], 4500)
                self.assertEqual(list(archives.iterdir()), [backup])

                window.findChild(QObject, "restoreArchiveMenuItem").triggered.emit()
                app.processEvents()
                self.assertEqual(visual_item(root, "restoreArchiveName").property("text"), backup.name)
                confirm = visual_item(root, "confirmRestoreArchive")
                position = confirm.mapToScene(QPointF(confirm.width() / 2, confirm.height() / 2))
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                 position.toPoint())
                self.assertEqual(ledger.day(date.today()).summary["cash"], 4500)

            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()

    def test_print_tab_uses_today_or_an_inclusive_date_range(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            database = directory / "ledger.sqlite3"
            today = date.today()
            previous = today - timedelta(days=1)
            ledger = Ledger(database)
            ledger.save(previous - timedelta(days=1), {"income": "400"})
            ledger.save(previous, {"income": "125 първи ден"})
            ledger.save(today, {"income": "60 днес", "contract": "124", "interest": "10",
                                "principal": "20", "pledge": "500", "pledgeAmount": "5"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                app.processEvents()
                root = window.contentItem()

                def click(name):
                    item = visual_item(root, name)
                    self.assertIsNotNone(item, name)
                    self.assertTrue(item.property("visible"), name)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    app.processEvents()

                draft = visual_item(root, "entry_income")
                draft.setProperty("text", "12")
                click("printTab")
                self.assertFalse(visual_item(root, "saveOperationButton").property("visible"))
                self.assertIsNone(visual_item(root, "exportOperationsPdfButton"))
                self.assertTrue(visual_item(root, "printTodayOption").property("checked"))
                with patch("cash_ledger.desktop.print_table", return_value=False):
                    click("printOperationsButton")
                    self.assertTrue(visual_item(root, "printScreen").property("visible"))
                with patch("cash_ledger.desktop.print_table", return_value=True) as print_table:
                    click("printOperationsButton")
                    columns, rows, overview = print_table.call_args.args
                    self.assertEqual(columns[0].heading, "Пр.")
                    self.assertEqual(len(rows), 1)
                    self.assertIn(("60,00", "", "днес"), rows[0])
                    self.assertEqual(dict(overview), {
                        "Дата": today.strftime("%d.%m.%Y"), "Каса": "610,00 €",
                        "Печалба": "10,00 €", "Откуп": "20,00 €", "Залози": "5,00 €", "Лихви": "10,00 €",
                    })

                    self.assertTrue(visual_item(root, "saveOperationButton").property("visible"))
                    self.assertEqual(draft.property("text"), "12")
                    click("printTab")
                    click("printPeriodOption")
                    click("printFirstDate")
                    if previous.month != today.month:
                        click("calendarPreviousMonth")
                    click("calendar_day_" + previous.isoformat())
                    click("printOperationsButton")
                    columns, rows, overview = print_table.call_args.args
                    self.assertEqual(columns[0].heading, "Дата")
                    self.assertEqual(len(rows), 2)
                    self.assertEqual([row[0][0] for row in rows],
                                     [previous.strftime("%d.%m.%Y"), today.strftime("%d.%m.%Y")])
                    self.assertIn(("125,00", "", "първи ден"), rows[0])
                    self.assertNotIn("Пренос в началото", dict(overview))
                    self.assertEqual(dict(overview)["Каса"], "610,00 €")
                    self.assertEqual(controller.dateIso, today.isoformat())
                    self.assertFalse(visual_item(root, "printScreen").property("visible"))

                click("printTab")
                self.assertTrue(visual_item(root, "printTodayOption").property("checked"))
                target = directory / "таблица.pdf"
                invalid = controller.printOperations(today.isoformat(), previous.isoformat())
                self.assertFalse(invalid["ok"])
                printer = _printer()
                printer.setOutputFormat(QPrinter.OutputFormat.PdfFormat)
                printer.setOutputFileName(str(target))
                _print_table(printer, columns, rows, overview)
                self.assertTrue(target.read_bytes().startswith(b"%PDF-"))
            finally:
                window.close()

    def test_number_search_opens_and_highlights_the_correct_block(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            prior = date.today() - timedelta(days=2)
            ledger = Ledger(database)
            ledger.save(prior, {"contract": "42", "interest": "5", "principal": "20",
                                "pledge": "00040", "pledgeAmount": "25"})
            ledger.save(prior, {"contract": "43", "interest": "5", "principal": "30",
                                "pledge": "00041", "pledgeAmount": "30"})
            engine, controller = make_window(database)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                window.resize(1380, 650)
                app.processEvents()

                def item(name):
                    result = visual_item(window.contentItem(), name)
                    self.assertIsNotNone(result, name)
                    return result

                def click(control):
                    point = control.mapToScene(QPointF(control.width() / 2, control.height() / 2)).toPoint()
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point)
                    app.processEvents()

                def find_number(number):
                    click(item("findNumberButton"))
                    search = item("findNumberInput")
                    search.setProperty("text", number)
                    search.forceActiveFocus()
                    QTest.keyClick(window, Qt.Key.Key_Return)
                    QTest.qWait(50)
                    click(item("findNumberResult_0"))

                find_number("00041")
                self.assertEqual(controller.dateIso, prior.isoformat())
                self.assertTrue(item("saved_1_pledge").property("isSearchMatch"))
                self.assertFalse(item("saved_1_contract").property("isSearchMatch"))
                self.assertFalse(item("saved_0_pledge").property("isSearchMatch"))

                timer = window.findChild(QObject, "searchHighlightTimer")
                self.assertIsNotNone(timer)
                self.assertEqual(timer.property("interval"), 10000)
                self.assertTrue(timer.property("running"))
                timer.setProperty("interval", 60)
                QTest.qWait(180)
                self.assertFalse(item("saved_1_pledge").property("isSearchMatch"))

                timer.setProperty("interval", 10000)
                find_number("00040")
                self.assertTrue(item("saved_0_pledge").property("isSearchMatch"))
                self.assertTrue(timer.property("running"))
                self.assertEqual(controller.goTo(date.today().isoformat()), "")
                self.assertFalse(timer.property("running"))
                self.assertEqual(controller.goTo(prior.isoformat()), "")
                app.processEvents()
                self.assertFalse(item("saved_0_pledge").property("isSearchMatch"))
            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()

    def test_calendar_selects_leap_day_and_disallows_future_dates(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            ledger = Ledger(database)
            ledger.save(date(2024, 2, 29), {"income": "25"})
            ledger.save(date(2021, 3, 10), {"income": "8"})
            engine, controller = make_window(database)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                window.resize(760, 520)
                app.processEvents()

                def item(name):
                    result = visual_item(window.contentItem(), name)
                    self.assertIsNotNone(result, name)
                    return result

                def click(control):
                    point = control.mapToScene(QPointF(control.width() / 2, control.height() / 2)).toPoint()
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point)
                    app.processEvents()

                self.assertEqual(controller.goTo("2024-09-30"), "")
                date_label = item("selectedDateLabel")
                self.assertEqual(date_label.property("text"), "30.09.2024")
                self.assertGreaterEqual(date_label.width(), date_label.implicitWidth())
                balance = item("balanceCard")
                balance_top = balance.mapToScene(QPointF())
                for name in ("findNumberButton", "datePickerButton"):
                    control = item(name)
                    upper_left = control.mapToScene(QPointF())
                    lower_right = control.mapToScene(QPointF(control.width(), control.height()))
                    self.assertGreaterEqual(upper_left.x(), balance_top.x())
                    self.assertLessEqual(lower_right.x(), balance_top.x() + balance.width())
                    self.assertLessEqual(lower_right.y(), balance_top.y())

                self.assertEqual(controller.goTo("2024-02-12"), "")
                click(item("datePickerButton"))
                self.assertTrue(item("calendarActivityDot_2024-02-29").property("visible"))
                self.assertFalse(item("calendarActivityDot_2024-02-28").property("visible"))
                click(item("calendar_day_2024-02-29"))
                self.assertEqual(controller.dateIso, "2024-02-29")
                self.assertEqual(controller.summary["cash"], "33,00 €")
                self.assertIn("2021-03-10", controller.calendarDaysWithOperations(2021, 2))

                self.assertEqual(controller.goTo("2024-01-19"), "")
                click(item("datePickerButton"))
                click(item("calendarPreviousMonth"))
                click(item("calendar_day_2023-12-31"))
                self.assertEqual(controller.dateIso, "2023-12-31")

                controller.goToday()
                click(item("datePickerButton"))
                tomorrow = (date.today() + timedelta(days=1)).isoformat()
                self.assertFalse(item("calendar_day_" + tomorrow).property("enabled"))
                self.assertFalse(item("calendarNextMonth").property("enabled"))
            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()

    def test_demo_calendar_opens_selected_day_with_the_correct_cash(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "test-days.sqlite3"
            today = date.today()
            prepare_demo(database, today)
            engine, controller = make_window(database, demo=True)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                app.processEvents()
                self.assertIn("Тестови дни", window.title())
                self.assertIsNone(visual_item(window.contentItem(), "carriedCash"))
                self.assertEqual(controller.summary["carried"], "1\u00a0227,00 €")

                def click(item):
                    self.assertIsNotNone(item)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2)).toPoint()
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point)
                    app.processEvents()

                root = window.contentItem()
                click(visual_item(root, "datePickerButton"))
                selected = today - timedelta(days=2)
                if selected.month != today.month:
                    click(visual_item(root, "calendarPreviousMonth"))
                click(visual_item(root, "calendar_day_" + selected.isoformat()))
                self.assertEqual(controller.dateIso, selected.isoformat())
                self.assertEqual(controller.summary["carried"], "1\u00a0115,00 €")
                self.assertEqual(controller.summary["cash"], "1\u00a0185,00 €")
            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()

    def test_enter_advances_through_contract_fields_and_saves_after_principal(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        yesterday = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "dnevnik.sqlite3"
            ledger = Ledger(database)
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                app.processEvents()

                def enter_contract(target, prefix, day, number):
                    content = target.contentItem()
                    contract = visual_item(content, prefix + "contract")
                    interest = visual_item(content, prefix + "interest")
                    principal = visual_item(content, prefix + "principal")
                    contract.setProperty("text", number)
                    contract.forceActiveFocus()
                    QTest.keyClick(target, Qt.Key.Key_Return)
                    self.assertTrue(interest.property("activeFocus"))
                    self.assertFalse(ledger.day(day).rows)

                    interest.setProperty("text", "0")
                    QTest.keyClick(target, Qt.Key.Key_Enter)
                    self.assertTrue(principal.property("activeFocus"))
                    self.assertFalse(ledger.day(day).rows)

                    QTest.keyClick(target, Qt.Key.Key_Return)
                    self.assertTrue(principal.property("activeFocus"))
                    self.assertFalse(ledger.day(day).rows)

                    principal.setProperty("text", "100")
                    QTest.keyClick(target, Qt.Key.Key_Return)
                    rows = ledger.day(day).rows
                    self.assertEqual(len(rows), 1)
                    self.assertEqual(rows[0]["contract"].value, number)
                    self.assertEqual(rows[0]["interest"].value, 0)
                    self.assertEqual(rows[0]["principal"].value, 10000)

                enter_contract(window, "entry_", today, "00041")
                self.assertTrue(visual_item(root, "entry_contract").property("activeFocus"))
                self.assertEqual(controller.goTo(yesterday.isoformat()), "")
                button = visual_item(root, "beginPastEntry")
                point = button.mapToScene(QPointF(button.width() / 2, button.height() / 2))
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                 point.toPoint())
                app.processEvents()
                past_window = window.findChild(QQuickWindow, "pastEntryWindow")
                self.assertTrue(past_window.isVisible())
                enter_contract(past_window, "pastEntry_", yesterday, "00042")
                self.assertFalse(past_window.isVisible())
            finally:
                window.close()

    def test_quick_entry_validation_and_persistence(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            messages = []
            handler = qInstallMessageHandler(lambda mode, context, message: messages.append(message))
            engine, controller = make_window(database)
            try:
                self.assertEqual(len(engine.rootObjects()), 1, messages)
                window: QQuickWindow = engine.rootObjects()[0]
                app.processEvents()
                def field(key):
                    item = visual_item(window.contentItem(), "entry_" + key)
                    self.assertIsNotNone(item)
                    return item

                for key, text in {"marker": "1", "contract": "00041",
                                  "interest": "40", "principal": "100",
                                  "gold": "5 Пръстен", "newGold": "2"}.items():
                    field(key).setProperty("text", text)
                warning = visual_item(window.contentItem(), "weightWarning")
                self.assertIn("само един грамаж", warning.property("text"))
                field("newGold").forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                self.assertFalse(Ledger(database).day(date.today()).rows)
                field("newGold").setProperty("text", "")
                self.assertEqual(warning.property("text"), "")
                field("marker").setProperty("text", "")
                self.assertIn("само при продажба", warning.property("text"))
                field("marker").setProperty("text", "1")
                self.assertEqual(warning.property("text"), "")
                field("gold").forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                self.assertEqual(field("gold").property("text"), "")
                self.assertTrue(field("marker").property("activeFocus"))
                self.assertEqual(controller.summary["cash"], "140,00 €")
                snapshot = Ledger(database).day(date.today())
                self.assertEqual(snapshot.rows[0]["gold"].unit_price, 2800)
                self.assertEqual(snapshot.rows[0]["contract"].value, "00041")
                self.assertFalse([message for message in messages if "Main.qml:" in message], messages)
            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()
                qInstallMessageHandler(handler)


    def test_operation_table_compacts_plain_rows_and_keeps_sale_details_visible(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            store = Ledger(database)
            today = date.today()
            store.save(today, {"marker": "1", "contract": "00041", "interest": "40",
                               "principal": "100", "gold": "5 Пръстен"})
            store.save(today, {"contract": "00042", "interest": "5", "principal": "20"})
            store.save(today, {"marker": "1", "contract": "00043", "interest": "40",
                               "principal": "165", "newGold": "3,20"})
            store.save(today, {"marker": "1", "contract": "00044", "interest": "40",
                               "principal": "100", "silver": "16,50"})
            store.save(today, {"marker": "1", "contract": "00045", "interest": "40",
                               "principal": "100", "newSilver": "12,40"})
            preferences = Preferences(Path(temporary) / "settings.ini")
            preferences.setTheme("light")
            engine, controller = make_window(database, preferences=preferences)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(1200, 660)
                app.processEvents()
                table = visual_item(root, "operationTableViewport")
                self.assertAlmostEqual(table.property("contentWidth"), table.width())
                last_input = visual_item(root, "entry_buySilver")
                self.assertLessEqual(last_input.mapToScene(QPointF(last_input.width(), 0)).x(), window.width())

                store.save(today, {"marker": "1", "contract": "00046", "interest": "40",
                                   "principal": "500000", "newGold": "5"})
                self.assertEqual(controller.goToday(), "")
                window.resize(1350, 660)
                app.processEvents()
                sale = visual_item(root, "saved_0_gold")
                plain = visual_item(root, "saved_1_contract")
                sale_without_note = visual_item(root, "saved_5_newGold")
                self.assertIsNotNone(sale)
                self.assertIsNotNone(plain)
                self.assertLessEqual(plain.height(), 25)
                self.assertIsNotNone(sale_without_note)
                self.assertEqual(sale_without_note.height(), plain.height())
                plain_label = plain.childItems()[-1].childItems()[0].childItems()[0]
                self.assertEqual(plain.height(), ceil(QFontMetricsF(plain_label.property("font")).height()) + 2)
                self.assertEqual(last_input.property("font").weight(), plain_label.property("font").weight())
                self.assertEqual(plain_label.property("color").name(), "#000000")
                self.assertEqual(last_input.property("color"), plain_label.property("color"))
                self.assertGreater(sale.height(), plain.height())
                self.assertLessEqual(sale.mapToScene(QPointF()).y(), 120)
                for cell, expected_price in ((sale, "28,00 €/г"), (sale_without_note, "100\u00a0008,00 €/г")):
                    details = cell.childItems()[-1]
                    line, note = details.childItems()
                    grams, price = line.childItems()
                    self.assertEqual(grams.property("text"), "5,00")
                    weight_font = grams.property("font")
                    self.assertEqual(weight_font.pixelSize(), 13)
                    self.assertEqual(weight_font.weight(), QFont.Weight.Light)
                    self.assertEqual(plain_label.property("font").weight(), weight_font.weight())
                    self.assertEqual(grams.property("color"), plain_label.property("color"))
                    self.assertEqual(price.property("text"), expected_price)
                    self.assertTrue(price.isVisible())
                    self.assertGreaterEqual(price.x(), grams.x() + grams.width())
                    self.assertGreaterEqual(line.x(), 0)
                    self.assertLessEqual(line.x() + line.width(), details.width())
                    self.assertEqual(note.isVisible(), cell is sale)
                    if note.isVisible():
                        self.assertEqual(note.property("text"), "Пръстен")
                        self.assertGreaterEqual(note.y(), line.y() + line.height())
                    self.assertGreaterEqual(details.y(), 1)
                    self.assertLessEqual(details.y() + details.height(), cell.height() - 1)
                preferences.setTheme("dark")
                app.processEvents()
                self.assertEqual(plain_label.property("font").weight(), QFont.Weight.Normal)
                self.assertEqual(plain_label.property("color"), window.property("ink"))
                self.assertEqual(grams.property("font").weight(), QFont.Weight.DemiBold)
                self.assertLessEqual(line.x() + line.width(), details.width())
            finally:
                window.close()

    def test_operation_note_opens_between_rows_and_follows_the_clicked_cell(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        gold_note = " ".join(["Пръстен със зелен камък и допълнителна информация за клиента."] * 8)
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            store = Ledger(database)
            store.save(today, {"marker": "1", "contract": "00041", "interest": "40",
                               "principal": "100", "gold": f"5 {gold_note}", "income": "25 Зареждане"})
            store.save(today, {"contract": "00042", "interest": "5", "principal": "20"})
            engine, controller = make_window(database)
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(1150, 650)
                app.processEvents()

                def click(point):
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    QTest.qWait(30)

                def click_item(item):
                    click(item.mapToScene(QPointF(item.width() / 2, item.height() / 2)))

                def click_note(key):
                    cell = visual_item(root, f"saved_0_{key}")
                    click_item(cell.childItems()[-1].childItems()[-1])

                next_row = visual_item(root, "saved_1_contract")
                compact_y = next_row.mapToScene(QPointF()).y()
                click_note("gold")
                expanded = visual_item(root, "expandedOperationNote")
                self.assertIsNotNone(expanded)
                self.assertTrue(expanded.isVisible())
                self.assertEqual(expanded.property("text"), gold_note)
                self.assertGreater(expanded.property("lineCount"), 1)
                self.assertGreater(next_row.mapToScene(QPointF()).y(), compact_y)
                self.assertLess(expanded.mapToScene(QPointF(0, expanded.height())).y(),
                                next_row.mapToScene(QPointF()).y())

                click_item(expanded)
                self.assertEqual(visual_item(root, "expandedOperationNote").property("text"), gold_note)
                select_start = expanded.mapToScene(QPointF(3, 8)).toPoint()
                select_end = expanded.mapToScene(QPointF(140, 8)).toPoint()
                QTest.mousePress(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, select_start)
                QTest.mouseMove(window, select_end)
                QTest.mouseRelease(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, select_end)
                QTest.qWait(30)
                self.assertTrue(expanded.property("selectedText"))

                click(next_row.mapToScene(QPointF(10, next_row.height() + 30)))
                self.assertIsNone(visual_item(root, "expandedOperationNote"))
                self.assertEqual(next_row.mapToScene(QPointF()).y(), compact_y)

                click_note("gold")
                draft = visual_item(root, "entry_interest")
                click_item(draft)
                self.assertIsNone(visual_item(root, "expandedOperationNote"))
                self.assertFalse(draft.hasActiveFocus())
                click_item(draft)
                self.assertTrue(draft.hasActiveFocus())

                click_note("gold")
                click_item(visual_item(root, "statisticsTab"))
                self.assertFalse(visual_item(root, "statisticsScreen").isVisible())
                self.assertIsNone(visual_item(root, "expandedOperationNote"))
                click_item(visual_item(root, "statisticsTab"))
                self.assertTrue(visual_item(root, "statisticsScreen").isVisible())
                window.findChild(QObject, "navigationTabs").setProperty("currentIndex", 0)
                QTest.qWait(30)
                self.assertIsNone(visual_item(root, "expandedOperationNote"))

                click_note("gold")
                click_note("income")
                self.assertEqual(visual_item(root, "expandedOperationNote").property("text"), "Зареждане")
                click_note("income")
                self.assertIsNone(visual_item(root, "expandedOperationNote"))
                self.assertEqual(next_row.mapToScene(QPointF()).y(), compact_y)

                click_note("gold")
                click_item(visual_item(root, "collapseOperationNote"))
                self.assertIsNone(visual_item(root, "expandedOperationNote"))

                click_note("gold")
                controller.shiftDay(-1)
                controller.goToday()
                app.processEvents()
                self.assertIsNone(visual_item(root, "expandedOperationNote"))
            finally:
                window.close()

    def test_expense_note_is_edited_through_the_amount_on_the_original_day(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        previous = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            store = Ledger(database)
            store.save(previous, {"income": "150", "cost": "25 Офис материали"})
            engine, controller = make_window(database, verify_admin_password=lambda secret: secret == "admin-password")
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(1350, 650)
                self.assertEqual(controller.goTo(previous.isoformat()), "")
                app.processEvents()

                def click(item):
                    self.assertIsNotNone(item)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    QTest.qWait(30)

                expense = visual_item(root, "saved_0_cost")
                click(expense.childItems()[-1].childItems()[-1])
                self.assertIsNone(visual_item(root, "editOperationNote"))
                self.assertEqual(visual_item(root, "expandedOperationNote").property("text"), "Офис материали")
                click(expense.childItems()[-1].childItems()[0])
                editor = visual_item(root, "edit_cost")
                self.assertIsNotNone(editor)
                self.assertEqual(editor.property("text"), "25,00 Офис материали")
                editor.setProperty("text", "25,00 Офис материали и ремонт")
                editor.forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                QTest.qWait(30)
                self.assertEqual(store.day(previous).rows[0]["cost"].note, "Офис материали")
                password = visual_item(root, "pastEditAdministratorPassword")
                self.assertTrue(password.isVisible())
                password.setProperty("text", "admin-password")
                QTest.keyClick(window, Qt.Key.Key_Return)
                QTest.qWait(30)

                row = store.day(previous).rows[0]
                self.assertEqual((row["cost"].value, row["cost"].note), (2500, "Офис материали и ремонт"))
                self.assertEqual(row["income"].value, 15000)
                self.assertEqual(store.day(today).carried_cash, 12500)
                archived = Ledger(store.automatic_archive_path()).day(previous)
                self.assertEqual(archived.rows[0]["cost"], row["cost"])
                self.assertEqual(controller.dateIso, previous.isoformat())
                self.assertEqual(visual_item(root, "weightWarning").property("text"), "Корекцията е записана.")
            finally:
                window.close()

    def test_calendar_shows_who_worked_on_a_day_after_a_revision(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        previous = today - timedelta(days=1)
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "ledger.sqlite3"
            store = Ledger(path)
            store.save(previous, {"income": "150"}, worker="Ани")
            store.record_worker(previous, "Борис")
            store.close_revision(store.revision_snapshot(today))
            engine, controller = make_window(path, session_enabled=True, active_username="Ива")
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                app.processEvents()
                self.assertEqual(visual_item(root, "dayWorkersLabel").property("text"), "Вчера · Ани, Борис")
                self.assertEqual(visual_item(root, "activeUserLabel").property("text"), "Ива")
                self.assertFalse(store.day(previous).rows)

                def click(name):
                    item = visual_item(root, name)
                    self.assertIsNotNone(item)
                    point = item.mapToScene(QPointF(item.width() / 2, item.height() / 2))
                    QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                     point.toPoint())
                    QTest.qWait(30)

                click("datePickerButton")
                if previous.month != today.month:
                    click("calendarPreviousMonth")
                dot = visual_item(root, "calendarActivityDot_" + previous.isoformat())
                self.assertTrue(dot.isVisible())
                click("calendar_day_" + previous.isoformat())
                people = visual_item(root, "calendarWorkHistoryNames")
                self.assertTrue(people.isVisible())
                self.assertEqual(people.property("text"), "Ани, Борис")
                self.assertEqual(controller.dateIso, today.isoformat())
                self.assertEqual(controller.summary["cash"], "150,00 €")
            finally:
                window.close()

    def test_narrow_window_keeps_history_in_the_header_and_purchases_accessible(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        today = date.today()
        yesterday = today - timedelta(days=1)
        previous = today - timedelta(days=2)
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "ledger.sqlite3"
            store = Ledger(path)
            store.record_worker(previous, "Ани")
            store.record_worker(yesterday, "Борис")
            store.save(today, {"buySilver": "123456789,12"})
            engine, controller = make_window(
                path, demo=True, session_enabled=True, active_username="Ива с по-дълго име",
            )
            window = engine.rootObjects()[0]
            try:
                root = window.contentItem()
                window.resize(680, 480)
                QTest.qWait(40)
                self.assertEqual((window.width(), window.height()), (680, 480))
                self.assertEqual((window.minimumWidth(), window.minimumHeight()), (680, 480))
                balance = visual_item(root, "balanceCard")
                workers = visual_item(root, "dayWorkersLabel")
                settings = visual_item(root, "settingsButton")
                self.assertEqual(balance.width(), 132)
                self.assertLess(workers.mapToScene(QPointF()).y(), balance.mapToScene(QPointF()).y())
                right_edge = settings.mapToScene(QPointF(settings.width(), 0)).x()
                self.assertLessEqual(right_edge, window.width())
                tabs = visual_item(root, "navigationTabs")
                self.assertLessEqual(tabs.mapToScene(QPointF(tabs.width(), 0)).x(),
                                     workers.mapToScene(QPointF()).x())
                self.assertTrue(workers.isVisible())
                self.assertGreaterEqual(workers.width(), 84)
                self.assertEqual(workers.property("text"), "Вчера · Борис")
                self.assertLess(controller.widths[-2], 77)
                self.assertGreater(controller.widths[-1], controller.widths[-2])
                silver_input = visual_item(root, "entry_buySilver")
                silver_input.forceActiveFocus()
                QTest.qWait(40)
                self.assertLessEqual(silver_input.mapToScene(QPointF(silver_input.width(), 0)).x(), window.width())

                self.assertEqual(controller.goTo(previous.isoformat()), "")
                self.assertEqual(workers.property("text"), "Работил · Ани")
                self.assertLess(controller.widths[-1], 77)
                self.assertEqual(visual_item(root, "activeUserLabel").property("text"), "Ива с по-дълго име")
            finally:
                window.close()

    def test_clicking_saved_weight_edits_only_its_operation(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        with TemporaryDirectory() as temporary:
            database = Path(temporary) / "ledger.sqlite3"
            store = Ledger(database)
            today = date.today()
            store.save(today, {"marker": "1", "contract": "00041", "interest": "40",
                               "principal": "100", "gold": "5 Пръстен", "cost": "10"})
            engine, controller = make_window(database)
            try:
                window: QQuickWindow = engine.rootObjects()[0]
                window.resize(1350, 650)
                app.processEvents()
                saved = visual_item(window.contentItem(), "saved_0_gold")
                self.assertIsNotNone(saved)
                point = saved.mapToScene(QPointF(12, saved.height() / 2)).toPoint()
                QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier,
                                 point)
                app.processEvents()
                editor = visual_item(window.contentItem(), "edit_gold")
                self.assertIsNotNone(editor)
                self.assertEqual(editor.property("text"), "5,00 Пръстен")
                marker = visual_item(window.contentItem(), "edit_marker")
                marker.setProperty("text", "")
                warning = visual_item(window.contentItem(), "editWeightWarning")
                self.assertIsNotNone(warning)
                self.assertIn("само при продажба", warning.property("text"))
                editor.forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                self.assertEqual(Ledger(database).day(today).rows[0]["marker"].value, "--||--")
                self.assertEqual(editor.property("text"), "5,00 Пръстен")
                marker.setProperty("text", "1")
                editor.setProperty("text", "4 Пръстен")
                editor.forceActiveFocus()
                QTest.keyClick(window, Qt.Key.Key_Return)
                app.processEvents()
                view = Ledger(database).day(today)
                self.assertEqual(view.rows[0]["gold"].unit_price, 3500)
                self.assertEqual(view.rows[0]["cost"].value, 1000)
                self.assertEqual(controller.summary["cash"], "130,00 €")
            finally:
                if engine.rootObjects():
                    engine.rootObjects()[0].close()
