import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as NativeDialogs
import QtQuick.Layouts

ApplicationWindow {
    id: win
    required property QtObject controller
    required property QtObject preferences
    required property QtObject updates
    visible: true
    property bool testMode: false
    property bool sessionEnabled: false
    property string activeUsername: ""
    readonly property bool showingRevisions: navigationTabs.currentIndex === 1
    property var revisionReport: ({})
    property string revisionFeedback: ""
    signal signOutRequested()
    title: testMode ? qsTr("Дневник · Тестови дни") : qsTr("Дневник")
    width: Math.max(minimumWidth, Math.min(1200, Screen.desktopAvailableWidth - 28))
    height: Math.max(minimumHeight, Math.min(660, Screen.desktopAvailableHeight - 60))
    minimumWidth: 680
    minimumHeight: 480
    color: work
    onClosing: {
        if (pastEntryWindow.visible)
            pastEntryWindow.close()
    }

    readonly property string currentTheme: preferences ? preferences.theme : "system"
    readonly property bool dark: currentTheme === "dark"
                                || (currentTheme === "system"
                                    && Application.styleHints.colorScheme === Qt.ColorScheme.Dark)
    readonly property string localeName: preferences && preferences.language === "en" ? "en_GB" : "bg_BG"
    readonly property var referencePriceFields: [
        {key: "buy", label: qsTr("Купува")}, {key: "pledge", label: qsTr("Залага")},
        {key: "sellOld", label: qsTr("Продава старо")}, {key: "sellNew", label: qsTr("Продава ново")}
    ]
    readonly property var savedReferencePrices: preferences?.referencePrices ?? ({})

    palette.window: win.paper
    palette.windowText: win.ink
    palette.base: win.paper
    palette.text: win.ink
    palette.button: win.paper
    palette.buttonText: win.ink
    palette.mid: win.line
    palette.highlight: win.actionFill
    palette.highlightedText: win.accentText
    readonly property color ink: dark ? "#eaf3ff" : "#162f48"
    readonly property color muted: dark ? "#b0c5db" : "#485e76"
    readonly property color work: dark ? "#101b2a" : "#f2f8ff"
    readonly property color paper: dark ? "#182536" : "#ffffff"
    readonly property color sidebar: dark ? "#162d45" : "#e5f2fe"
    readonly property color alternate: dark ? "#1e3045" : "#f6faff"
    readonly property color headerSurface: dark ? "#253c52" : "#eaf4fe"
    readonly property color line: dark ? "#3b556c" : "#c5d9ed"
    readonly property color thinLine: dark ? "#344c62" : "#d8e6f4"
    readonly property color tableInk: dark ? ink : "#000000"
    readonly property color tableAlternate: dark ? alternate : "#f7f7f7"
    readonly property color tableGrid: dark ? thinLine : "#ebebeb"
    readonly property color tableDivider: dark ? line : "#dedede"
    readonly property color accent: dark ? "#a2cdf7" : "#245d93"
    readonly property color accentText: dark ? "#102a43" : "#12314d"
    readonly property color cashBackdrop: dark ? "#224d74" : "#b6dcfc"
    readonly property color balanceStart: dark ? "#152c44" : "#0fd4f7"
    readonly property color balanceEnd: dark ? balanceStart : "#368cbf"
    readonly property color actionFill: dark ? "#9dccf5" : "#acd6fa"
    readonly property color cashCardStart: dark ? "#2c608a" : "#d0eaff"
    readonly property color balanceLine: dark ? "#4d7293" : "#9bbbd8"
    readonly property color balanceInk: dark ? "#f1f7ff" : "#00101c"
    readonly property color balanceMuted: dark ? "#b9d7f2" : "#00182c"
    readonly property color balanceDetail: dark ? "#a6c1dc" : "#031d34"
    readonly property color matchSurface: dark ? "#244b68" : "#dcedff"
    readonly property color matchEdge: dark ? "#8fcbfa" : "#2669a4"
    readonly property color positive: dark ? "#a6e1c4" : "#13614d"
    readonly property color positiveBg: dark ? "#213e56" : "#e3f1fe"
    readonly property color negative: dark ? "#f5bb96" : "#854a26"
    readonly property color negativeBg: dark ? "#41312b" : "#faf0e8"
    readonly property color warningColor: dark ? "#f4a59b" : "#a5342c"
    readonly property color priceColor: dark ? "#a0b5cc" : "#637a92"
    readonly property var calendarTones: ({
        surface: win.paper, text: win.ink, muted: win.muted, line: win.line,
        accent: win.accent, selection: win.actionFill, onAccent: win.accentText, hover: win.positiveBg,
        shadow: win.dark ? "#55000000" : "#20192426"
    })
    readonly property real baseWidth: controller.widths.reduce((total, width) => total + width, 0)
    readonly property var groups: [
        {label: qsTr("Д.П."), first: 0, count: 8},
        {label: qsTr("П. / Р."), first: 8, count: 2},
        {label: qsTr("З."), first: 10, count: 2},
        {label: qsTr("П.", "Purchases"), first: 12, count: 2}
    ]
    readonly property var enterFields: [3, 4, 5, 6, 7, 8, 9, 11, 12, 13]
    property string weightProblem: ""
    property string statusMessage: ""
    property bool statusError: false
    property var searchSelection: null
    property var pastEntryDrafts: ({})

    function cellWidth(index) {
        return controller.widths[index] + Math.max(0, tableScroll.width - baseWidth) / controller.columns.length
    }
    function groupWidth(group) {
        let width = 0
        for (let column = group.first; column < group.first + group.count; column++)
            width += cellWidth(column)
        return width
    }
    function draft() {
        const values = {}
        for (let index = 0; index < entries.count; index++) {
            const item = entries.itemAt(index)
            if (item)
                values[item.modelData.key] = item.editor.text
        }
        return values
    }
    function setEntryDraft(values) {
        for (let index = 0; index < entries.count; index++) {
            const item = entries.itemAt(index)
            item.editor.text = values[item.modelData.key] || ""
        }
        weightProblem = controller.draftWeightError(draft())
    }
    function hasEntryValues(values) {
        return Object.values(values).some(value => value.trim())
    }
    function pendingPastEntries() {
        const pending = {}
        for (const [iso, values] of Object.entries(pastEntryDrafts)) {
            if (iso >= controller.periodStartIso && iso < controller.todayIso)
                pending[iso] = values
        }
        if (pastEntryWindow.visible && pastEntryWindow.targetIso >= controller.periodStartIso) {
            const values = pastEntryWindow.draft()
            if (hasEntryValues(values))
                pending[pastEntryWindow.targetIso] = values
        }
        return pending
    }
    function shortDate(iso) {
        const parts = iso.split("-")
        return parts.length === 3 ? parts[2] + "." + parts[1] : ""
    }
    function pendingInput() {
        let correction = null
        if (editDialog.visible) {
            const values = editDialog.draft()
            if (editDialog.fields.some(field => field.text !== values[field.key])) {
                correction = {
                    title: editDialog.title, date: editDialog.operationDate, iso: editDialog.operationIso,
                    initialField: editDialog.initialField,
                    fields: editDialog.fields.map(field => ({
                        key: field.key, label: field.label, weight: field.weight, text: values[field.key]
                    }))
                }
            }
        }
        return {entry: draft(), past: pendingPastEntries(), correction: correction}
    }
    function restorePendingInput(state) {
        pastEntryDrafts = state.past || ({})
        setEntryDraft(state.entry)
        if (hasEntryValues(state.entry))
            showResult({ok: true, message: qsTr("Възстановени са незаписани полета. Записването е за днешния ден.")})
        else if (Object.keys(pendingPastEntries()).length)
            showResult({ok: true, message: qsTr("Има незаписани полета за минали дни.")})
        if (state.correction)
            showOperationEditor(state.correction, state.correction.initialField)
    }
    function submit(sourceIndex) {
        if (weightProblem) {
            statusMessage = ""
            return
        }
        const result = controller.saveDraft(draft())
        showResult(result)
        if (!result.ok)
            return

        for (let index = 0; index < entries.count; index++) {
            const item = entries.itemAt(index)
            if (result.cleared.includes(item.modelData.key))
                item.editor.text = item.modelData.key === "pledge" ? result.pledge : ""
        }
        weightProblem = ""
        operations.positionViewAtEnd()
        if (sourceIndex === 3)
            entries.itemAt(1).editor.forceActiveFocus()
        else if (sourceIndex >= 4 && sourceIndex <= 7)
            entries.itemAt(0).editor.forceActiveFocus()
    }
    function showStatus(message) {
        statusMessage = message
        statusError = message.length > 0
    }
    function showResult(result) {
        statusMessage = result.message
        statusError = !result.ok || Boolean(result.warning)
    }
    function chooseRestoreArchive() {
        const folder = win.controller.archiveFolder()
        if (folder.toString())
            restorePicker.currentFolder = folder
        restorePicker.open()
    }
    function openOperation(block, operationId, field) {
        const record = controller.openEdit(block, operationId)
        if (!record.ok) {
            showResult(record)
            return
        }
        operations.expandedNote = null
        showOperationEditor(record, field)
    }
    function showOperationEditor(record, field) {
        editDialog.title = record.title
        editDialog.operationDate = record.date
        editDialog.operationIso = record.iso
        editDialog.fields = record.fields
        editDialog.initialField = field
        editDialog.errorText = ""
        editDialog.weightProblem = ""
        editDialog.open()
    }
    function ensureFieldVisible(left, width) {
        if (left < tableScroll.contentX)
            tableScroll.contentX = left
        else if (left + width > tableScroll.contentX + tableScroll.width)
            tableScroll.contentX = left + width - tableScroll.width
    }
    function openMatch(match) {
        const result = controller.goToSearchMatch(match.iso, match.block, match.id)
        if (!result.ok) {
            numberSearch.message = result.message
            return
        }
        searchSelection = match
        searchHighlightTimer.restart()
        showStatus("")
        numberSearch.close()
        Qt.callLater(() => {
            operations.positionViewAtIndex(result.row, ListView.Contain)
            ensureFieldVisible(groupWidth({ first: 0, count: result.column }), cellWidth(result.column))
        })
    }

    function clearSearchSelection() {
        searchHighlightTimer.stop()
        searchSelection = null
    }

    Timer {
        id: searchHighlightTimer
        objectName: "searchHighlightTimer"
        interval: 10000
        onTriggered: win.clearSearchSelection()
    }

    Shortcut {
        sequences: [StandardKey.Find]
        onActivated: {
            navigationTabs.setCurrentIndex(0)
            numberSearch.open()
        }
    }

    Connections {
        target: win.controller
        function onChanged() {
            if (win.searchSelection !== null && win.searchSelection.iso !== win.controller.dateIso)
                win.clearSearchSelection()
            if (pastEntryWindow.visible && (pastEntryWindow.targetIso !== win.controller.dateIso
                                            || win.controller.isToday))
                pastEntryWindow.close()
        }
    }

    function dismissNoteOutsideRow(position) {
        const note = operations.expandedNote
        if (!note)
            return false

        const row = operations.itemAtIndex(note.row)
        if (row && tableScroll.contains(tableScroll.mapFromItem(null, position.x, position.y))
                && operations.contains(operations.mapFromItem(null, position.x, position.y))
                && row.contains(row.mapFromItem(null, position.x, position.y)))
            return false

        operations.expandedNote = null
        return true
    }

    component LedgerText: Label {
        color: win.ink
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
    }

    component LedgerButton: Button {
        id: control
        property bool primary: false
        property bool quiet: false
        padding: 8
        leftPadding: 11
        rightPadding: 11
        font.pixelSize: 13
        hoverEnabled: true
        contentItem: LedgerText {
            text: control.text
            font.weight: control.primary ? Font.DemiBold : Font.Normal
            color: control.primary ? win.accentText : win.ink
            horizontalAlignment: Text.AlignHCenter
        }
        background: Rectangle {
            radius: 10
            color: control.primary ? (control.down ? Qt.darker(win.actionFill, 1.08) : win.actionFill) :
                   (control.hovered || control.highlighted ? win.positiveBg : (control.quiet ? "transparent" : win.paper))
            opacity: control.enabled ? 1 : 0.45
            border.color: control.activeFocus ? win.accent : (control.quiet ? "transparent" : win.line)
        }
    }

    component LedgerField: RoundedField {
        id: field
        focusBorder: win.accent
        errorBorder: win.warningColor
        placeholderTextColor: win.muted
        Accessible.name: field.placeholderText
    }

    component LedgerMenu: Menu {
        padding: 5
        background: Rectangle {
            radius: 12
            color: win.paper
            border.color: win.line
        }
    }

    component ThemeMenuItem: MenuItem {
        required property string mode
        objectName: "theme_" + mode
        checkable: true
        checked: win.currentTheme === mode
        ButtonGroup.group: themeGroup
        onTriggered: win.showStatus(win.preferences.setTheme(mode))
    }

    component LanguageMenuItem: MenuItem {
        required property string language
        objectName: "language_" + language
        checkable: true
        checked: win.preferences && win.preferences.language === language
        onTriggered: win.showStatus(win.preferences.setLanguage(language))
    }

    component LedgerTab: TabButton {
        id: control
        width: Math.min(implicitWidth, navigationTabs.availableWidth / Math.max(1, navigationTabs.count))
        implicitHeight: workspaceHeader.height
        padding: 0
        leftPadding: win.width < 800 ? 8 : 12
        rightPadding: leftPadding
        hoverEnabled: true
        contentItem: LedgerText {
            text: control.text
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.weight: Font.DemiBold
            color: control.checked ? win.accent : (control.hovered ? win.ink : win.muted)
        }
        background: Item {
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 1
                height: 3
                radius: 1.5
                visible: control.checked || control.visualFocus
                color: control.checked ? win.accent : win.balanceLine
            }
        }
    }

    component ColumnCell: Rectangle {
        id: cell
        property bool divided: false
        property bool groupDivider: false
        Rectangle {
            visible: cell.divided
            width: 1
            height: parent.height
            color: cell.groupDivider ? win.tableDivider : win.tableGrid
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: win.tableGrid
        }
    }

    header: Rectangle {
        id: workspaceHeader
        width: win.width
        height: 46
        color: win.paper
        RowLayout {
            anchors.left: parent.left
            anchors.right: headerActions.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 16
            anchors.rightMargin: 9
            spacing: 9
            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                color: win.positiveBg
                radius: 10
                LedgerText { anchors.centerIn: parent; text: "≡"; color: win.accent; font.pixelSize: 17 }
            }
            ColumnLayout {
                spacing: 0
                LedgerText { text: qsTr("Дневник"); font.pixelSize: 16; font.weight: Font.DemiBold }
                LedgerText {
                    visible: win.testMode
                    text: qsTr("Тестова база")
                    color: win.accent
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
            TabBar {
                id: navigationTabs
                objectName: "navigationTabs"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 0
                Layout.leftMargin: 8
                padding: 0
                spacing: 0
                background: Item {}
                onCurrentIndexChanged: {
                    if (currentIndex === 1 && win.controller)
                        win.revisionReport = win.controller.revisionReport()
                }

                LedgerTab {
                    objectName: "operationsTab"
                    text: qsTr("Операции")
                }
                LedgerTab {
                    objectName: "revisionsTab"
                    text: qsTr("Ревизии")
                    onPressed: {
                        if (checked)
                            win.revisionReport = win.controller.revisionReport()
                    }
                }
                LedgerTab {
                    objectName: "printTab"
                    text: qsTr("Печат")
                }
                LedgerTab {
                    objectName: "statisticsTab"
                    text: qsTr("Статистика")
                }
            }
        }
        RowLayout {
            id: headerActions
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9
            ColumnLayout {
                id: workHistory
                readonly property bool isToday: Boolean(win.controller?.isToday)
                readonly property var workers: (isToday ? win.controller?.previousDayWorkers
                                                         : win.controller?.dayWorkers) || []
                visible: win.activeUsername.length > 0 || workers.length > 0
                Layout.preferredWidth: Math.min(implicitWidth, 154)
                Layout.maximumWidth: 154
                Layout.minimumWidth: Math.min(implicitWidth, 96)
                spacing: 1
                LedgerText {
                    objectName: "activeUserLabel"
                    visible: win.activeUsername.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: win.activeUsername
                    color: win.muted
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Accessible.name: (win.controller?.isAdministrator ? qsTr("Администратор · ") : qsTr("Юзър · ")) + text
                    ToolTip.visible: userHover.hovered
                    ToolTip.text: Accessible.name
                    HoverHandler { id: userHover }
                }
                LedgerText {
                    id: workersLabel
                    objectName: "dayWorkersLabel"
                    visible: workHistory.workers.length > 0
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: (workHistory.isToday ? qsTr("Вчера") : qsTr("Работил")) + " · " + workHistory.workers.join(", ")
                    color: win.muted
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    Accessible.name: workHistory.isToday
                        ? qsTr("Работил вчера") + " · " + workHistory.workers.join(", ") : text
                    ToolTip.visible: workersHover.hovered
                    ToolTip.delay: 400
                    ToolTip.text: Accessible.name
                    HoverHandler { id: workersHover }
                }
            }
            LedgerButton {
                id: settingsButton
                objectName: "settingsButton"
                text: qsTr("Настройки ▾")
                Accessible.name: qsTr("Настройки")
                highlighted: settingsMenu.opened
                onClicked: settingsMenu.open()

                LedgerMenu {
                    id: settingsMenu
                    objectName: "settingsMenu"
                    width: 214
                    x: settingsButton.width - width
                    y: settingsButton.height + 4

                    LedgerMenu {
                        objectName: "themeMenu"
                        title: qsTr("Тема")
                        width: 172
                        ButtonGroup { id: themeGroup }
                        ThemeMenuItem { mode: "system"; text: qsTr("Като системата") }
                        ThemeMenuItem { mode: "light"; text: qsTr("Светла") }
                        ThemeMenuItem { mode: "dark"; text: qsTr("Тъмна") }
                    }
                    LedgerMenu {
                        objectName: "archiveMenu"
                        title: qsTr("Архив")
                        width: 242
                        MenuItem {
                            objectName: "createArchiveMenuItem"
                            text: qsTr("Създай архив…")
                            onTriggered: {
                                const folder = win.controller.archiveFolder()
                                if (folder.toString())
                                    backupPicker.currentFolder = folder
                                backupPicker.open()
                            }
                        }
                        MenuItem {
                            objectName: "restoreArchiveMenuItem"
                            enabled: !win.sessionEnabled || (win.controller && win.controller.canAuthorizePeriod)
                            text: qsTr("Възстанови от архив…")
                            onTriggered: {
                                const automatic = win.controller.automaticArchive()
                                if (automatic.toString())
                                    restoreConfirm.openFor(automatic)
                                else
                                    win.chooseRestoreArchive()
                            }
                        }
                        MenuItem {
                            objectName: "openArchiveFolderMenuItem"
                            text: qsTr("Отвори папката с архивите")
                            onTriggered: {
                                const folder = win.controller.archiveFolder()
                                if (!folder.toString() || !Qt.openUrlExternally(folder))
                                    win.showStatus(qsTr("Папката с архивите не може да се отвори."))
                            }
                        }
                    }
                    LedgerMenu {
                        objectName: "languageMenu"
                        title: qsTr("Език")
                        width: 172
                        ButtonGroup { id: languageGroup }
                        LanguageMenuItem { language: "bg"; text: "Български"; ButtonGroup.group: languageGroup }
                        LanguageMenuItem { language: "en"; text: "English"; ButtonGroup.group: languageGroup }
                    }
                    MenuItem {
                        objectName: "referencePricesMenuItem"
                        text: qsTr("Цени")
                        onTriggered: referencePricesDialog.open()
                    }
                    MenuItem {
                        objectName: "updatesMenuItem"
                        text: win.updates.supported ? qsTr("Обновяване…") : qsTr("За „Дневник“…")
                        onTriggered: updatesDialog.open()
                    }
                    MenuItem {
                        visible: win.sessionEnabled
                        text: qsTr("Изход от профила")
                        onTriggered: {
                            if (win.hasEntryValues(win.draft())
                                    || Object.keys(win.pendingPastEntries()).length)
                                signOutDialog.open()
                            else
                                win.signOutRequested()
                        }
                    }
                }
            }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: win.line }
    }

    RowLayout {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: win.width
        visible: navigationTabs.currentIndex === 0
        spacing: 0

        Flickable {
            id: balanceScroll
            Layout.preferredWidth: 148
            Layout.minimumWidth: Layout.preferredWidth
            Layout.maximumWidth: Layout.preferredWidth
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: balancePanel.implicitHeight + 16
            interactive: contentHeight > height
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            Rectangle {
                parent: balanceScroll
                anchors.fill: parent
                z: -1
                gradient: Gradient {
                    GradientStop { position: 0; color: win.balanceStart }
                    GradientStop { position: 1; color: win.balanceEnd }
                }
            }

            Column {
                id: balancePanel
                x: 8
                y: 8
                width: balanceScroll.width - 16
                spacing: 7

                RowLayout {
                    width: balancePanel.width
                    spacing: 6
                    LedgerButton {
                        id: findNumberButton
                        objectName: "findNumberButton"
                        Layout.fillWidth: true
                        leftPadding: 6
                        rightPadding: 6
                        text: qsTr("Търси")
                        Accessible.name: qsTr("Търси по номер")
                        onClicked: numberSearch.open()
                        contentItem: RowLayout {
                            spacing: 6
                            Item { Layout.fillWidth: true }
                            Item {
                                Layout.preferredWidth: 12
                                Layout.preferredHeight: 12
                                Rectangle { width: 8; height: 8; radius: 4; color: "transparent"; border.color: win.accent }
                                Rectangle { x: 6; y: 8; width: 6; height: 1; rotation: 45; color: win.accent }
                            }
                            LedgerText { text: findNumberButton.text }
                            Item { Layout.fillWidth: true }
                        }
                    }
                    LedgerButton {
                        text: qsTr("Днес")
                        visible: !win.controller.isToday
                        leftPadding: 7
                        rightPadding: 7
                        onClicked: win.showStatus(win.controller.goToday())
                    }
                }

                Rectangle {
                    width: balancePanel.width
                    implicitHeight: dateStrip.implicitHeight + 6
                    radius: 14
                    color: win.paper
                    border.color: win.line

                    RowLayout {
                        id: dateStrip
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2
                        LedgerButton {
                            text: "‹"
                            Layout.preferredWidth: 20
                            leftPadding: 0
                            rightPadding: 0
                            quiet: true
                            Accessible.name: qsTr("Предишен ден")
                            enabled: win.controller.dateIso > win.controller.periodStartIso
                            onClicked: win.showStatus(win.controller.shiftDay(-1))
                        }
                        LedgerButton {
                            id: dateButton
                            objectName: "datePickerButton"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            leftPadding: 0
                            rightPadding: 0
                            text: win.controller.dateIso.split("-").reverse().join(".")
                            quiet: true
                            highlighted: datePicker.opened
                            Accessible.name: qsTr("Избери дата, ") + win.controller.dateText
                            ToolTip.visible: hovered && !datePicker.opened
                            ToolTip.delay: 400
                            ToolTip.text: win.controller.dateText
                            onClicked: datePicker.opened ? datePicker.close() : datePicker.open()
                            contentItem: LedgerText {
                                objectName: "selectedDateLabel"
                                text: dateButton.text
                                color: win.accent
                                font.weight: Font.DemiBold
                                horizontalAlignment: Text.AlignHCenter
                            }
                            CalendarPicker {
                                id: datePicker
                                parent: dateButton
                                controller: win.controller
                                selectedIso: win.controller.dateIso
                                todayIso: win.controller.todayIso
                                earliestIso: win.controller.periodStartIso
                                showWorkHistory: true
                                tones: win.calendarTones
                                localeName: win.localeName
                                onDateChosen: iso => {
                                    const problem = win.controller.goTo(iso)
                                    win.showStatus(problem)
                                    if (!problem) {
                                        close()
                                        dateButton.forceActiveFocus()
                                    }
                                }
                            }
                        }
                        LedgerButton {
                            text: "›"
                            Layout.preferredWidth: 20
                            leftPadding: 0
                            rightPadding: 0
                            quiet: true
                            enabled: !win.controller.isToday
                            Accessible.name: qsTr("Следващ ден")
                            onClicked: win.showStatus(win.controller.shiftDay(1))
                        }
                    }
                }

                Rectangle {
                    objectName: "balanceCard"
                    width: balancePanel.width
                    implicitHeight: 74
                    radius: 16
                    gradient: Gradient {
                        GradientStop { position: 0; color: win.cashCardStart }
                        GradientStop { position: 1; color: win.cashBackdrop }
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4
                        LedgerText { text: qsTr("Каса към датата"); color: win.balanceMuted; font.pixelSize: 12 }
                        LedgerText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: win.controller.summary.cash
                            color: win.balanceInk
                            font.pixelSize: 24
                            font.weight: Font.Bold
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 11
                        }
                    }
                }

                Rectangle { width: balancePanel.width; height: 1; color: win.balanceLine; opacity: 0.55 }

                Repeater {
                    model: [
                        {label: qsTr("Печалба"), key: "profit"}, {label: qsTr("Откуп"), key: "redemption"},
                        {label: qsTr("Залози"), key: "pledges"}, {label: qsTr("Лихви"), key: "interest"},
                        {label: qsTr("Продажби"), key: "saleInterest"}
                    ]
                    delegate: RowLayout {
                        id: summaryLine
                        required property var modelData
                        readonly property bool secondary: modelData.key === "saleInterest"
                        width: balancePanel.width
                        height: secondary ? 24 : 26
                        spacing: 4
                        LedgerText {
                            text: summaryLine.modelData.label
                            color: summaryLine.secondary ? win.balanceDetail : win.balanceMuted
                            font.pixelSize: summaryLine.secondary ? 11 : 12
                        }
                        LedgerText {
                            objectName: "summaryValue_" + summaryLine.modelData.key
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: win.controller.summary[summaryLine.modelData.key]
                            color: summaryLine.secondary ? win.balanceDetail : win.balanceInk
                            horizontalAlignment: Text.AlignRight
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 10
                            font.pixelSize: summaryLine.secondary ? 12 : 13
                            font.weight: Font.DemiBold
                        }
                    }
                }

                ColumnLayout {
                    objectName: "referencePricesPanel"
                    width: balancePanel.width
                    spacing: 5
                    visible: win.referencePriceFields.some(field => Boolean(win.savedReferencePrices[field.key]))
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: win.balanceLine; opacity: 0.55 }
                    LedgerText {
                        text: qsTr("Цени")
                        color: win.balanceMuted
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    Repeater {
                        model: win.referencePriceFields
                        delegate: RowLayout {
                            id: priceLine
                            required property var modelData
                            Layout.fillWidth: true
                            visible: referenceValue.text.length > 0
                            LedgerText { text: priceLine.modelData.label; color: win.balanceMuted; font.pixelSize: 11 }
                            LedgerText {
                                id: referenceValue
                                objectName: "referencePriceValue_" + priceLine.modelData.key
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: win.savedReferencePrices[priceLine.modelData.key] || ""
                                textFormat: Text.PlainText
                                color: win.balanceMuted
                                font.pixelSize: 11
                                horizontalAlignment: Text.AlignRight
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: win.paper
                border.color: win.tableDivider
                clip: true

                Flickable {
                    id: tableScroll
                    objectName: "operationTableViewport"
                    anchors.fill: parent
                    anchors.margins: 1
                    clip: true
                    contentWidth: Math.max(width, win.baseWidth)
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.horizontal: ScrollBar {
                        id: tableHorizontalBar
                        policy: tableScroll.contentWidth > tableScroll.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    }

                    FontMetrics { id: valueFont; font.pixelSize: 13; font.weight: win.dark ? Font.Normal : Font.Light }
                    FontMetrics { id: weightFont; font.pixelSize: 13; font.weight: win.dark ? Font.DemiBold : valueFont.font.weight }
                    FontMetrics { id: detailFont; font.pixelSize: 11 }

                    Column {
                        width: tableScroll.contentWidth

                        Row {
                            id: groupHeader
                            height: Math.ceil(valueFont.height) + 5
                            Repeater {
                                model: win.groups
                                delegate: ColumnCell {
                                    required property var modelData
                                    required property int index
                                    width: win.groupWidth(modelData)
                                    height: groupHeader.height
                                    color: win.headerSurface
                                    divided: index !== 0
                                    groupDivider: true
                                    LedgerText { x: 5; height: parent.height; text: parent.modelData.label; color: win.muted; font.weight: Font.DemiBold }
                                }
                            }
                        }

                        Row {
                            id: columnHeader
                            height: Math.ceil(valueFont.height) + 7
                            Repeater {
                                model: win.controller.columns
                                delegate: ColumnCell {
                                    id: heading
                                    required property var modelData
                                    required property int index
                                    width: win.cellWidth(index)
                                    height: columnHeader.height
                                    color: modelData.side === "+" ? win.positiveBg : (modelData.side === "−" ? win.negativeBg : win.alternate)
                                    divided: index !== 0
                                    groupDivider: modelData.split
                                    LedgerText {
                                        anchors.fill: parent
                                        anchors.leftMargin: 5
                                        anchors.rightMargin: 5
                                        text: qsTranslate("Dnevnik", heading.modelData.title) + (heading.modelData.side ? "  " + heading.modelData.side : "")
                                        horizontalAlignment: heading.modelData.number ? Text.AlignRight : Text.AlignLeft
                                        color: heading.modelData.side === "+" ? win.positive : (heading.modelData.side === "−" ? win.negative : win.ink)
                                        font.weight: Font.DemiBold
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: 10
                                    }
                                    HoverHandler { id: headingHover }
                                    ToolTip.visible: headingHover.hovered
                                    ToolTip.delay: 400
                                    ToolTip.text: qsTranslate("Dnevnik", modelData.label)
                                }
                            }
                        }

                        ListView {
                            id: operations
                            width: tableScroll.contentWidth
                            height: Math.max(0, tableScroll.height - groupHeader.height - columnHeader.height -
                                             entryRow.height - (tableHorizontalBar.visible ? tableHorizontalBar.height : 0))
                            model: win.controller.rows
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            property var expandedNote: null

                            function toggleNote(row, column) {
                                if (expandedNote?.row === row && expandedNote.column === column) {
                                    expandedNote = null
                                    return
                                }

                                expandedNote = {row: row, column: column}
                                Qt.callLater(() => {
                                    if (expandedNote?.row === row) {
                                        forceLayout()
                                        positionViewAtIndex(row, ListView.Contain)
                                    }
                                })
                            }

                            Connections {
                                target: operations.model
                                function onModelAboutToBeReset() { operations.expandedNote = null }
                            }

                            delegate: Item {
                                id: operation
                                required property int index
                                required property var cells
                                readonly property int noteColumn: operations.expandedNote?.row === index
                                                                  ? operations.expandedNote.column : -1
                                width: operations.width
                                height: operationRow.height + notePanel.height

                                Row {
                                    id: operationRow
                                    height: Math.ceil(Math.max(valueFont.height, weightFont.height))
                                        + (cells.some(cell => Boolean(cell.note)) ? Math.ceil(detailFont.height) + 4 : 2)
                                    Repeater {
                                        model: win.controller.columns
                                        delegate: ColumnCell {
                                            id: bodyCell
                                            required property int index
                                            required property var modelData
                                            readonly property var value: operation.cells[index]
                                            objectName: "saved_" + operation.index + "_" + modelData.key
                                            readonly property bool isSearchMatch: win.searchSelection !== null &&
                                                win.searchSelection.iso === win.controller.dateIso &&
                                                win.searchSelection.block === modelData.block &&
                                                win.searchSelection.id === value.operationId
                                            width: win.cellWidth(index)
                                            height: operationRow.height
                                            color: isSearchMatch ? win.matchSurface :
                                                   (editClick.containsMouse ? win.positiveBg : (operation.index % 2 ? win.tableAlternate : win.paper))
                                            divided: index !== 0
                                            groupDivider: modelData.split
                                            Rectangle {
                                                width: parent.width
                                                height: 2
                                                color: win.matchEdge
                                                visible: bodyCell.isSearchMatch
                                            }

                                            MouseArea {
                                                id: editClick
                                                anchors.fill: parent
                                                enabled: bodyCell.value.operationId !== ""
                                                hoverEnabled: enabled
                                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: win.openOperation(bodyCell.modelData.block, bodyCell.value.operationId, bodyCell.modelData.key)
                                            }
                                            Column {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.leftMargin: 5
                                                anchors.rightMargin: 5
                                                Row {
                                                    height: Math.ceil(bodyCell.modelData.weight ? weightFont.height : valueFont.height)
                                                    visible: bodyCell.value.text !== ""
                                                    x: bodyCell.modelData.number ? parent.width - width : 0
                                                    spacing: 4
                                                    LedgerText {
                                                        id: cellValue
                                                        height: parent.height
                                                        text: bodyCell.value.text
                                                        color: win.tableInk
                                                        font: bodyCell.modelData.weight ? weightFont.font : valueFont.font
                                                    }
                                                    LedgerText {
                                                        anchors.baseline: cellValue.baseline
                                                        height: Math.ceil(detailFont.height)
                                                        visible: text !== ""
                                                        text: bodyCell.value.price
                                                        color: win.priceColor
                                                        font: detailFont.font
                                                        HoverHandler { id: priceHover }
                                                        ToolTip.visible: priceHover.hovered
                                                        ToolTip.delay: 400
                                                        ToolTip.text: bodyCell.value.calculation
                                                    }
                                                }
                                                Button {
                                                    id: noteButton
                                                    width: parent.width
                                                    height: Math.ceil(detailFont.height)
                                                    visible: text !== ""
                                                    text: bodyCell.value.note
                                                    padding: 0
                                                    hoverEnabled: true
                                                    background: null
                                                    contentItem: LedgerText {
                                                        text: noteButton.text
                                                        color: win.accent
                                                        font.pixelSize: detailFont.font.pixelSize
                                                        font.underline: true
                                                        elide: Text.ElideRight
                                                        maximumLineCount: 1
                                                        horizontalAlignment: bodyCell.modelData.number ? Text.AlignRight : Text.AlignLeft
                                                    }
                                                    ToolTip.visible: hovered && operation.noteColumn !== bodyCell.index
                                                    ToolTip.delay: 400
                                                    ToolTip.text: text
                                                    onClicked: operations.toggleNote(operation.index, bodyCell.index)
                                                }
                                            }
                                        }
                                    }
                                }

                                Loader {
                                    id: notePanel
                                    y: operationRow.height
                                    width: parent.width
                                    height: item?.implicitHeight || 0
                                    active: operation.noteColumn >= 0
                                    visible: active
                                    sourceComponent: Rectangle {
                                        implicitHeight: noteLayout.implicitHeight + 16
                                        color: win.positiveBg
                                        Rectangle {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: 1
                                            color: win.line
                                        }

                                        ColumnLayout {
                                            id: noteLayout
                                            x: tableScroll.contentX + 12
                                            y: 8
                                            width: Math.max(0, tableScroll.width - 24)
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true
                                                LedgerText {
                                                    Layout.fillWidth: true
                                                    text: qsTranslate("Dnevnik", win.controller.columns[operation.noteColumn]?.label || "")
                                                    color: win.accent
                                                    font.weight: Font.DemiBold
                                                }
                                                LedgerButton {
                                                    objectName: "collapseOperationNote"
                                                    Layout.preferredWidth: 26
                                                    Layout.preferredHeight: 24
                                                    padding: 0
                                                    quiet: true
                                                    text: "×"
                                                    Accessible.name: qsTr("Бързо прибиране")
                                                    ToolTip.visible: hovered
                                                    ToolTip.delay: 400
                                                    ToolTip.text: Accessible.name
                                                    onClicked: operations.expandedNote = null
                                                }
                                            }
                                            TextEdit {
                                                objectName: "expandedOperationNote"
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Math.ceil(contentHeight)
                                                text: operation.cells[operation.noteColumn]?.note || ""
                                                textFormat: TextEdit.PlainText
                                                wrapMode: TextEdit.Wrap
                                                readOnly: true
                                                selectByMouse: true
                                                font.pixelSize: valueFont.font.pixelSize
                                                color: win.ink
                                                selectionColor: win.actionFill
                                                selectedTextColor: win.accentText
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Row {
                            id: entryRow
                            height: Math.ceil(valueFont.height) + 17
                            Repeater {
                                id: entries
                                model: win.controller.columns
                                delegate: ColumnCell {
                                    id: inputCell
                                    required property int index
                                    required property var modelData
                                    property alias editor: draftField
                                    width: win.cellWidth(index)
                                    height: entryRow.height
                                    color: win.sidebar
                                    divided: index !== 0
                                    groupDivider: modelData.split

                                    LedgerField {
                                        id: draftField
                                        objectName: "entry_" + inputCell.modelData.key
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        anchors.topMargin: 3
                                        anchors.bottomMargin: 3
                                        leftPadding: 4
                                        rightPadding: 4
                                        placeholderText: qsTranslate("Dnevnik", inputCell.modelData.title)
                                        Accessible.name: qsTranslate("Dnevnik", inputCell.modelData.label)
                                        Accessible.description: invalid ? win.weightProblem : ""
                                        horizontalAlignment: inputCell.modelData.number ? Text.AlignRight : Text.AlignLeft
                                        color: win.tableInk
                                        selectedTextColor: win.accentText
                                        selectionColor: win.actionFill
                                        selectByMouse: true
                                        font: valueFont.font
                                        invalid: inputCell.modelData.weight && text.trim() !== "" && win.weightProblem !== ""
                                        onTextChanged: {
                                            if (inputCell.modelData.weight || inputCell.modelData.key === "marker")
                                                win.weightProblem = win.controller.draftWeightError(win.draft())
                                        }
                                        onActiveFocusChanged: {
                                            if (activeFocus)
                                                win.ensureFieldVisible(inputCell.x, inputCell.width)
                                        }
                                        onAccepted: {
                                            const field = inputCell.modelData.key
                                            if (field === "contract" || field === "interest")
                                                entries.itemAt(inputCell.index + 1).editor.forceActiveFocus()
                                            else if (win.enterFields.includes(inputCell.index))
                                                win.submit(inputCell.index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                LedgerText {
                    anchors.centerIn: parent
                    visible: operations.count === 0
                    text: qsTr("Добави първата операция от полетата долу.")
                    color: win.muted
                }
            }

            Pane {
                Layout.fillWidth: true
                padding: 6
                background: Rectangle {
                    visible: !win.dark
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: win.balanceEnd }
                        GradientStop { position: 1; color: win.balanceStart }
                    }
                }
                contentItem: RowLayout {
                    spacing: 12

                    LedgerText {
                        objectName: "weightWarning"
                        Layout.fillWidth: true
                        readonly property bool warning: win.weightProblem !== "" || win.statusError
                        text: win.weightProblem || win.statusMessage
                        color: warning ? win.warningColor : (win.dark ? win.muted : win.balanceInk)
                        padding: warning && !win.dark ? 4 : 0
                        background: Rectangle {
                            visible: parent.warning && !win.dark
                            radius: 5
                            color: win.paper
                        }
                        wrapMode: Text.WordWrap
                        Accessible.ignored: text === ""
                    }
                    LedgerButton {
                        objectName: "beginPastEntry"
                        visible: !win.controller.isToday
                        Layout.preferredHeight: 28
                        text: qsTr("Добави за %1…").arg(win.shortDate(win.controller.dateIso))
                        onClicked: pastEntryWindow.openForSelectedDay()
                    }
                    LedgerButton {
                        objectName: "saveOperationButton"
                        Layout.preferredHeight: 28
                        text: win.controller.isToday ? qsTr("Запиши") : qsTr("Запиши за днес")
                        primary: true
                        onClicked: win.submit(-1)
                    }
                }
            }
        }
    }

    OperationPrint {
        objectName: "printScreen"
        anchors.fill: parent
        visible: navigationTabs.currentIndex === 2
        controller: win.controller
        preferences: win.preferences
        automaticPrintAvailable: !win.testMode
        tones: win.calendarTones
        localeName: win.localeName
        warningColor: win.warningColor
        onPrintSent: message => {
            navigationTabs.setCurrentIndex(0)
            win.showResult({ok: true, message: message})
        }
    }

    Revisions {
        anchors.fill: parent
        anchors.margins: 16
        visible: win.showingRevisions
        report: win.revisionReport
        feedback: win.revisionFeedback
        canAuthorizePeriod: win.controller && win.controller.canAuthorizePeriod
        tones: ({
            ink: win.ink, paper: win.paper, header: win.headerSurface, line: win.line,
            alternate: win.alternate, accent: win.actionFill, accentText: win.accentText
        })
        onCloseRequested: {
            win.revisionFeedback = ""
            const pending = win.draft()
            if (Object.keys(pending).some(key => key !== "pledge" && pending[key].trim())) {
                win.revisionFeedback = qsTr("Запази или изчисти незаписаната операция преди ревизията.")
                return
            }
            const past = Object.keys(win.pendingPastEntries()).sort()
            if (past.length) {
                win.revisionFeedback = qsTr("Запази или отмени незаписаните полета за %1 преди ревизията.")
                    .arg(past.map(iso => win.shortDate(iso)).join(", "))
                return
            }
            win.revisionReport = win.controller.revisionReport()
            if (win.revisionReport.ok && win.revisionReport.operationCount > 0)
                closeRevisionDialog.open()
        }
    }

    Statistics {
        anchors.fill: parent
        visible: navigationTabs.currentIndex === 3
        controller: win.controller
        localeName: win.localeName
        dark: win.dark
        tones: ({
            ink: win.ink, muted: win.muted, paper: win.paper, line: win.line, thinLine: win.thinLine,
            accent: win.accent, selected: win.positiveBg, warning: win.warningColor
        })
    }

    ApplicationWindow {
        id: pastEntryWindow
        objectName: "pastEntryWindow"
        visible: false
        transientParent: win
        modality: Qt.WindowModal
        flags: Qt.Dialog | Qt.WindowTitleHint | Qt.WindowCloseButtonHint
        title: qsTr("Запис за минал ден")
        width: Math.min(780, win.width)
        height: 465
        minimumWidth: 520
        minimumHeight: 365
        color: win.work
        palette.text: win.ink
        palette.base: win.paper
        palette.highlight: win.actionFill
        palette.highlightedText: win.accentText
        property string targetIso: ""
        property string targetDate: ""
        property string weightProblem: ""
        property string errorText: ""
        property bool discardDraft: false

        function draft() {
            const values = {}
            for (let index = 0; index < pastFields.count; index++) {
                const item = pastFields.itemAt(index)
                values[item.modelData.key] = item.editor.text
            }
            return values
        }

        function openForSelectedDay() {
            if (visible || win.controller.isToday || win.controller.dateIso < win.controller.periodStartIso)
                return
            targetIso = win.controller.dateIso
            targetDate = win.controller.dateText
            const values = win.pastEntryDrafts[targetIso] || {}
            delete win.pastEntryDrafts[targetIso]
            for (let index = 0; index < pastFields.count; index++) {
                const item = pastFields.itemAt(index)
                item.editor.text = values[item.modelData.key] || ""
            }
            weightProblem = win.controller.draftWeightError(draft())
            errorText = ""
            discardDraft = false
            x = Math.round(win.x + (win.width - width) / 2)
            y = Math.round(win.y + (win.height - height) / 2)
            show()
            pastFields.itemAt(0).editor.forceActiveFocus()
        }

        function save() {
            if (weightProblem)
                return
            const result = win.controller.savePastDraft(targetIso, draft())
            if (!result.ok) {
                errorText = result.message
                return
            }
            for (let index = 0; index < pastFields.count; index++) {
                const item = pastFields.itemAt(index)
                if (result.cleared.includes(item.modelData.key))
                    item.editor.clear()
            }
            close()
            win.showResult(result)
            operations.positionViewAtEnd()
        }

        onClosing: {
            const values = draft()
            if (!discardDraft && win.hasEntryValues(values))
                win.pastEntryDrafts[targetIso] = values
            else
                delete win.pastEntryDrafts[targetIso]
        }

        Shortcut {
            sequences: [StandardKey.Cancel]
            onActivated: pastEntryWindow.close()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: pastDateLabel.implicitHeight + 20
                radius: 11
                color: win.negativeBg
                LedgerText {
                    id: pastDateLabel
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    text: pastEntryWindow.targetDate
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    color: win.negative
                }
            }

            ScrollView {
                id: pastFieldsScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                contentHeight: pastGrid.implicitHeight
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                GridLayout {
                    id: pastGrid
                    width: pastFieldsScroll.availableWidth
                    columns: 4
                    uniformCellWidths: true
                    columnSpacing: 12
                    rowSpacing: 10

                    Repeater {
                        id: pastFields
                        model: win.controller.columns
                        delegate: ColumnLayout {
                            id: pastField
                            required property int index
                            required property var modelData
                            property alias editor: pastInput
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 3
                            LedgerText {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                text: qsTranslate("Dnevnik", pastField.modelData.label)
                                color: win.muted
                                font.pixelSize: 12
                                wrapMode: Text.Wrap
                            }
                            LedgerField {
                                id: pastInput
                                objectName: "pastEntry_" + pastField.modelData.key
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: 29
                                horizontalAlignment: pastField.modelData.number ? Text.AlignRight : Text.AlignLeft
                                Accessible.name: qsTranslate("Dnevnik", pastField.modelData.label)
                                color: win.ink
                                invalid: pastField.modelData.weight && text.trim() !== "" && Boolean(pastEntryWindow.weightProblem)
                                onTextChanged: {
                                    pastEntryWindow.errorText = ""
                                    if (pastField.modelData.weight || pastField.modelData.key === "marker")
                                        pastEntryWindow.weightProblem = win.controller.draftWeightError(pastEntryWindow.draft())
                                }
                                onAccepted: {
                                    if (pastField.modelData.key === "principal") {
                                        pastEntryWindow.save()
                                        return
                                    }
                                    const next = pastFields.itemAt(pastField.index + 1)
                                    if (next)
                                        next.editor.forceActiveFocus()
                                    else
                                        pastSaveButton.forceActiveFocus()
                                }
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                LedgerText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: pastEntryWindow.weightProblem || pastEntryWindow.errorText
                    color: win.warningColor
                }
                LedgerButton {
                    objectName: "cancelPastEntry"
                    text: qsTr("Отказ")
                    onClicked: {
                        pastEntryWindow.discardDraft = true
                        pastEntryWindow.close()
                    }
                }
                LedgerButton {
                    id: pastSaveButton
                    objectName: "savePastEntry"
                    text: qsTr("Запиши за %1").arg(win.shortDate(pastEntryWindow.targetIso))
                    primary: true
                    onClicked: pastEntryWindow.save()
                }
            }
        }
    }

    RoundedDialog {
        id: closeRevisionDialog
        objectName: "closeRevisionDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Нов период")
        width: 430
        onOpened: {
            closeRevisionError.text = ""
            revisionUsername.forceActiveFocus()
        }
        onClosed: {
            revisionUsername.clear()
            revisionPassword.clear()
        }

        function confirm() {
            const result = win.controller.closeRevision(revisionUsername.text, revisionPassword.text)
            if (!result.ok) {
                closeRevisionError.text = result.message
                return
            }
            close()
            for (let index = 0; index < entries.count; index++)
                entries.itemAt(index).editor.clear()
            win.clearSearchSelection()
            win.weightProblem = ""
            win.showStatus("")
            win.revisionReport = win.controller.revisionReport()
            win.revisionFeedback = result.message
        }

        contentItem: ColumnLayout {
            spacing: 10
            LedgerText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Операциите от периода ще се архивират преди изчистване. Касата и обобщението ще се запазят.")
            }
            LedgerText {
                Layout.fillWidth: true
                text: qsTr("Начална каса на новия период  ") + (win.revisionReport.carry || "")
                font.weight: Font.DemiBold
            }
            LedgerField {
                id: revisionUsername
                objectName: "revisionUsername"
                Layout.fillWidth: true
                placeholderText: qsTr("Име на администратора")
                maximumLength: 64
                onAccepted: revisionPassword.forceActiveFocus()
            }
            LedgerField {
                id: revisionPassword
                objectName: "revisionPassword"
                Layout.fillWidth: true
                placeholderText: qsTr("Парола на администратора")
                maximumLength: 512
                echoMode: TextInput.Password
                onAccepted: closeRevisionDialog.confirm()
            }
            LedgerText {
                id: closeRevisionError
                Layout.fillWidth: true
                visible: text.length > 0
                color: win.warningColor
                wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                LedgerButton { text: qsTr("Отказ"); onClicked: closeRevisionDialog.close() }
                LedgerButton {
                    objectName: "confirmCloseRevision"
                    text: qsTr("Нов период")
                    primary: true
                    onClicked: closeRevisionDialog.confirm()
                }
            }
        }
    }

    RoundedDialog {
        id: signOutDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Изход от профила")
        width: 390

        contentItem: ColumnLayout {
            spacing: 12
            LedgerText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Имаш незаписани полета. Запази ги преди изход или потвърди изхода.")
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                LedgerButton { text: qsTr("Назад"); onClicked: signOutDialog.close() }
                LedgerButton {
                    text: qsTr("Изход")
                    onClicked: {
                        signOutDialog.close()
                        win.signOutRequested()
                    }
                }
            }
        }
    }

    RoundedDialog {
        id: referencePricesDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Цени")
        width: Math.min(390, win.width - 32)
        property string errorText: ""

        onOpened: {
            errorText = ""
            for (let index = 0; index < referenceInputs.count; index++) {
                const item = referenceInputs.itemAt(index)
                item.editor.text = win.savedReferencePrices[item.modelData.key] || ""
            }
            referenceInputs.itemAt(0).editor.forceActiveFocus()
        }

        function save() {
            const prices = {}
            for (let index = 0; index < referenceInputs.count; index++) {
                const item = referenceInputs.itemAt(index)
                prices[item.modelData.key] = item.editor.text
            }
            errorText = win.preferences.setReferencePrices(prices)
            if (!errorText)
                close()
        }

        contentItem: ColumnLayout {
            spacing: 9
            Repeater {
                id: referenceInputs
                model: win.referencePriceFields
                delegate: RowLayout {
                    id: priceInput
                    required property var modelData
                    property alias editor: field
                    Layout.fillWidth: true
                    LedgerText {
                        Layout.preferredWidth: 106
                        text: priceInput.modelData.label
                    }
                    LedgerField {
                        id: field
                        objectName: "referencePriceInput_" + priceInput.modelData.key
                        Layout.fillWidth: true
                        Accessible.name: priceInput.modelData.label
                        onAccepted: referencePricesDialog.save()
                    }
                }
            }
            LedgerText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: referencePricesDialog.errorText
                color: win.warningColor
                wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                LedgerButton { text: qsTr("Отказ"); onClicked: referencePricesDialog.close() }
                LedgerButton {
                    objectName: "saveReferencePrices"
                    text: qsTr("Запази")
                    primary: true
                    onClicked: referencePricesDialog.save()
                }
            }
        }
    }

    RoundedDialog {
        id: updatesDialog
        objectName: "updatesDialog"
        anchors.centerIn: Overlay.overlay
        modal: true
        title: win.updates.supported ? qsTr("Обновяване") : qsTr("За „Дневник“")
        width: 390

        contentItem: ColumnLayout {
            spacing: 12
            LedgerText { text: win.preferences ? qsTr("Версия ") + win.preferences.version : ""; color: win.muted }
            ColumnLayout {
                Layout.fillWidth: true
                visible: win.updates.supported
                spacing: 7
                LedgerButton {
                    text: win.updates.ready ? qsTr("Инсталирай обновяването") : qsTr("Провери за обновяване")
                    enabled: !win.updates.busy
                    primary: win.updates.ready
                    onClicked: {
                        if (win.updates.ready)
                            installUpdateDialog.open()
                        else
                            win.updates.check()
                    }
                }
                LedgerText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    wrapMode: Text.WordWrap
                    text: win.updates.message
                }
            }
            LedgerButton {
                Layout.alignment: Qt.AlignRight
                text: qsTr("Затвори")
                onClicked: updatesDialog.close()
            }
        }
    }

    RoundedDialog {
        id: installUpdateDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Инсталиране на обновяване")
        width: 390

        contentItem: ColumnLayout {
            spacing: 12
            LedgerText {
                text: qsTr("Запази въведените операции, преди да продължиш. Инсталаторът ще направи архив, а след обновяването „Дневник“ ще се отвори отново.")
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                LedgerButton { text: qsTr("Отказ"); onClicked: installUpdateDialog.close() }
                LedgerButton {
                    text: qsTr("Обнови и отвори отново")
                    primary: true
                    onClicked: {
                        installUpdateDialog.close()
                        if (win.updates.install())
                            Qt.quit()
                    }
                }
            }
        }
    }

    NumberSearch {
        id: numberSearch
        anchors.centerIn: Overlay.overlay
        controller: win.controller
        tones: ({
            surface: win.paper, text: win.ink, muted: win.muted, line: win.line,
            accent: win.accent, selection: win.actionFill, onAccent: win.accentText,
            hover: win.positiveBg, alternate: win.alternate
        })
        onMatchChosen: match => win.openMatch(match)
    }

    RoundedDialog {
        id: editDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        width: Math.min(460, win.width - 32)
        property var fields: []
        property string initialField: ""
        property string operationDate: ""
        property string operationIso: ""
        readonly property bool administratorRequired: operationIso !== "" && operationIso < win.controller.todayIso
        property string weightProblem: ""
        property string errorText: ""

        onOpened: {
            weightProblem = win.controller.draftWeightError(draft())
            const index = fields.findIndex(field => field.key === initialField)
            if (index < 0)
                return
            const editor = editFields.itemAt(index).editor
            editor.forceActiveFocus()
            const separator = editor.text.indexOf(" ")
            if (separator > 0 && /^[0-9]/.test(editor.text))
                editor.select(0, separator)
            else
                editor.selectAll()
        }
        onClosed: pastEditPassword.clear()

        function draft() {
            const values = {}
            for (let index = 0; index < editFields.count; index++) {
                const editor = editFields.itemAt(index)
                if (editor)
                    values[editor.modelData.key] = editor.editor.text
            }
            return values
        }
        function saveChanges() {
            if (weightProblem)
                return
            const result = win.controller.saveEdit(draft(), pastEditPassword.text)
            pastEditPassword.clear()
            if (!result.ok) {
                errorText = result.message
                if (result.authorizationRequired && pastEditPassword.visible)
                    pastEditPassword.forceActiveFocus()
                return
            }
            close()
            win.showResult(result)
        }

        contentItem: ColumnLayout {
            spacing: 6
            LedgerText { text: editDialog.operationDate; color: win.muted }
            Repeater {
                id: editFields
                model: editDialog.fields
                delegate: RowLayout {
                    id: editRow
                    required property var modelData
                    property alias editor: editInput
                    Layout.fillWidth: true
                    LedgerText { text: editRow.modelData.label; Layout.preferredWidth: 175; wrapMode: Text.Wrap }
                    LedgerField {
                        id: editInput
                        objectName: "edit_" + editRow.modelData.key
                        Layout.fillWidth: true
                        Accessible.name: editRow.modelData.label
                        text: editRow.modelData.text
                        color: win.ink
                        invalid: editRow.modelData.weight && text.trim() !== "" && editDialog.weightProblem !== ""
                        onTextChanged: {
                            editDialog.errorText = ""
                            if (editRow.modelData.weight || editRow.modelData.key === "marker")
                                editDialog.weightProblem = win.controller.draftWeightError(editDialog.draft())
                        }
                        onAccepted: editDialog.saveChanges()
                    }
                }
            }
            LedgerField {
                id: pastEditPassword
                objectName: "pastEditAdministratorPassword"
                Layout.fillWidth: true
                visible: editDialog.administratorRequired
                placeholderText: qsTr("Парола на администратора")
                echoMode: TextInput.Password
                maximumLength: 512
                onTextEdited: editDialog.errorText = ""
                onAccepted: editDialog.saveChanges()
            }
            LedgerText {
                objectName: "editWeightWarning"
                Layout.fillWidth: true
                text: editDialog.weightProblem || editDialog.errorText
                color: win.warningColor
                wrapMode: Text.WordWrap
                visible: text !== ""
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                LedgerButton { text: qsTr("Отказ"); onClicked: editDialog.close() }
                LedgerButton {
                    objectName: "saveOperationEdit"
                    text: qsTr("Запиши")
                    primary: true
                    onClicked: editDialog.saveChanges()
                }
            }
        }
    }

    NativeDialogs.FileDialog {
        id: backupPicker
        title: qsTr("Създай архив на дневника")
        fileMode: NativeDialogs.FileDialog.SaveFile
        defaultSuffix: "sqlite3"
        options: NativeDialogs.FileDialog.DontConfirmOverwrite
        nameFilters: ["SQLite (*.sqlite3 *.sqlite)"]
        onAccepted: win.showResult(win.controller.createArchive(selectedFile))
    }
    NativeDialogs.FileDialog {
        id: restorePicker
        title: qsTr("Избери архив на дневника")
        nameFilters: ["SQLite (*.sqlite3 *.sqlite)", qsTr("Всички файлове (*)")]
        onAccepted: restoreConfirm.openFor(selectedFile)
    }
    RoundedDialog {
        id: restoreConfirm
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Възстановяване от архив")
        width: 430
        property url archive

        function openFor(file) {
            archive = file
            open()
        }

        function confirmRestore() {
            const result = win.controller.restoreArchive(archive, restoreUsername.text, restorePassword.text)
            if (!result.ok) {
                restoreError.text = result.message
                return
            }
            close()
            win.showResult(result)
            if (win.showingRevisions) {
                win.revisionReport = win.controller.revisionReport()
                win.revisionFeedback = result.message
            } else {
                navigationTabs.setCurrentIndex(0)
            }
        }

        onOpened: {
            restoreError.text = ""
            if (win.sessionEnabled)
                restoreUsername.forceActiveFocus()
        }
        onClosed: {
            restoreUsername.clear()
            restorePassword.clear()
        }
        contentItem: ColumnLayout {
            spacing: 10
            LedgerText {
                objectName: "restoreArchiveName"
                Layout.fillWidth: true
                text: decodeURIComponent(restoreConfirm.archive.toString().split("/").pop() || "")
                font.weight: Font.DemiBold
                wrapMode: Text.WrapAnywhere
            }
            LedgerText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Архивът ще замени операциите и историята на ревизиите. Преди възстановяването ще се запази копие на текущата база.")
            }
            LedgerField {
                id: restoreUsername
                objectName: "restoreAdministratorUsername"
                visible: win.sessionEnabled
                Layout.fillWidth: true
                placeholderText: qsTr("Име на администратора")
                maximumLength: 64
                onAccepted: restorePassword.forceActiveFocus()
            }
            LedgerField {
                id: restorePassword
                objectName: "restoreAdministratorPassword"
                visible: win.sessionEnabled
                Layout.fillWidth: true
                placeholderText: qsTr("Парола на администратора")
                echoMode: TextInput.Password
                maximumLength: 512
                onAccepted: restoreConfirm.confirmRestore()
            }
            LedgerText {
                id: restoreError
                visible: text.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: win.warningColor
            }
            RowLayout {
                Layout.fillWidth: true
                LedgerButton {
                    text: qsTr("Избери друг файл…")
                    quiet: true
                    onClicked: {
                        restoreConfirm.close()
                        win.chooseRestoreArchive()
                    }
                }
                Item { Layout.fillWidth: true }
                LedgerButton { text: qsTr("Отказ"); onClicked: restoreConfirm.close() }
                LedgerButton {
                    objectName: "confirmRestoreArchive"
                    text: qsTr("Възстанови")
                    primary: true
                    onClicked: restoreConfirm.confirmRestore()
                }
            }
        }
    }
}
