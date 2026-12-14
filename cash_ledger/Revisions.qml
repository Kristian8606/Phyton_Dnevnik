import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: view
    required property var report
    required property var tones
    required property bool canAuthorizePeriod
    property string feedback: ""
    signal closeRequested()
    spacing: 10

    readonly property var columns: [
        {key: "date", label: qsTr("Дата"), width: 130},
        {key: "profit", label: qsTr("Печалба (€)"), width: 109},
        {key: "sold_gold", label: qsTr("Прод. зл. (г)"), width: 106},
        {key: "sold_new_gold", label: qsTr("Прод. ново зл. (г)"), width: 127},
        {key: "sold_silver", label: qsTr("Прод. ср. (г)"), width: 106},
        {key: "sold_new_silver", label: qsTr("Прод. ново ср. (г)"), width: 128},
        {key: "income", label: qsTr("Приход (€)"), width: 110},
        {key: "cost", label: qsTr("Разход (€)"), width: 110},
        {key: "bought_gold", label: qsTr("Куп. зл. (€)"), width: 110},
        {key: "bought_silver", label: qsTr("Куп. ср. (€)"), width: 110},
        {key: "closing", label: qsTr("Каса в края (€)"), width: 123}
    ]
    readonly property real tableWidth: columns.reduce((total, column) => total + column.width, 0)
    readonly property int rowHeight: Math.ceil(rowMetrics.height) + 4
    FontMetrics { id: rowMetrics; font.pixelSize: 13 }

    component Cell: Rectangle {
        id: cell
        required property string value
        required property bool numeric
        property bool heading: false

        height: view.rowHeight + (heading ? 4 : 0)
        color: heading ? view.tones.header : "transparent"

        Rectangle {
            anchors.right: parent.right
            height: parent.height
            width: 1
            color: view.tones.line
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: view.tones.line
        }
        Label {
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 9
            text: cell.value
            color: view.tones.ink
            font.pixelSize: rowMetrics.font.pixelSize
            font.weight: cell.heading ? Font.DemiBold : Font.Normal
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            horizontalAlignment: cell.numeric ? Text.AlignRight : Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
        }
    }

    component RevisionRow: Row {
        id: line
        required property var values
        property bool current: false

        Repeater {
            model: view.columns
            Cell {
                required property var modelData
                objectName: line.current ? "revision_" + modelData.key : ""
                width: modelData.width + (table.contentWidth - view.tableWidth) / view.columns.length
                value: line.values[modelData.key] || ""
                numeric: modelData.key !== "date"
                color: line.current ? view.tones.alternate : "transparent"
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: qsTr("Ревизии")
            color: view.tones.ink
            font.pixelSize: 23
            font.weight: Font.DemiBold
        }
        Button {
            id: closeButton
            objectName: "closeRevisionButton"
            visible: view.canAuthorizePeriod
            enabled: Boolean(view.report.ok) && view.report.operationCount > 0
            text: qsTr("Нов период")
            padding: 9
            onClicked: view.closeRequested()
            contentItem: Label {
                text: closeButton.text
                color: closeButton.enabled ? view.tones.accentText : view.tones.ink
                font.weight: Font.DemiBold
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 10
                color: closeButton.enabled ? view.tones.accent : view.tones.header
                border.color: closeButton.activeFocus ? view.tones.ink : "transparent"
            }
        }
    }

    Label {
        Layout.fillWidth: true
        visible: text.length > 0
        text: view.report.message || view.feedback
        color: view.tones.ink
        wrapMode: Text.WordWrap
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: view.tones.paper
        border.color: view.tones.line

        Flickable {
            id: table
            anchors.fill: parent
            anchors.margins: 1
            clip: true
            contentWidth: Math.max(width, view.tableWidth)
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            ScrollBar.horizontal: ScrollBar {}

            ColumnLayout {
                width: table.contentWidth
                height: table.height
                spacing: 0

                Row {
                    Repeater {
                        model: view.columns
                        Cell {
                            required property var modelData
                            width: modelData.width + (table.contentWidth - view.tableWidth) / view.columns.length
                            heading: true
                            value: modelData.label
                            numeric: modelData.key !== "date"
                        }
                    }
                }
                Label {
                    Layout.leftMargin: 9
                    Layout.topMargin: 7
                    Layout.bottomMargin: 3
                    visible: Boolean(view.report.history && view.report.history.length)
                    text: qsTr("Приключени ревизии")
                    color: view.tones.ink
                    font.weight: Font.DemiBold
                }
                ListView {
                    objectName: "closedRevisionList"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: view.report.history || []
                    delegate: RevisionRow {
                        required property var modelData
                        values: modelData
                    }
                    footer: Column {
                        visible: Boolean(view.report.ok)
                        Label {
                            leftPadding: 9
                            topPadding: 5
                            bottomPadding: 3
                            text: qsTr("Текущ период")
                            color: view.tones.ink
                            font.weight: Font.DemiBold
                        }
                        RevisionRow {
                            visible: parent.visible
                            current: true
                            values: view.report.row || ({})
                        }
                    }
                    ScrollBar.vertical: ScrollBar {}
                }
            }
        }
    }
}
