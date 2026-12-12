from contextlib import closing
from datetime import date, timedelta
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import unittest

from PySide6.QtCore import QObject, QPointF, Qt, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtTest import QTest

from cash_ledger.accounts import LocalAccounts
from cash_ledger.ledger import Ledger
from cash_ledger.session import DesktopSession


class SessionTests(unittest.TestCase):
    def test_registration_sign_out_and_login_gate_the_same_existing_journal(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        directory = Path(self.enterContext(TemporaryDirectory()))
        database = directory / "ledger.sqlite3"
        Ledger(database).save(date.today(), {"income": "25"})
        opens = []

        def database_for_session():
            opens.append(database)
            return database

        session = DesktopSession(directory, database_for_session)
        self.assertTrue(session.start())
        gate = session._access_engine.rootObjects()[0]

        def field(name):
            result = gate.findChild(QObject, name)
            self.assertIsNotNone(result, name)
            return result

        def submit(username, password, verification=""):
            field("loginUsername").setProperty("text", username)
            field("loginPassword").setProperty("text", password)
            field("registrationCode").setProperty("text", verification)
            click("accountSubmitButton")

        def click(name):
            button = field(name)
            point = button.mapToScene(QPointF(button.width() / 2, button.height() / 2))
            QTest.mouseClick(gate, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point.toPoint())
            app.processEvents()

        try:
            app.processEvents()
            self.assertEqual(opens, [])
            self.assertEqual(field("accountFormTitle").property("text"), "Вход")
            self.assertEqual(field("userRegistrationButton").property("text"), "Юзър")
            self.assertEqual(field("administratorButton").property("text"), "Администратор")
            click("userRegistrationButton")
            submit("Втори", "different-pass", "0000")
            self.assertIn("първо", field("loginError").property("text"))
            click("backToLoginButton")
            click("administratorButton")
            self.assertEqual(field("accountFormTitle").property("text"), "Администратор")
            self.assertEqual(field("loginPassword").property("placeholderText"), "Парола за администратора")
            self.assertIsNone(gate.findChild(QObject, "administratorPassword"))
            submit("Касиер", "test-secret", "0000")
            self.assertEqual(opens, [])
            self.assertIn("различен", field("loginError").property("text"))
            submit("Касиер", "test-secret", "4826")
            self.assertEqual(opens, [database])
            self.assertFalse(gate.isVisible())

            journal = session._work_engine.rootObjects()[0]
            self.assertEqual(journal.findChild(QObject, "activeUserLabel").property("text"), "Касиер")
            admin = journal.property("controller")
            self.assertTrue(admin.isAdministrator)
            self.assertIn("администратора", admin.restoreArchive(QUrl.fromLocalFile(str(database)), "Касиер", "wrong")["message"])
            menu = journal.findChild(QObject, "settingsMenu")
            labels = [item.property("text") or "" for item in menu.findChildren(QObject)]
            self.assertIn("Изход от профила", labels)
            self.assertFalse(any(label.startswith(("Нов юзър", "Код за нулиране")) for label in labels))
            session.beginRegistration("user")
            self.assertEqual(session.registrationRole, "")

            session.sign_out()
            app.processEvents()
            self.assertTrue(gate.isVisible())
            self.assertFalse(field("registrationCode").property("visible"))
            click("administratorButton")
            self.assertTrue(field("confirmAdministratorReset").property("visible"))
            self.assertEqual(field("confirmAdministratorReset").property("text"), "Потвърди")
            QTest.keyClick(gate, Qt.Key.Key_Escape)
            app.processEvents()
            click("userRegistrationButton")
            self.assertEqual(field("accountFormTitle").property("text"), "Юзър")
            self.assertEqual(field("loginPassword").property("placeholderText"), "Парола за юзъра")
            self.assertIsNone(gate.findChild(QObject, "administratorPassword"))
            submit("Втори", "different-pass", "1234")
            self.assertEqual(opens, [database])
            self.assertIn("Кодът", field("loginError").property("text"))
            submit("Втори", "different-pass", "0000")
            self.assertTrue(gate.isVisible())
            self.assertFalse(field("registrationCode").property("visible"))
            self.assertEqual(opens, [database])
            submit("Касиер", "wrong")
            self.assertEqual(opens, [database])
            submit("Втори", "different-pass")
            self.assertEqual(opens, [database, database])
            journal = session._work_engine.rootObjects()[0]
            self.assertEqual(journal.findChild(QObject, "activeUserLabel").property("text"), "Втори")
            member = journal.property("controller")
            self.assertFalse(member.isAdministrator)
            self.assertIn("екрана за вход", session.submitAdministratorRecovery(
                "0482", "Втори", "different-pass", True))
            member.revisionReport()
            ledger = Ledger(database)
            for name, secret in (("Втори", "different-pass"), ("Втори", "test-secret"),
                                 ("Касиер", "wrong")):
                self.assertFalse(member.closeRevision(name, secret)["ok"])
                self.assertEqual(len(ledger.day(date.today()).rows), 1)
                self.assertEqual(ledger.revision_history(), [])

            result = member.closeRevision("Касиер", "test-secret")
            self.assertTrue(result["ok"], result)
            self.assertFalse(member.isAdministrator)
            self.assertEqual(journal.findChild(QObject, "activeUserLabel").property("text"), "Втори")
            self.assertEqual(opens, [database, database])
            archive = directory / "test-recovery.sqlite3"
            ledger.backup(archive)
            self.assertTrue(member.saveDraft({"income": "25"})["ok"])
            url = QUrl.fromLocalFile(str(archive))
            self.assertFalse(member.restoreArchive(url, "Втори", "different-pass")["ok"])
            self.assertEqual(ledger.day(date.today()).summary["cash"], 5000)
            result = member.restoreArchive(url, "Касиер", "test-secret")
            self.assertTrue(result["ok"], result)
            self.assertEqual(journal.findChild(QObject, "activeUserLabel").property("text"), "Втори")
            self.assertEqual(ledger.day(date.today()).rows, [])
            self.assertEqual(ledger.day(date.today()).summary["cash"], 2500)
            self.assertEqual(len(ledger.revision_history()), 1)
        finally:
            session.sign_out()
            gate.close()
            app.processEvents()

    def test_past_corrections_require_the_administrator_password_each_time(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        directory = Path(self.enterContext(TemporaryDirectory()))
        database = directory / "ledger.sqlite3"
        ledger = Ledger(database)
        today = date.today()
        yesterday = today - timedelta(days=1)
        ledger.save(yesterday, {"income": "25"})
        ledger.save(today, {"income": "50"})
        accounts = LocalAccounts(directory / "access" / "accounts.sqlite3")
        accounts.register("Админ", "admin-password", "4826", as_administrator=True)
        accounts.register("Юзър", "user-password", "0000")
        session = DesktopSession(directory, lambda: database)
        self.assertTrue(session.start())
        gate = session._access_engine.rootObjects()[0]
        try:
            self.assertEqual(session.submit("Юзър", "user-password", ""), "")
            journal = session._work_engine.rootObjects()[0]
            controller = journal.property("controller")
            self.assertEqual(controller.goTo(yesterday.isoformat()), "")
            operation = ledger.day(yesterday).operation_ids[0]["cash_movements"]
            journal.openOperation("cash_movements", str(operation), "income")
            QTest.qWait(40)
            self.assertFalse(controller.saveEdit({"income": "30"})["ok"])
            self.assertEqual(ledger.day(yesterday).summary["cash"], 2500)

            password = journal.findChild(QObject, "pastEditAdministratorPassword")
            self.assertTrue(password.property("visible"))
            editor = journal.activeFocusItem()
            self.assertEqual(editor.objectName(), "edit_income")
            editor.setProperty("text", "30")
            save = journal.findChild(QObject, "saveOperationEdit")
            password.setProperty("text", "user-password")
            save.clicked.emit()
            self.assertEqual(ledger.day(yesterday).summary["cash"], 2500)
            self.assertEqual(password.property("text"), "")
            password.setProperty("text", "admin-password")
            save.clicked.emit()
            self.assertEqual(ledger.day(yesterday).summary["cash"], 3000)
            self.assertEqual(ledger.day(today).summary["cash"], 8000)
            self.assertEqual(journal.findChild(QObject, "activeUserLabel").property("text"), "Юзър")

            journal.openOperation("cash_movements", str(operation), "income")
            self.assertFalse(controller.saveEdit({"income": "35"})["ok"])
            self.assertEqual(password.property("text"), "")
            QTest.keyClick(journal, Qt.Key.Key_Escape)
            self.assertEqual(controller.goToday(), "")
            operation = ledger.day(today).operation_ids[0]["cash_movements"]
            journal.openOperation("cash_movements", str(operation), "income")
            QTest.qWait(40)
            self.assertFalse(password.property("visible"))
            self.assertTrue(controller.saveEdit({"income": "55"})["ok"])
            self.assertEqual(ledger.day(today).summary["cash"], 8500)
        finally:
            session.sign_out()
            gate.close()
            app.processEvents()

    def test_forgotten_administrator_recovers_from_sign_in_with_four_digit_code(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        directory = Path(self.enterContext(TemporaryDirectory()))
        database = directory / "ledger.sqlite3"
        ledger = Ledger(database)
        ledger.save(date.today(), {"income": "125"})
        accounts_path = directory / "access" / "accounts.sqlite3"
        accounts = LocalAccounts(accounts_path)
        accounts.register("Админ", "forgotten-password", "0482", as_administrator=True)
        with closing(sqlite3.connect(accounts_path)) as db, db:
            db.execute("DELETE FROM administrator_recovery")
        accounts.register("Юзър", "user-password", "0000")

        session = DesktopSession(directory, lambda: database)
        self.assertTrue(session.start())
        gate = session._access_engine.rootObjects()[0]

        def item(window, name):
            result = window.findChild(QObject, name)
            self.assertIsNotNone(result, name)
            return result

        def click(window, name):
            button = item(window, name)
            self.assertTrue(button.property("visible"), name)
            point = button.mapToScene(QPointF(button.width() / 2, button.height() / 2))
            QTest.mouseClick(window, Qt.MouseButton.LeftButton, Qt.KeyboardModifier.NoModifier, point.toPoint())
            app.processEvents()

        try:
            self.assertEqual(session.submit("Админ", "forgotten-password", ""), "")
            journal = session._work_engine.rootObjects()[0]
            app.processEvents()
            self.assertIsNone(journal.findChild(QObject, "recoveryCodeMenuItem"))
            session.sign_out()
            app.processEvents()

            click(gate, "administratorButton")
            self.assertEqual(item(gate, "confirmAdministratorReset").property("text"), "Запази кода")
            item(gate, "resetRecoveryCode").setProperty("text", "0482")
            item(gate, "resetUsername").setProperty("text", "Юзър")
            item(gate, "resetPassword").setProperty("text", "user-password")
            click(gate, "confirmAdministratorReset")
            self.assertIn("администратора", item(gate, "resetError").property("text"))
            item(gate, "resetUsername").setProperty("text", "Админ")
            item(gate, "resetPassword").setProperty("text", "forgotten-password")
            click(gate, "confirmAdministratorReset")

            click(gate, "administratorButton")
            self.assertEqual(item(gate, "confirmAdministratorReset").property("text"), "Потвърди")
            item(gate, "resetRecoveryCode").setProperty("text", "0000")
            item(gate, "resetUsername").setProperty("text", "Нов админ")
            item(gate, "resetPassword").setProperty("text", "new-password")
            click(gate, "confirmAdministratorReset")
            self.assertIn("грешен", item(gate, "resetError").property("text"))
            item(gate, "resetRecoveryCode").setProperty("text", "0482")
            click(gate, "confirmAdministratorReset")

            self.assertFalse(item(gate, "registrationCode").property("visible"))
            self.assertTrue(gate.isVisible())
            self.assertEqual(session.submit("Нов админ", "new-password", ""), "")
            journal = session._work_engine.rootObjects()[0]
            self.assertTrue(journal.property("controller").isAdministrator)
            self.assertEqual(ledger.day(date.today()).summary["cash"], 12500)
            self.assertTrue(accounts.authenticate("Юзър", "user-password"))
        finally:
            session.sign_out()
            gate.close()
            app.processEvents()
