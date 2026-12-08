import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCharts
import DashboardEnv

// Kích nổ - đồ thị realtime.
//  - Mỗi gói ADC7928 (msgid 40) -> 1 điểm (giá trị tức thời, V, âm). Backend
//    (DashboardManager::addKichNoSample) phát kichNoSampleAdded(x, v), ở đây
//    vẽ thêm từng điểm (không dựng lại cả đồ thị).
//  - Đỉnh = giá trị ÂM NHẤT bắt được (peak-hold phần mềm, C++). Hiển thị: số
//    đỉnh + giờ trên header, đường ngang nét đứt ở mức đỉnh, chấm đỏ tại điểm
//    đỉnh. Rê chuột lên đồ thị: hiện giá trị + giờ điểm gần nhất, gần chấm
//    đỉnh thì hiện "Đỉnh".
//  - F5 xoá đỉnh (đồ thị giữ nguyên). "ĐẶT LẠI" = reset hệ thống (có hỏi lại).
//
//  ┌──────────────────────────────────┐
//  │ Kích nổ                 [ -12.3V]│  giá trị hiện tại
//  │ ● Đỉnh: -98.40 V   lúc 14:32:05  │
//  │  (đồ thị realtime, 60 s gần nhất)│
//  │ Cập nhật 14:32:09       F5: xoá đỉnh│
//  │ [           ĐẶT LẠI             ]│
//  └──────────────────────────────────┘
BoxWrap {
    id: panel
    implicitWidth: 220
    implicitHeight: 272

    // Cửa sổ hiển thị (giây) và số điểm tối đa giữ trên đồ thị.
    property real windowSec: 60
    property int  maxPoints: 600

    // Các điểm đang vẽ (cùng thứ tự với lineSeries), dùng để tìm điểm gần
    // chuột nhất và co giãn trục.
    property var pts: []
    // pts là mảng JS (push/splice không phát tín hiệu) -> 2 thuộc tính này
    // để các binding (nhãn, footer) tự cập nhật.
    property int  ptCount: 0
    property real lastX: 0
    // Điểm đang rê chuột: {x, y, isPeak} hoặc null.
    property var hover: null

    function fmtV(v) { return v.toFixed(2) + " V" }
    function clockOf(x) {
        var t0 = dashboard.kichNoT0Ms
        return t0 > 0 ? Qt.formatTime(new Date(t0 + x * 1000), "hh:mm:ss") : ""
    }

    function appendPoint(x, v) {
        lineSeries.append(x, v)
        pts.push({ x: x, y: v })
        // Bỏ điểm cũ ngoài cửa sổ thời gian / vượt số điểm tối đa.
        var drop = 0
        while (drop < pts.length - 1 &&
               (pts.length - drop > maxPoints || pts[drop].x < x - windowSec))
            drop++
        if (drop > 0) {
            lineSeries.removePoints(0, drop)
            pts.splice(0, drop)
        }
        ptCount = pts.length
        lastX = x
        updateAxes()
        // Trục vừa trượt -> toạ độ điểm đang rê chuột đổi, tính lại vị trí.
        if (hover) hover = { x: hover.x, y: hover.y, isPeak: hover.isPeak }
    }

    function reloadAll() {
        lineSeries.clear()
        pts = []
        var h = dashboard.kichNoHistory()
        for (var i = 0; i < h.length; i++) {
            lineSeries.append(h[i].x, h[i].y)
            pts.push({ x: h[i].x, y: h[i].y })
        }
        ptCount = pts.length
        lastX = ptCount > 0 ? pts[ptCount - 1].x : 0
        updateAxes()
    }

    function updateAxes() {
        var n = pts.length
        if (n === 0) {
            kAxisX.min = 0; kAxisX.max = windowSec
            kAxisY.min = -1; kAxisY.max = 0
            updatePeak()
            return
        }
        var xLast = pts[n - 1].x
        kAxisX.max = Math.max(xLast, windowSec * 0.05)
        kAxisX.min = kAxisX.max - windowSec

        // Trục Y luôn chứa 0 V và mức đỉnh (để đường đỉnh luôn nhìn thấy).
        var lo = 0, hi = 0
        for (var i = 0; i < n; i++) {
            if (pts[i].y < lo) lo = pts[i].y
            if (pts[i].y > hi) hi = pts[i].y
        }
        if (dashboard.kichNoHasPeak && dashboard.kichNoPeakVoltage < lo)
            lo = dashboard.kichNoPeakVoltage
        var span = hi - lo
        var pad = span > 1e-6 ? span * 0.12 : 1.0
        kAxisY.min = lo - pad
        kAxisY.max = hi + (hi > 0 ? pad : pad * 0.3)
        kAxisY.applyNiceNumbers()
        updatePeak()
    }

    function updatePeak() {
        peakLine.clear()
        peakMarker.clear()
        if (!dashboard.kichNoHasPeak)
            return
        var pv = dashboard.kichNoPeakVoltage
        peakLine.append(kAxisX.min, pv)
        peakLine.append(kAxisX.max, pv)
        // Chấm đỉnh chỉ vẽ khi điểm đỉnh còn trong cửa sổ đang hiển thị.
        if (dashboard.kichNoPeakX >= kAxisX.min)
            peakMarker.append(dashboard.kichNoPeakX, pv)
    }

    // Tìm điểm gần chuột nhất (theo trục X), ưu tiên chấm đỉnh nếu chuột ở gần.
    function updateHover(mx, my) {
        if (pts.length === 0) { hover = null; return }
        if (peakMarker.count > 0) {
            var pp = chart.mapToPosition(Qt.point(dashboard.kichNoPeakX, dashboard.kichNoPeakVoltage), lineSeries)
            if (Math.abs(pp.x - mx) <= 10 && Math.abs(pp.y - my) <= 10) {
                hover = { x: dashboard.kichNoPeakX, y: dashboard.kichNoPeakVoltage, isPeak: true }
                return
            }
        }
        var xv = chart.mapToValue(Qt.point(mx, my), lineSeries).x
        var lo = 0, hi = pts.length - 1
        while (hi - lo > 1) {
            var mid = (lo + hi) >> 1
            if (pts[mid].x < xv) lo = mid; else hi = mid
        }
        var best = Math.abs(pts[lo].x - xv) <= Math.abs(pts[hi].x - xv) ? pts[lo] : pts[hi]
        hover = { x: best.x, y: best.y, isPeak: false }
    }

    Component.onCompleted: reloadAll()

    // Connections không phải Item -> bọc trong Item (default property của
    // BoxWrap là list<Item>, giống Dialog ở cuối file).
    Item {
        Connections {
            target: dashboard
            function onKichNoSampleAdded(x, v) { panel.appendPoint(x, v) }
            function onKichNoPeakVoltageChanged() { panel.updateAxes() }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 4

        // ── Header: tiêu đề ......... [giá trị hiện tại] ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text {
                Layout.fillWidth: true
                text: qsTr("Kích nổ")
                elide: Text.ElideRight
                font.pixelSize: 15
                font.bold: true
                color: AppTheme.textDark
            }
            Rectangle {
                color: AppTheme.textDark
                radius: 4
                implicitWidth: Math.max(56, nowText.implicitWidth + 12)
                implicitHeight: 25
                Text {
                    id: nowText
                    anchors.centerIn: parent
                    text: dashboard.kichNoHasData ? dashboard.kichNoVoltage.toFixed(2) + "V" : "--"
                    color: AppTheme.textLight
                    font.family: "Seven Segment"
                    font.pointSize: 12
                }
            }
        }

        // ── Đỉnh đang giữ ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Rectangle {
                width: 8; height: 8; radius: 4
                color: AppTheme.brandRed
                opacity: dashboard.kichNoHasPeak ? 1.0 : 0.3
            }
            Text {
                text: qsTr("Đỉnh:")
                font.pixelSize: 11
                color: AppTheme.textMuted
            }
            Text {
                text: dashboard.kichNoHasPeak ? panel.fmtV(dashboard.kichNoPeakVoltage) : "--"
                font.pixelSize: 14
                font.bold: true
                color: dashboard.kichNoHasPeak ? AppTheme.brandRed : AppTheme.textMuted
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: dashboard.kichNoHasPeak
                text: qsTr("lúc %1").arg(dashboard.kichNoPeakTime)
                font.pixelSize: 10
                color: AppTheme.textMuted
            }
        }

        // ── Đồ thị realtime ──
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 60

            ChartView {
                id: chart
                anchors.fill: parent
                antialiasing: true
                legend.visible: false
                margins.top: 2
                margins.bottom: 2
                margins.left: 2
                margins.right: 2
                backgroundColor: "transparent"

                ValueAxis {
                    id: kAxisX
                    min: 0
                    max: 60
                    tickCount: 4
                    labelsVisible: false
                    gridLineColor: AppTheme.borderMuted
                }
                ValueAxis {
                    id: kAxisY
                    min: -1
                    max: 0
                    tickCount: 5
                    labelFormat: "%.0f"
                    labelsVisible: panel.ptCount > 0
                    labelsFont.pixelSize: 8
                    labelsColor: AppTheme.borderMuted
                    gridLineColor: AppTheme.borderMuted
                }

                LineSeries {
                    id: lineSeries
                    axisX: kAxisX
                    axisY: kAxisY
                    color: AppTheme.brandRed
                    width: 1.5
                }
                // Mức đỉnh: đường ngang nét đứt.
                LineSeries {
                    id: peakLine
                    axisX: kAxisX
                    axisY: kAxisY
                    color: AppTheme.warningNote
                    width: 1
                    style: Qt.DashLine
                }
                // Điểm đỉnh.
                ScatterSeries {
                    id: peakMarker
                    axisX: kAxisX
                    axisY: kAxisY
                    color: AppTheme.brandRed
                    borderColor: AppTheme.textLight
                    borderWidth: 2
                    markerSize: 11
                }
            }

            // Chưa có dữ liệu ADC.
            Text {
                anchors.centerIn: parent
                visible: panel.ptCount === 0
                text: qsTr("Chưa có dữ liệu ADC")
                font.pixelSize: 11
                color: AppTheme.textMuted
            }

            // ── Rê chuột: vạch dọc + chấm + tooltip ──
            MouseArea {
                id: hoverArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: (mouse) => panel.updateHover(mouse.x, mouse.y)
                onExited: panel.hover = null
            }

            Item {
                id: hoverLayer
                anchors.fill: parent
                visible: panel.hover !== null && hoverArea.containsMouse
                readonly property point pos: panel.hover
                    ? chart.mapToPosition(Qt.point(panel.hover.x, panel.hover.y), lineSeries)
                    : Qt.point(0, 0)

                Rectangle {
                    x: hoverLayer.pos.x
                    y: chart.plotArea.y
                    width: 1
                    height: chart.plotArea.height
                    color: AppTheme.textMuted
                    opacity: 0.6
                }
                Rectangle {
                    width: panel.hover && panel.hover.isPeak ? 13 : 8
                    height: width
                    radius: width / 2
                    x: hoverLayer.pos.x - width / 2
                    y: hoverLayer.pos.y - height / 2
                    color: AppTheme.brandRed
                    border.color: AppTheme.textLight
                    border.width: 2
                }
                Rectangle {
                    id: tip
                    radius: 4
                    color: AppTheme.textDark
                    opacity: 0.92
                    width: tipText.implicitWidth + 12
                    height: tipText.implicitHeight + 8
                    // Đặt tooltip bên trái/phải điểm sao cho không tràn khung.
                    x: hoverLayer.pos.x + 10 + width > hoverLayer.width
                       ? Math.max(0, hoverLayer.pos.x - 10 - width) : hoverLayer.pos.x + 10
                    y: Math.max(0, Math.min(hoverLayer.height - height, hoverLayer.pos.y - height - 6))
                    Text {
                        id: tipText
                        anchors.centerIn: parent
                        color: AppTheme.isDarkMode ? "#1D2939" : AppTheme.textLight
                        font.pixelSize: 10
                        text: !panel.hover ? ""
                            : (panel.hover.isPeak ? qsTr("Đỉnh: ") : "") + panel.fmtV(panel.hover.y)
                              + "\n" + panel.clockOf(panel.hover.x)
                    }
                }
            }
        }

        // ── Footer ──
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.pixelSize: 9
                color: AppTheme.textMuted
                text: panel.ptCount > 0
                      ? qsTr("Cập nhật %1").arg(panel.clockOf(panel.lastX))
                      : qsTr("Chờ gói ADC từ board")
            }
            Text {
                text: qsTr("F5: xoá đỉnh")
                font.pixelSize: 9
                color: AppTheme.textMuted
            }
        }

        Button {
            text: qsTr("ĐẶT LẠI")
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            // Đặt lại TẮT nguồn AC/DC, ATT về 0 dB, delay về 0 ns -> hỏi lại
            // trước, tránh cắt nguồn đang cấp chỉ vì 1 cú bấm nhầm.
            onClicked: resetConfirm.open()
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onClicked: parent.clicked()
                cursorShape: Qt.PointingHandCursor
            }
            background: Rectangle {
                color: parent.down ? AppTheme.brandRedPressed : AppTheme.brandRed
                radius: AppTheme.radiusControl
            }
            contentItem: Text {
                text: parent.text
                color: AppTheme.textLight
                font.bold: true
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    // Popup (không phải Item) không được làm con trực tiếp của BoxWrap
    // (default property là list<Item>) -> đặt trong 1 Item chứa.
    Item {
        Dialog {
            id: resetConfirm
            objectName: "resetConfirm"
            parent: Overlay.overlay
            anchors.centerIn: parent
            width: 380
            modal: true
            padding: 18
            topPadding: 14
            onAccepted: dashboard.resetSystem()

            background: Rectangle {
                color: AppTheme.elementBg
                radius: 10
                border.color: AppTheme.borderLight
            }
            header: Text {
                text: qsTr("Đặt lại hệ thống?")
                font.pixelSize: 15
                font.bold: true
                color: AppTheme.textDark
                leftPadding: 18
                topPadding: 16
            }
            contentItem: Text {
                wrapMode: Text.WordWrap
                color: AppTheme.textDark
                font.pixelSize: 12
                lineHeight: 1.2
                text: qsTr("Lệnh này sẽ TẮT ngõ ra nguồn AC và DC, đưa 3 ATT về 0 dB, giữ chậm về 0 ns và xoá đỉnh kích nổ đang giữ.")
            }
            footer: RowLayout {
                spacing: 10
                Item { Layout.fillWidth: true }
                Button {
                    id: cancelBtn
                    text: qsTr("Huỷ")
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 32
                    Layout.bottomMargin: 16
                    onClicked: resetConfirm.reject()
                    background: Rectangle {
                        radius: AppTheme.radiusControl
                        color: cancelBtn.down ? AppTheme.panelBgMuted : AppTheme.panelBg
                        border.color: AppTheme.borderLight
                    }
                    contentItem: Text {
                        text: cancelBtn.text
                        color: AppTheme.textDark
                        font.pixelSize: 12
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Button {
                    id: okBtn
                    text: qsTr("Đặt lại")
                    Layout.preferredWidth: 90
                    Layout.preferredHeight: 32
                    Layout.rightMargin: 18
                    Layout.bottomMargin: 16
                    onClicked: resetConfirm.accept()
                    background: Rectangle {
                        radius: AppTheme.radiusControl
                        color: okBtn.down ? AppTheme.brandRedPressed : AppTheme.brandRed
                    }
                    contentItem: Text {
                        text: okBtn.text
                        color: AppTheme.textLight
                        font.bold: true
                        font.pixelSize: 12
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }
}
