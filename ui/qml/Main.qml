import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

ApplicationWindow {
    id: root
    visible: false
    width: 1020
    height: 650
    color: "#0b0d13"
    flags: Qt.Window
    title: "Glass Music"

    property bool newPlaylistOpen: false
    property bool sidebarCollapsed: false
    property var ctxTrack: ({})
    property bool typingFocused: searchBox.activeFocus || cidInput.activeFocus || newPlInput.activeFocus

    Component.onCompleted: {
        if (music.miniMode) {
            root.width = 380
            root.height = 148
        }
    }

    Connections {
        target: music
        function onMiniModeChanged() {
            if (music.miniMode) {
                if (root.visibility === Window.Maximized || root.visibility === Window.FullScreen) {
                    root.showNormal()
                }
                root.width = 380
                root.height = 148
            } else {
                root.width = 1020
                root.height = 650
            }
        }
    }

    // ---- Global Keyboard Shortcuts ----
    Shortcut { sequence: "Space"; enabled: !root.typingFocused; onActivated: music.playPause() }
    Shortcut { sequence: "Left"; enabled: !root.typingFocused; onActivated: music.seekDelta(-5000) }
    Shortcut { sequence: "Right"; enabled: !root.typingFocused; onActivated: music.seekDelta(5000) }
    Shortcut { sequence: "Ctrl+Left"; enabled: !root.typingFocused; onActivated: music.prevTrack() }
    Shortcut { sequence: "Ctrl+Right"; enabled: !root.typingFocused; onActivated: music.nextTrack() }
    Shortcut { sequence: "L"; enabled: !root.typingFocused; onActivated: music.toggleLyrics() }
    Shortcut { sequence: "Q"; enabled: !root.typingFocused; onActivated: music.toggleQueue() }
    Shortcut { sequence: "H"; enabled: !root.typingFocused; onActivated: music.toggleLike() }
    Shortcut { sequence: "M"; enabled: !root.typingFocused; onActivated: music.toggleMini() }
    Shortcut { sequence: "S"; enabled: !root.typingFocused; onActivated: root.sidebarCollapsed = !root.sidebarCollapsed }
    Shortcut {
        sequence: "Ctrl+K"
        onActivated: {
            if (music.miniMode) music.toggleMini()
            music.setView("search")
            searchBox.forceActiveFocus()
        }
    }

    function openTrackMenu(track, item, mx, my) {
        root.ctxTrack = track || ({})
        var pt = item.mapToItem(shell, mx, my)
        trackMenu.x = Math.min(shell.width - trackMenu.implicitWidth - 12, Math.max(8, pt.x))
        trackMenu.y = Math.min(shell.height - trackMenu.implicitHeight - 12, Math.max(8, pt.y))
        trackMenu.open()
    }

    function sourceLabel() {
        if (music.source === "soloist") return "Soloist · Local"
        if (music.source === "api") return "Spotify Connect"
        if (music.source === "mpris-spotify") return "Spotify Local"
        if (music.source === "mpris") return "MPRIS"
        return "Offline"
    }

    function sourceColor() {
        if (music.source === "soloist" || music.source === "api" || music.source === "mpris-spotify") return "#30d158"
        if (music.source === "mpris") return "#0a84ff"
        return "#8e8e93"
    }

    readonly property bool isMaxed: root.visibility === Window.Maximized || root.visibility === Window.FullScreen
    readonly property bool sidePaneOpen: music.lyricsOpen || music.queueOpen

    Rectangle {
        id: shell
        anchors.fill: parent
        radius: 0
        clip: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.08, 0.09, 0.13, 0.90) }
            GradientStop { position: 1.0; color: Qt.rgba(0.05, 0.06, 0.09, 0.96) }
        }

        // Dynamic deeply blurred album-art backdrop (downsampled before blur for Apple Music–grade wash)
        Image {
            id: bgArtSrc
            width: 220
            height: 220
            visible: false
            layer.enabled: true
            source: music.artUrl
            sourceSize: Qt.size(220, 220)
            fillMode: Image.PreserveAspectCrop
            smooth: true
            asynchronous: true
        }
        MultiEffect {
            anchors.fill: parent
            anchors.margins: -28
            visible: !music.miniMode && music.artUrl.length > 0
            source: bgArtSrc
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            saturation: 0.55
            brightness: -0.26
            opacity: 0.72
        }
        Rectangle {
            anchors.fill: parent
            visible: !music.miniMode && music.artUrl.length > 0
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0.04, 0.05, 0.08, 0.40) }
                GradientStop { position: 0.5; color: Qt.rgba(0.04, 0.05, 0.08, 0.34) }
                GradientStop { position: 1.0; color: Qt.rgba(0.03, 0.04, 0.07, 0.62) }
            }
        }

        // Fallback ambient radial color wash when no cover art is loaded
        Canvas {
            id: fallbackGlow
            anchors.fill: parent
            visible: !music.miniMode && music.artUrl.length === 0
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var g1 = ctx.createRadialGradient(width * 0.72, height * 0.24, 10, width * 0.72, height * 0.24, width * 0.48)
                g1.addColorStop(0.0, "rgba(29, 185, 84, 0.22)")
                g1.addColorStop(0.55, "rgba(29, 185, 84, 0.06)")
                g1.addColorStop(1.0, "rgba(29, 185, 84, 0.0)")
                ctx.fillStyle = g1
                ctx.fillRect(0, 0, width, height)

                var g2 = ctx.createRadialGradient(width * 0.32, height * 0.82, 10, width * 0.32, height * 0.82, width * 0.44)
                g2.addColorStop(0.0, "rgba(94, 92, 230, 0.20)")
                g2.addColorStop(0.55, "rgba(94, 92, 230, 0.05)")
                g2.addColorStop(1.0, "rgba(94, 92, 230, 0.0)")
                ctx.fillStyle = g2
                ctx.fillRect(0, 0, width, height)
            }
        }

        // Film grain
        Rectangle { id: gMask; anchors.fill: parent; radius: 0; visible: false; layer.enabled: true; color: "#fff" }
        Image { id: gSrc; anchors.fill: parent; source: "qrc:/qt/qml/GlassMusic/assets/noise.png"; fillMode: Image.Tile; visible: false; layer.enabled: true; smooth: false }
        MultiEffect { anchors.fill: parent; source: gSrc; maskEnabled: true; maskSource: gMask; opacity: 0.024 }
        Rectangle { anchors.fill: parent; radius: 0; color: "transparent"; border.width: 0 }

        // ================= MINI PLAYER =================
        Item {
            visible: music.miniMode
            anchors.fill: parent
            anchors.margins: 14
            DragHandler { onActiveChanged: if (active) root.startSystemMove() }

            ColumnLayout {
                anchors.fill: parent
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 56; Layout.preferredHeight: 56; radius: 12
                        clip: true
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#1db954" }
                            GradientStop { position: 1.0; color: "#0d5b2b" }
                        }
                        Image { anchors.fill: parent; visible: music.artUrl.length > 0; source: music.artUrl; fillMode: Image.PreserveAspectCrop; smooth: true }
                        Text { anchors.centerIn: parent; visible: music.artUrl.length === 0; text: "♪"; color: Qt.rgba(1, 1, 1, 0.85); font.pixelSize: 24 }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: music.hasTrack ? music.title : "Nothing Playing"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 14; font.weight: Font.Bold }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: music.hasTrack ? music.artist : "Open Spotify to start"; color: Qt.rgba(1, 1, 1, 0.62); font.family: "Inter"; font.pixelSize: 12 }
                    }

                    Rectangle {
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 8
                        color: Qt.rgba(1, 1, 1, 0.12)
                        Text { anchors.centerIn: parent; text: "⤢"; color: "#fff"; font.pixelSize: 13 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleMini() }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    Text { text: music.formatMs(music.positionMs); color: Qt.rgba(1,1,1,0.52); font.family: "Inter"; font.pixelSize: 10 }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 4; radius: 2; color: Qt.rgba(1,1,1,0.16)
                        Rectangle { width: music.durationMs > 0 ? parent.width * Math.min(1, music.positionMs / music.durationMs) : 0; height: parent.height; radius: 2; color: "#30d158" }
                    }
                    Text { text: music.formatMs(music.durationMs); color: Qt.rgba(1,1,1,0.52); font.family: "Inter"; font.pixelSize: 10 }
                }

                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 22
                    Canvas {
                        width: 16; height: 16; anchors.verticalCenter: parent.verticalCenter; antialiasing: true
                        onPaint: {
                            var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#f5f5f7"
                            c.beginPath(); c.roundedRect(2, 2.5, 2.2, 11, 1, 1); c.fill()
                            c.beginPath(); c.moveTo(13.5, 2.5); c.lineTo(5.2, 8); c.lineTo(13.5, 13.5); c.closePath(); c.fill()
                        }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: music.prevTrack() }
                    }
                    Canvas {
                        width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter; antialiasing: true
                        property bool playing: music.playing
                        onPlayingChanged: requestPaint()
                        onPaint: {
                            var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#1db954"
                            if (playing) {
                                c.beginPath(); c.roundedRect(3.5, 2.5, 4.5, 15, 1.4, 1.4); c.fill()
                                c.beginPath(); c.roundedRect(12, 2.5, 4.5, 15, 1.4, 1.4); c.fill()
                            } else {
                                c.beginPath(); c.moveTo(5, 2.5); c.lineTo(17.5, 10); c.lineTo(5, 17.5); c.closePath(); c.fill()
                            }
                        }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: music.playPause() }
                    }
                    Canvas {
                        width: 16; height: 16; anchors.verticalCenter: parent.verticalCenter; antialiasing: true
                        onPaint: {
                            var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#f5f5f7"
                            c.beginPath(); c.moveTo(2.5, 2.5); c.lineTo(10.8, 8); c.lineTo(2.5, 13.5); c.closePath(); c.fill()
                            c.beginPath(); c.roundedRect(11.8, 2.5, 2.2, 11, 1, 1); c.fill()
                        }
                        MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: music.nextTrack() }
                    }
                }
            }
        }

        // ================= FULL LIQUID GLASS PLAYER =================
        RowLayout {
            visible: !music.miniMode
            anchors.fill: parent
            spacing: 0

            // -------- LEFT SIDEBAR --------
            Rectangle {
                visible: !root.sidebarCollapsed
                Layout.preferredWidth: 230
                Layout.fillHeight: true
                color: Qt.rgba(0.14, 0.16, 0.22, 0.36)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    Text {
                        text: "Glass Music"
                        color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 16; font.weight: Font.Bold
                        Layout.leftMargin: 6; Layout.topMargin: 8; Layout.bottomMargin: 6
                    }

                    Repeater {
                        model: [
                            { id: "home",     label: "Home",        icon: "⌂" },
                            { id: "now",      label: "Now Playing", icon: "♪" },
                            { id: "search",   label: "Search",      icon: "⌕" },
                            { id: "liked",    label: "Liked Songs", icon: "♥" },
                            { id: "queue",    label: "Queue",       icon: "≡" },
                            { id: "devices",  label: "Devices",     icon: "◉" },
                            { id: "settings", label: "Settings",    icon: "⚙" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; Layout.preferredHeight: 31; radius: 9
                            readonly property bool active: music.activeView === modelData.id
                            color: active ? Qt.rgba(0.11, 0.73, 0.33, 0.24) : (nm.containsMouse ? Qt.rgba(1,1,1,0.08) : "transparent")
                            border.width: active ? 1 : 0; border.color: Qt.rgba(0.19, 0.82, 0.35, 0.45)

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                Text { text: modelData.icon; color: active ? "#30d158" : Qt.rgba(1,1,1,0.68); font.pixelSize: 13; Layout.preferredWidth: 16; horizontalAlignment: Text.AlignHCenter }
                                Text { Layout.fillWidth: true; text: modelData.label; color: active ? "#fff" : Qt.rgba(1,1,1,0.84); font.family: "Inter"; font.pixelSize: 13; font.weight: active ? Font.DemiBold : Font.Normal }
                            }
                            MouseArea { id: nm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.setView(modelData.id) }
                        }
                    }

                    // Playlists header + New Playlist button
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.rightMargin: 2
                        Layout.topMargin: 8
                        Text {
                            Layout.fillWidth: true
                            text: "Playlists"
                            color: Qt.rgba(1, 1, 1, 0.42); font.family: "Inter"; font.pixelSize: 11; font.weight: Font.DemiBold
                        }
                        Rectangle {
                            width: 20; height: 20; radius: 6
                            color: newPlBtnM.containsMouse ? Qt.rgba(1,1,1,0.16) : Qt.rgba(1,1,1,0.07)
                            Text { anchors.centerIn: parent; text: "+"; color: "#f5f5f7"; font.pixelSize: 13; font.weight: Font.Medium }
                            MouseArea {
                                id: newPlBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    newPlInput.text = ""
                                    root.newPlaylistOpen = true
                                    newPlInput.forceActiveFocus()
                                }
                            }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 2
                        model: music.playlists
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width; height: 28; radius: 8
                            color: plm.containsMouse ? Qt.rgba(1,1,1,0.08) : "transparent"
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                                Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name || ""; color: Qt.rgba(1,1,1,0.82); font.family: "Inter"; font.pixelSize: 12 }
                                Text { text: modelData.total !== undefined ? String(modelData.total) : ""; color: Qt.rgba(1,1,1,0.38); font.family: "Inter"; font.pixelSize: 10 }
                            }
                            MouseArea { id: plm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.openPlaylist(modelData.id, modelData.name, modelData.uri || "") }
                        }
                    }

                    // Bottom status pill + Mini Player toggle
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 8
                            color: Qt.rgba(1, 1, 1, 0.08)
                            Row {
                                anchors.centerIn: parent; spacing: 6
                                Rectangle { width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter; color: root.sourceColor() }
                                Text { text: root.sourceLabel(); color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium }
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 32; Layout.preferredHeight: 28; radius: 8
                            color: Qt.rgba(1, 1, 1, 0.10)
                            Text { anchors.centerIn: parent; text: "↙"; color: "#f5f5f7"; font.pixelSize: 13 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleMini() }
                        }
                    }
                }
            }

            Rectangle { visible: !root.sidebarCollapsed; Layout.preferredWidth: 1; Layout.fillHeight: true; color: Qt.rgba(1, 1, 1, 0.10) }

            // -------- MAIN CONTENT AREA --------
            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 0

                // Drag strip / top header
                Item {
                    Layout.fillWidth: true; Layout.preferredHeight: 44
                    DragHandler { onActiveChanged: if (active) root.startSystemMove() }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 18; spacing: 10
                        // Minimal sidebar toggle (shortcut: S)
                        Rectangle {
                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 8
                            color: sbBtnM.containsMouse ? Qt.rgba(1,1,1,0.14) : (root.sidebarCollapsed ? Qt.rgba(1,1,1,0.08) : "transparent")
                            Canvas {
                                width: 15; height: 15; anchors.centerIn: parent; antialiasing: true
                                onPaint: {
                                    var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                    c.strokeStyle = "rgba(255,255,255,0.68)"; c.lineWidth = 1.4; c.lineJoin = "round"
                                    c.beginPath(); c.roundedRect(1.5, 2.5, 12, 10, 2, 2); c.stroke()
                                    c.beginPath(); c.moveTo(5.5, 2.5); c.lineTo(5.5, 12.5); c.stroke()
                                }
                            }
                            MouseArea {
                                id: sbBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.sidebarCollapsed = !root.sidebarCollapsed
                                ToolTip.visible: containsMouse; ToolTip.delay: 450
                                ToolTip.text: root.sidebarCollapsed ? "Show sidebar (S)" : "Hide sidebar (S)"
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: music.statusMessage
                            color: "#30d158"; font.family: "Inter"; font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                        // Sleep Timer active chip
                        Rectangle {
                            visible: music.sleepRemainingText.length > 0
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: sleepRow.implicitWidth + 16
                            radius: 12
                            color: Qt.rgba(0.37, 0.36, 0.90, 0.22)
                            border.width: 1; border.color: Qt.rgba(0.55, 0.54, 1.0, 0.45)
                            Row {
                                id: sleepRow; anchors.centerIn: parent; spacing: 5
                                Text { text: "☾"; color: "#bfbfff"; font.pixelSize: 11 }
                                Text { text: music.sleepRemainingText; color: "#e6e6ff"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.setSleepTimer(0) }
                        }
                        // Quality badge pill with live equalizer
                        Rectangle {
                            visible: music.hasTrack || music.deviceName.length > 0
                            Layout.preferredHeight: 24
                            Layout.preferredWidth: lossRow.implicitWidth + 18
                            radius: 12
                            color: Qt.rgba(0.11, 0.73, 0.33, 0.16)
                            border.width: 1; border.color: Qt.rgba(0.19, 0.82, 0.35, 0.42)
                            Row {
                                id: lossRow; anchors.centerIn: parent; spacing: 7
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2; height: 12
                                    Repeater {
                                        model: [
                                            { base: 4, peak: 10, dur: 460 },
                                            { base: 5, peak: 12, dur: 380 },
                                            { base: 3, peak: 9,  dur: 520 }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: 2; radius: 1; color: "#30d158"
                                            anchors.bottom: parent.bottom
                                            height: music.playing ? modelData.peak : modelData.base
                                            SequentialAnimation on height {
                                                running: music.playing && !music.miniMode
                                                loops: Animation.Infinite
                                                NumberAnimation { to: modelData.peak; duration: modelData.dur; easing.type: Easing.InOutSine }
                                                NumberAnimation { to: modelData.base; duration: modelData.dur; easing.type: Easing.InOutSine }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    text: music.qualityLabel.length > 0 ? music.qualityLabel : "Soloist · Official Engine"
                                    color: "#7ae594"; font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium
                                }
                            }
                        }
                    }
                }

                // ---- 0. HOME / LIBRARY OVERVIEW ----
                ScrollView {
                    visible: music.activeView === "home"
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    contentWidth: availableWidth

                    ColumnLayout {
                        width: parent.width - 44
                        x: 22; y: 6
                        spacing: 18

                        Text { text: "Your Library"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 22; font.weight: Font.Bold }

                        // Playlists cover-art grid
                        Text { text: "Playlists"; color: Qt.rgba(1,1,1,0.68); font.family: "Inter"; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 14
                            Repeater {
                                model: music.playlists.slice(0, 8)
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 152; height: 188; radius: 14
                                    color: plCardM.containsMouse ? Qt.rgba(1,1,1,0.12) : Qt.rgba(1,1,1,0.06)
                                    border.width: 1; border.color: Qt.rgba(1,1,1,0.10)
                                    ColumnLayout {
                                        anchors.fill: parent; anchors.margins: 10; spacing: 8
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 124; radius: 10; clip: true
                                            gradient: Gradient {
                                                GradientStop { position: 0.0; color: "#1d5e3a" }
                                                GradientStop { position: 1.0; color: "#1c1f35" }
                                            }
                                            Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                            Text { anchors.centerIn: parent; visible: !modelData.art_url; text: "♪"; color: Qt.rgba(1,1,1,0.65); font.pixelSize: 34 }
                                        }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Text { text: (modelData.total !== undefined ? modelData.total : 0) + " tracks"; color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 10 }
                                    }
                                    MouseArea { id: plCardM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.openPlaylist(modelData.id, modelData.name, modelData.uri || "") }
                                }
                            }
                        }

                        // Recently Played cards
                        Text {
                            visible: music.recentlyPlayed.length > 0
                            text: "Recently Played"
                            color: Qt.rgba(1,1,1,0.68); font.family: "Inter"; font.pixelSize: 14; font.weight: Font.DemiBold
                        }
                        Column {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: music.recentlyPlayed
                                delegate: Rectangle {
                                    id: rpRow
                                    required property var modelData
                                    width: parent.width; height: 48; radius: 10
                                    color: rpm.containsMouse ? Qt.rgba(1,1,1,0.09) : Qt.rgba(1,1,1,0.03)
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 14; spacing: 12
                                        Rectangle {
                                            Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 6; clip: true; color: Qt.rgba(1,1,1,0.10)
                                            Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                            Text { anchors.centerIn: parent; visible: !modelData.art_url; text: "♪"; color: Qt.rgba(1,1,1,0.5); font.pixelSize: 13 }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium }
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: (modelData.artist || "") + (modelData.album ? " · " + modelData.album : ""); color: Qt.rgba(1,1,1,0.54); font.family: "Inter"; font.pixelSize: 11 }
                                        }
                                        Text { text: music.formatMs(modelData.duration_ms || 0); color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 11 }
                                    }
                                    MouseArea {
                                        id: rpm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: function(m) {
                                            if (m.button === Qt.RightButton) root.openTrackMenu(modelData, rpRow, m.x, m.y)
                                            else music.playUri(modelData.uri || "")
                                        }
                                    }
                                }
                            }
                        }
                        Item { height: 24 }
                    }
                }

                // ---- 1. NOW PLAYING VIEW (responsive Apple Music fullscreen + inline Lyrics / Queue) ----
                Item {
                    id: nowView
                    visible: music.activeView === "now"
                    Layout.fillWidth: true; Layout.fillHeight: true

                    readonly property bool wide3Col: false
                    readonly property int sidePad: Math.round(Math.min(110, Math.max(28, width * 0.048)))
                    readonly property int artSize: root.sidePaneOpen
                        ? Math.round(Math.min(540, Math.max(210, Math.min(width * (wide3Col ? 0.25 : 0.30), height * 0.48))))
                        : Math.round(Math.min(520, Math.max(256, Math.min(width * 0.38, height * 0.48))))
                    readonly property int titlePx: Math.round(Math.min(38, Math.max(19, artSize * 0.078)))
                    readonly property int artistPx: Math.round(Math.min(20, Math.max(12, artSize * 0.041)))
                    readonly property int activeLyrPx: Math.round(Math.min(50, Math.max(24, height * 0.039)))
                    readonly property int inactiveLyrPx: Math.round(Math.min(36, Math.max(19, height * 0.029)))

                    RowLayout {
                        anchors.centerIn: parent
                        width: root.sidePaneOpen
                            ? Math.min(parent.width - nowView.sidePad * 2, 2240)
                            : Math.min(parent.width - 48, Math.max(660, nowView.artSize + 180))
                        height: parent.height
                        spacing: root.sidePaneOpen ? Math.round(Math.min(72, Math.max(28, parent.width * 0.030))) : 0

                        // Left / Centered Player Pane
                        Item {
                            Layout.fillHeight: true
                            Layout.fillWidth: !root.sidePaneOpen
                            Layout.preferredWidth: root.sidePaneOpen ? Math.max(320, Math.min(600, nowView.artSize + 40)) : -1

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: root.sidePaneOpen ? Math.min(parent.width, nowView.artSize + 24) : Math.min(parent.width - 40, Math.max(460, nowView.artSize + 96))
                                spacing: root.sidePaneOpen ? Math.round(Math.min(20, Math.max(12, nowView.height * 0.016))) : 16

                                // Click-to-switch Audio Visualizer (above album art, locked to exact art width)
                                // Styles: 0 = Dense Spectrum Bars + Mirror, 1 = Dot Matrix, 2 = Flowing Glass Wave
                                Item {
                                    id: waveViz
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: nowView.artSize
                                    Layout.minimumWidth: nowView.artSize
                                    Layout.maximumWidth: nowView.artSize
                                    Layout.preferredHeight: 38
                                    visible: music.hasTrack

                                    property int style: 0
                                    property real phase: 0.0
                                    property real amp: music.playing ? 1.0 : 0.14
                                    Behavior on amp { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

                                    Timer {
                                        interval: 33
                                        repeat: true
                                        running: music.hasTrack && !music.miniMode && music.activeView === "now" && (music.playing || waveViz.amp > 0.16)
                                        onTriggered: {
                                            waveViz.phase += music.playing ? 0.11 : 0.025
                                            waveCanvas.requestPaint()
                                        }
                                    }

                                    onWidthChanged: waveCanvas.requestPaint()
                                    onAmpChanged: waveCanvas.requestPaint()
                                    onStyleChanged: waveCanvas.requestPaint()

                                    Canvas {
                                        id: waveCanvas
                                        anchors.fill: parent
                                        antialiasing: true
                                        onPaint: {
                                            var c = getContext("2d")
                                            c.clearRect(0, 0, width, height)
                                            var w = width
                                            var h = height
                                            var p = waveViz.phase
                                            var a = waveViz.amp

                                            function energy(t) {
                                                var env = Math.pow(Math.sin(t * Math.PI), 0.75)
                                                var v = 0.45
                                                      + 0.30 * Math.sin(t * 14.0 + p * 1.4)
                                                      + 0.18 * Math.cos(t * 27.0 - p * 2.1)
                                                      + 0.14 * Math.sin(t * 9.0 - p * 0.9)
                                                return Math.max(0.08, Math.min(1.0, v)) * env * a
                                            }

                                            if (waveViz.style === 0) {
                                                // Dense rounded spectrum bars with soft bottom reflection
                                                var count = 36
                                                var gap = 3
                                                var barW = Math.max(2, (w - gap * (count - 1)) / count)
                                                var baseLine = h * 0.70
                                                var maxH = h * 0.64
                                                var grad = c.createLinearGradient(0, 0, 0, baseLine)
                                                grad.addColorStop(0.0, "rgba(255, 255, 255, 0.94)")
                                                grad.addColorStop(0.65, "rgba(255, 255, 255, 0.62)")
                                                grad.addColorStop(1.0, "rgba(48, 209, 88, 0.55)")
                                                for (var i = 0; i < count; ++i) {
                                                    var t = (i + 0.5) / count
                                                    var bh = Math.max(3, energy(t) * maxH)
                                                    var x = i * (barW + gap)
                                                    var r = Math.min(barW / 2, bh / 2)
                                                    c.fillStyle = grad
                                                    c.beginPath()
                                                    c.roundedRect(x, baseLine - bh, barW, bh, r, r)
                                                    c.fill()
                                                    // Subtle reflection below baseline
                                                    var rh = Math.max(2, bh * 0.28)
                                                    c.fillStyle = "rgba(255, 255, 255, 0.18)"
                                                    c.beginPath()
                                                    c.roundedRect(x, baseLine + 2, barW, rh, r, r)
                                                    c.fill()
                                                }
                                            } else if (waveViz.style === 1) {
                                                // LED Dot-Matrix EQ
                                                var cols = 28
                                                var rows = 6
                                                var stepX = w / cols
                                                var dotR = Math.max(1.5, Math.min(2.6, (stepX - 4) * 0.4))
                                                var rowGap = (h - 4) / rows
                                                for (var cx = 0; cx < cols; ++cx) {
                                                    var ct = (cx + 0.5) / cols
                                                    var lit = Math.max(1, Math.round(energy(ct) * rows))
                                                    var dx = cx * stepX + stepX * 0.5
                                                    for (var ry = 0; ry < lit; ++ry) {
                                                        var dy = h - 4 - ry * rowGap - rowGap * 0.5
                                                        var frac = ry / Math.max(1, rows - 1)
                                                        if (frac > 0.72) c.fillStyle = "rgba(255, 255, 255, 0.95)"
                                                        else if (frac > 0.35) c.fillStyle = "rgba(255, 255, 255, 0.68)"
                                                        else c.fillStyle = "rgba(48, 209, 88, 0.78)"
                                                        c.beginPath()
                                                        c.arc(dx, dy, dotR, 0, Math.PI * 2)
                                                        c.fill()
                                                    }
                                                }
                                            } else {
                                                // Flowing dual-wave Liquid Glass ribbon
                                                var mid = h * 0.5
                                                var maxA = (h * 0.40) * a
                                                function drawWave(freq, speed, scale, color, lineW) {
                                                    c.beginPath()
                                                    for (var wx = 0; wx <= w; wx += 3) {
                                                        var wt = wx / w
                                                        var env = Math.sin(wt * Math.PI); env = env * env
                                                        var wy = mid + Math.sin(wt * Math.PI * freq + p * speed) * maxA * scale * env
                                                                     + Math.sin(wt * Math.PI * (freq * 1.7) - p * speed * 0.7) * maxA * scale * 0.35 * env
                                                        if (wx === 0) c.moveTo(wx, wy)
                                                        else c.lineTo(wx, wy)
                                                    }
                                                    c.strokeStyle = color
                                                    c.lineWidth = lineW
                                                    c.lineCap = "round"
                                                    c.stroke()
                                                }
                                                drawWave(6.0, 0.85, 0.85, "rgba(255, 255, 255, 0.18)", 6.0)
                                                drawWave(8.5, -1.15, 0.72, "rgba(48, 209, 88, 0.48)", 2.2)
                                                drawWave(6.0, 1.0, 0.95, "rgba(255, 255, 255, 0.88)", 2.0)
                                            }
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: waveViz.style = (waveViz.style + 1) % 3
                                        ToolTip.visible: containsMouse
                                        ToolTip.delay: 400
                                        ToolTip.text: waveViz.style === 0 ? "Spectrum Bars (click to switch)" : (waveViz.style === 1 ? "Dot Matrix (click to switch)" : "Liquid Wave (click to switch)")
                                        hoverEnabled: true
                                    }
                                }

                                // Album art card
                                Item {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: nowView.artSize
                                    Layout.preferredHeight: nowView.artSize
                                    scale: music.playing ? 1.0 : 0.96
                                    Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.topMargin: 10
                                        anchors.bottomMargin: -10
                                        radius: 26
                                        color: Qt.rgba(0, 0, 0, 0.36)
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 24
                                        clip: true
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: "#1db954" }
                                            GradientStop { position: 0.55; color: "#184e3d" }
                                            GradientStop { position: 1.0; color: "#1f1d38" }
                                        }
                                        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.20)

                                        Rectangle { id: artMask; anchors.fill: parent; radius: 24; visible: false; layer.enabled: true; color: "#ffffff" }
                                        Image { id: artImg; anchors.fill: parent; visible: false; layer.enabled: true; source: music.artUrl; fillMode: Image.PreserveAspectCrop; smooth: true }
                                        MultiEffect { anchors.fill: parent; visible: music.artUrl.length > 0; source: artImg; maskEnabled: true; maskSource: artMask }
                                        Column {
                                            anchors.centerIn: parent
                                            visible: music.artUrl.length === 0
                                            spacing: 8
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "♫"; color: Qt.rgba(1,1,1,0.88); font.pixelSize: Math.round(nowView.artSize * 0.28) }
                                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: music.hasTrack ? music.album : "Spotify Connect"; color: Qt.rgba(1,1,1,0.68); font.family: "Inter"; font.pixelSize: 13 }
                                        }
                                    }
                                }

                                // Title + Artist + Lyrics + Queue + Heart
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 3
                                        Text {
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                            text: music.hasTrack ? music.title : "Nothing Playing"
                                            color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: nowView.titlePx; font.weight: Font.Bold
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: artistLbl.implicitHeight
                                            Text {
                                                id: artistLbl
                                                width: parent.width; elide: Text.ElideRight
                                                text: music.hasTrack ? (music.artist + (music.album.length > 0 ? "  ·  " + music.album : ""))
                                                    : (music.spotifyConnected ? "Play a track on any Spotify device" : "Start Spotify or connect your Web API account in Settings")
                                                color: (music.hasTrack && artistClickM.containsMouse) ? "#30d158" : Qt.rgba(1, 1, 1, 0.72)
                                                font.family: "Inter"; font.pixelSize: nowView.artistPx
                                                font.underline: music.hasTrack && artistClickM.containsMouse
                                                Behavior on color { ColorAnimation { duration: 120 } }
                                            }
                                            MouseArea {
                                                id: artistClickM
                                                anchors.fill: parent
                                                enabled: music.hasTrack && music.artist.length > 0
                                                hoverEnabled: true
                                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: music.openArtist(music.artistId, music.artist)
                                                ToolTip.visible: enabled && containsMouse
                                                ToolTip.delay: 450
                                                ToolTip.text: "View artist"
                                            }
                                        }
                                    }
                                    // Lyrics toggle button
                                    Rectangle {
                                        Layout.preferredWidth: root.sidePaneOpen ? 36 : 82
                                        Layout.preferredHeight: 36
                                        radius: 18
                                        color: music.lyricsOpen ? Qt.rgba(0.19, 0.82, 0.35, 0.30) : (lyrBtnM.containsMouse ? Qt.rgba(1,1,1,0.20) : Qt.rgba(1,1,1,0.12))
                                        border.width: 1; border.color: music.lyricsOpen ? "#30d158" : Qt.rgba(1,1,1,0.20)
                                        Row {
                                            anchors.centerIn: parent; spacing: 6
                                            Canvas {
                                                width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter
                                                property bool active: music.lyricsOpen
                                                onActiveChanged: requestPaint()
                                                onPaint: {
                                                    var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                                    c.strokeStyle = active ? "#30d158" : "#f5f5f7"; c.lineWidth = 1.4; c.lineCap = "round"; c.lineJoin = "round"
                                                    c.beginPath(); c.roundedRect(1.5, 1.5, 11, 8.5, 2.5, 2.5); c.stroke()
                                                    c.beginPath(); c.moveTo(4.0, 4.6); c.lineTo(10.0, 4.6); c.moveTo(4.0, 7.2); c.lineTo(8.2, 7.2); c.stroke()
                                                    c.beginPath(); c.moveTo(4.5, 10.0); c.lineTo(3.5, 12.6); c.lineTo(7.2, 10.0); c.stroke()
                                                }
                                            }
                                            Text { visible: !root.sidePaneOpen; anchors.verticalCenter: parent.verticalCenter; text: "Lyrics"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium }
                                        }
                                        MouseArea { id: lyrBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleLyrics() }
                                    }
                                    // Inline Queue Drawer toggle button
                                    Rectangle {
                                        Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 18
                                        color: music.queueOpen ? Qt.rgba(0.19, 0.82, 0.35, 0.30) : (qBtnM.containsMouse ? Qt.rgba(1,1,1,0.20) : Qt.rgba(1,1,1,0.12))
                                        border.width: 1; border.color: music.queueOpen ? "#30d158" : Qt.rgba(1,1,1,0.20)
                                        Text { anchors.centerIn: parent; text: "≡"; color: music.queueOpen ? "#30d158" : "#f5f5f7"; font.pixelSize: 17 }
                                        MouseArea { id: qBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleQueue() }
                                    }
                                    // Heart / Like toggle
                                    Rectangle {
                                        Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 18
                                        color: music.liked ? Qt.rgba(0.19, 0.82, 0.35, 0.24) : Qt.rgba(1,1,1,0.12)
                                        Text { anchors.centerIn: parent; text: music.liked ? "♥" : "♡"; color: music.liked ? "#30d158" : "#f5f5f7"; font.pixelSize: 17 }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleLike() }
                                    }
                                }

                                // Scrubber (click + smooth drag + hover thumb)
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Item {
                                        id: scrubTrack
                                        Layout.fillWidth: true; Layout.preferredHeight: 18
                                        property bool dragging: false
                                        property real dragFrac: 0.0
                                        readonly property real frac: dragging
                                            ? dragFrac
                                            : (music.durationMs > 0 ? Math.max(0.0, Math.min(1.0, music.positionMs / music.durationMs)) : 0.0)
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width; height: (scrubM.containsMouse || scrubTrack.dragging) ? 7 : 5; radius: height / 2; color: Qt.rgba(1, 1, 1, 0.20)
                                            Behavior on height { NumberAnimation { duration: 110 } }
                                            Rectangle {
                                                width: parent.width * scrubTrack.frac
                                                height: parent.height; radius: height / 2; color: "#1db954"
                                            }
                                            Rectangle {
                                                visible: scrubM.containsMouse || scrubTrack.dragging
                                                width: scrubTrack.dragging ? 14 : 12; height: width; radius: width / 2
                                                color: "#ffffff"
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: Math.max(0, Math.min(parent.width - width, parent.width * scrubTrack.frac - width / 2))
                                            }
                                        }
                                        MouseArea {
                                            id: scrubM
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onPressed: function(m) {
                                                if (music.durationMs <= 0) return
                                                scrubTrack.dragging = true
                                                scrubTrack.dragFrac = Math.max(0.0, Math.min(1.0, m.x / width))
                                            }
                                            onPositionChanged: function(m) {
                                                if (!scrubTrack.dragging) return
                                                scrubTrack.dragFrac = Math.max(0.0, Math.min(1.0, m.x / width))
                                            }
                                            onReleased: function(m) {
                                                if (!scrubTrack.dragging) return
                                                scrubTrack.dragging = false
                                                if (music.durationMs > 0) {
                                                    music.seekTo(Math.round(Math.max(0.0, Math.min(1.0, m.x / width)) * music.durationMs))
                                                }
                                            }
                                            onCanceled: scrubTrack.dragging = false
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: music.formatMs(scrubTrack.dragging ? Math.round(scrubTrack.dragFrac * music.durationMs) : music.positionMs); color: Qt.rgba(1,1,1,0.62); font.family: "Inter"; font.pixelSize: 12 }
                                        Item { Layout.fillWidth: true }
                                        Text { visible: !root.sidePaneOpen; text: music.deviceName; color: Qt.rgba(1,1,1,0.52); font.family: "Inter"; font.pixelSize: 12 }
                                        Item { Layout.fillWidth: true }
                                        Text { text: music.formatMs(music.durationMs); color: Qt.rgba(1,1,1,0.62); font.family: "Inter"; font.pixelSize: 12 }
                                    }
                                }

                                // Transport controls (crisp vector Canvas icons — no Windows color emoji)
                                Row {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: root.sidePaneOpen ? 18 : 26
                                    Rectangle {
                                        width: 34; height: 34; radius: 17; anchors.verticalCenter: parent.verticalCenter
                                        color: music.shuffle ? Qt.rgba(0.19,0.82,0.35,0.24) : (shufM.containsMouse ? Qt.rgba(1,1,1,0.10) : "transparent")
                                        Canvas {
                                            width: 16; height: 16; anchors.centerIn: parent; antialiasing: true
                                            property bool on: music.shuffle
                                            onOnChanged: requestPaint()
                                            onPaint: {
                                                var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                                c.strokeStyle = on ? "#30d158" : "rgba(255,255,255,0.72)"
                                                c.lineWidth = 1.6; c.lineCap = "round"; c.lineJoin = "round"
                                                c.beginPath(); c.moveTo(2, 4.5); c.lineTo(5.2, 4.5); c.lineTo(10.8, 11.5); c.lineTo(13.8, 11.5); c.stroke()
                                                c.beginPath(); c.moveTo(2, 11.5); c.lineTo(5.2, 11.5); c.lineTo(7.1, 9.1); c.stroke()
                                                c.beginPath(); c.moveTo(9.0, 6.8); c.lineTo(10.8, 4.5); c.lineTo(13.8, 4.5); c.stroke()
                                                c.beginPath(); c.moveTo(12, 2.7); c.lineTo(14.1, 4.5); c.lineTo(12, 6.3); c.stroke()
                                                c.beginPath(); c.moveTo(12, 9.7); c.lineTo(14.1, 11.5); c.lineTo(12, 13.3); c.stroke()
                                            }
                                        }
                                        MouseArea { id: shufM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleShuffle() }
                                    }
                                    Rectangle {
                                        width: 44; height: 44; radius: 22; anchors.verticalCenter: parent.verticalCenter
                                        color: prevM.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.14)
                                        Canvas {
                                            width: 18; height: 18; anchors.centerIn: parent; antialiasing: true
                                            onPaint: {
                                                var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#f5f5f7"
                                                c.beginPath(); c.roundedRect(2.2, 2.5, 2.4, 13, 1.1, 1.1); c.fill()
                                                c.beginPath(); c.moveTo(15.2, 2.8); c.lineTo(5.8, 9); c.lineTo(15.2, 15.2); c.closePath(); c.fill()
                                            }
                                        }
                                        MouseArea { id: prevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.prevTrack() }
                                    }
                                    Rectangle {
                                        width: 60; height: 60; radius: 30; anchors.verticalCenter: parent.verticalCenter
                                        color: playM.containsMouse ? "#25d061" : "#1db954"
                                        Canvas {
                                            width: 22; height: 22; anchors.centerIn: parent; antialiasing: true
                                            property bool playing: music.playing
                                            onPlayingChanged: requestPaint()
                                            onPaint: {
                                                var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#0b0f0c"
                                                if (playing) {
                                                    c.beginPath(); c.roundedRect(3.5, 2.5, 5.2, 17, 1.6, 1.6); c.fill()
                                                    c.beginPath(); c.roundedRect(13.3, 2.5, 5.2, 17, 1.6, 1.6); c.fill()
                                                } else {
                                                    c.beginPath(); c.moveTo(5.5, 2.5); c.lineTo(19, 11); c.lineTo(5.5, 19.5); c.closePath(); c.fill()
                                                }
                                            }
                                        }
                                        MouseArea { id: playM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.playPause() }
                                    }
                                    Rectangle {
                                        width: 44; height: 44; radius: 22; anchors.verticalCenter: parent.verticalCenter
                                        color: nextM.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.14)
                                        Canvas {
                                            width: 18; height: 18; anchors.centerIn: parent; antialiasing: true
                                            onPaint: {
                                                var c = getContext("2d"); c.clearRect(0, 0, width, height); c.fillStyle = "#f5f5f7"
                                                c.beginPath(); c.moveTo(2.8, 2.8); c.lineTo(12.2, 9); c.lineTo(2.8, 15.2); c.closePath(); c.fill()
                                                c.beginPath(); c.roundedRect(13.4, 2.5, 2.4, 13, 1.1, 1.1); c.fill()
                                            }
                                        }
                                        MouseArea { id: nextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.nextTrack() }
                                    }
                                    Rectangle {
                                        width: 34; height: 34; radius: 17; anchors.verticalCenter: parent.verticalCenter
                                        color: music.repeatMode !== "off" ? Qt.rgba(0.19,0.82,0.35,0.24) : (repM.containsMouse ? Qt.rgba(1,1,1,0.10) : "transparent")
                                        Canvas {
                                            width: 16; height: 16; anchors.centerIn: parent; antialiasing: true
                                            property string mode: music.repeatMode
                                            onModeChanged: requestPaint()
                                            onPaint: {
                                                var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                                var col = mode !== "off" ? "#30d158" : "rgba(255,255,255,0.72)"
                                                c.strokeStyle = col; c.lineWidth = 1.6; c.lineCap = "round"; c.lineJoin = "round"
                                                c.beginPath(); c.moveTo(2.5, 7.2); c.lineTo(2.5, 6); c.quadraticCurveTo(2.5, 4.2, 4.5, 4.2); c.lineTo(11.8, 4.2); c.stroke()
                                                c.beginPath(); c.moveTo(10.2, 2.4); c.lineTo(12.4, 4.2); c.lineTo(10.2, 6.0); c.stroke()
                                                c.beginPath(); c.moveTo(13.5, 8.8); c.lineTo(13.5, 10); c.quadraticCurveTo(13.5, 11.8, 11.5, 11.8); c.lineTo(4.2, 11.8); c.stroke()
                                                c.beginPath(); c.moveTo(5.8, 10.0); c.lineTo(3.6, 11.8); c.lineTo(5.8, 13.6); c.stroke()
                                                if (mode === "track") {
                                                    c.fillStyle = col; c.font = "bold 7px Inter, sans-serif"; c.textAlign = "center"; c.textBaseline = "middle"; c.fillText("1", 8, 8.2)
                                                }
                                            }
                                        }
                                        MouseArea { id: repM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.cycleRepeat() }
                                    }
                                }

                                // Volume bar (click + smooth drag + scroll wheel + mute toggle)
                                RowLayout {
                                    id: volRow
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: 340
                                    spacing: 10
                                    property int lastNonZeroVol: 50
                                    property int displayVol: volTrack.dragging ? volTrack.dragVol : music.volume
                                    Canvas {
                                        width: 18; height: 18; antialiasing: true
                                        property int vol: volRow.displayVol
                                        onVolChanged: requestPaint()
                                        onPaint: {
                                            var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                            c.fillStyle = volM.containsMouse ? "#ffffff" : "rgba(255,255,255,0.72)"
                                            c.beginPath(); c.moveTo(2.5, 6.8); c.lineTo(5.8, 6.8); c.lineTo(9.8, 3.4); c.lineTo(9.8, 14.6); c.lineTo(5.8, 11.2); c.lineTo(2.5, 11.2); c.closePath(); c.fill()
                                            c.strokeStyle = c.fillStyle; c.lineWidth = 1.4; c.lineCap = "round"
                                            if (vol === 0) {
                                                c.beginPath(); c.moveTo(12.2, 6.8); c.lineTo(16.0, 11.2); c.moveTo(16.0, 6.8); c.lineTo(12.2, 11.2); c.stroke()
                                            } else {
                                                c.beginPath(); c.arc(10.2, 9, 2.8, -0.75, 0.75); c.stroke()
                                                if (vol > 50) { c.beginPath(); c.arc(10.2, 9, 5.4, -0.75, 0.75); c.stroke() }
                                            }
                                        }
                                        MouseArea {
                                            id: volM
                                            anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (music.volume > 0) {
                                                    volRow.lastNonZeroVol = music.volume
                                                    music.setVolumeLevel(0)
                                                } else {
                                                    music.setVolumeLevel(volRow.lastNonZeroVol > 0 ? volRow.lastNonZeroVol : 50)
                                                }
                                            }
                                        }
                                    }
                                    Item {
                                        id: volTrack
                                        Layout.fillWidth: true; Layout.preferredHeight: 18
                                        property bool dragging: false
                                        property int dragVol: 0
                                        property int pendingVol: -1
                                        Timer {
                                            id: volThrottle
                                            interval: 120
                                            repeat: false
                                            onTriggered: {
                                                if (volTrack.pendingVol >= 0) {
                                                    music.setVolumeLevel(volTrack.pendingVol)
                                                    volTrack.pendingVol = -1
                                                }
                                            }
                                        }
                                        function setFromX(mx, commit) {
                                            var pct = Math.max(0, Math.min(100, Math.round((mx / Math.max(1, width)) * 100)))
                                            dragVol = pct
                                            if (commit) {
                                                volThrottle.stop()
                                                pendingVol = -1
                                                music.setVolumeLevel(pct)
                                            } else {
                                                pendingVol = pct
                                                if (!volThrottle.running) volThrottle.start()
                                            }
                                        }
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width; height: (volArea.containsMouse || volTrack.dragging) ? 7 : 5; radius: height / 2; color: Qt.rgba(1,1,1,0.20)
                                            Behavior on height { NumberAnimation { duration: 110 } }
                                            Rectangle {
                                                width: parent.width * (volRow.displayVol / 100.0)
                                                height: parent.height; radius: height / 2
                                                color: (volArea.containsMouse || volTrack.dragging) ? "#1db954" : "#f5f5f7"
                                            }
                                            Rectangle {
                                                visible: volArea.containsMouse || volTrack.dragging
                                                width: volTrack.dragging ? 14 : 12; height: width; radius: width / 2
                                                color: "#ffffff"
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: Math.max(0, Math.min(parent.width - width, parent.width * (volRow.displayVol / 100.0) - width / 2))
                                            }
                                        }
                                        MouseArea {
                                            id: volArea
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onPressed: function(m) {
                                                volTrack.dragging = true
                                                volTrack.setFromX(m.x, false)
                                            }
                                            onPositionChanged: function(m) {
                                                if (!volTrack.dragging) return
                                                volTrack.setFromX(m.x, false)
                                            }
                                            onReleased: function(m) {
                                                if (!volTrack.dragging) return
                                                volTrack.dragging = false
                                                volTrack.setFromX(m.x, true)
                                            }
                                            onCanceled: {
                                                volTrack.dragging = false
                                                volThrottle.stop()
                                                volTrack.pendingVol = -1
                                            }
                                            onWheel: function(w) {
                                                var delta = w.angleDelta.y > 0 ? 5 : -5
                                                music.setVolumeLevel(Math.max(0, Math.min(100, music.volume + delta)))
                                            }
                                        }
                                    }
                                    Text { text: volRow.displayVol + "%"; color: Qt.rgba(1,1,1,0.60); font.family: "Inter"; font.pixelSize: 12; Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight }
                                }
                            }
                        }

                        // Right Pane A: Apple Music–style animated Lyrics (+ Romaji toggle)
                        Item {
                            visible: music.lyricsOpen
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            Text {
                                anchors.centerIn: parent
                                visible: music.lyricsLoading || !music.lyricsFound
                                text: music.lyricsLoading ? "Loading synced lyrics…"
                                    : (!music.hasTrack ? "Play a track to see lyrics" : "No lyrics found for this track")
                                color: Qt.rgba(1, 1, 1, 0.56)
                                font.family: "Inter"; font.pixelSize: 18; font.weight: Font.Medium
                            }

                            ListView {
                                id: lyricsList
                                visible: music.lyricsFound && !music.lyricsLoading
                                anchors.fill: parent
                                anchors.topMargin: 16
                                anchors.bottomMargin: 44
                                clip: true
                                spacing: Math.round(Math.min(30, Math.max(18, nowView.height * 0.025)))
                                topMargin: Math.round(nowView.height * 0.14)
                                bottomMargin: Math.round(nowView.height * 0.24)
                                model: music.lyricsLines
                                property int curIdx: music.activeLyricIndex
                                onCurIdxChanged: {
                                    if (curIdx >= 0 && curIdx < count) {
                                        positionViewAtIndex(curIdx, ListView.Center)
                                    }
                                }
                                Behavior on contentY { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

                                delegate: Item {
                                    id: lyrRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool isActive: music.lyricsSynced && index === music.activeLyricIndex
                                    readonly property bool isPast: music.lyricsSynced && music.activeLyricIndex >= 0 && index < music.activeLyricIndex
                                    readonly property int dist: music.activeLyricIndex >= 0 ? Math.abs(index - music.activeLyricIndex) : 1
                                    readonly property string romajiStr: modelData.romaji || ""
                                    readonly property bool showSub: music.showRomaji && romajiStr.length > 0
                                    readonly property var timedWords: modelData.words || []
                                    readonly property bool hasWordTimes: timedWords.length > 0
                                    readonly property var words: {
                                        if (hasWordTimes) return timedWords
                                        var t = (modelData.text || "").trim()
                                        if (!t.length) return []
                                        return t.split(/\s+/)
                                    }
                                    function estWordWeight(w) {
                                        var s = String(w || "")
                                        if (!s.length) return 1.0
                                        // CJK characters carry ~2-3 syllables each; Latin words scale with vowel groups
                                        var cjk = (s.match(/[\u3040-\u30ff\u4e00-\u9faf\uac00-\ud7af]/g) || []).length
                                        var latin = s.replace(/[^a-zA-Z]/g, "")
                                        var syl = latin.length ? (latin.toLowerCase().match(/[aeiouy]+/g) || []).length : 0
                                        var base = Math.max(0.9, cjk * 1.9 + Math.max(syl * 1.15, latin.length * 0.28))
                                        // Add subtle breathing hold for trailing punctuation
                                        if (/[,.!?…;:\u3001\u3002]$/.test(s)) base += 1.1
                                        return base
                                    }
                                    readonly property var wordWeights: {
                                        if (hasWordTimes) return []
                                        var arr = []
                                        for (var i = 0; i < words.length; ++i) arr.push(estWordWeight(words[i]))
                                        return arr
                                    }
                                    readonly property real totalWeight: {
                                        if (hasWordTimes) return 1.0
                                        var n = 0.0
                                        for (var i = 0; i < wordWeights.length; ++i) n += wordWeights[i]
                                        return Math.max(1.0, n)
                                    }

                                    readonly property bool showIntroDots: music.isInstrumental && index === 0 && music.activeLyricIndex < 0
                                    readonly property bool showAfterDots: music.isInstrumental && index === music.activeLyricIndex

                                    width: lyricsList.width - 16
                                    height: (isActive ? activeFlow.implicitHeight + 10 : inactiveTxt.implicitHeight + 4)
                                          + (showSub ? romajiTxt.implicitHeight + 4 : 0)
                                          + (showIntroDots ? 44 : 0)
                                          + (showAfterDots ? 48 : 0)
                                    opacity: (isActive || showIntroDots || showAfterDots) ? 1.0
                                           : (dist === 1 ? (isPast ? 0.44 : 0.62)
                                           : (dist === 2 ? 0.34 : (dist === 3 ? 0.20 : 0.11)))
                                    scale: isActive ? 1.0 : 0.96
                                    transformOrigin: Item.Left
                                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                                    // Inline intro • • • dots
                                    Row {
                                        visible: lyrRow.showIntroDots
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.topMargin: 4
                                        spacing: 12
                                        Repeater {
                                            model: 3
                                            delegate: Rectangle {
                                                required property int index
                                                readonly property real fill: Math.max(0.0, Math.min(1.0, (music.instrumentalProgress - index / 3.0) * 3.0))
                                                width: 12; height: 12; radius: 6; color: "#ffffff"
                                                opacity: 0.26 + 0.74 * fill
                                                scale: (music.playing && fill > 0.05 && fill < 0.98) ? 1.24 : 1.0
                                                Behavior on opacity { NumberAnimation { duration: 180 } }
                                                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                            }
                                        }
                                    }

                                    Text {
                                        id: inactiveTxt
                                        visible: !lyrRow.isActive
                                        y: lyrRow.showIntroDots ? 40 : 0
                                        width: parent.width; wrapMode: Text.Wrap
                                        text: modelData.text || ""
                                        color: lyrHover.containsMouse ? Qt.rgba(1, 1, 1, 0.92) : "#f5f5f7"
                                        font.family: "Inter"; font.pixelSize: nowView.inactiveLyrPx; font.weight: Font.Bold
                                        Behavior on color { ColorAnimation { duration: 150 } }
                                    }

                                    Flow {
                                        id: activeFlow
                                        visible: lyrRow.isActive
                                        y: lyrRow.showIntroDots ? 40 : 0
                                        width: parent.width; spacing: lyrRow.hasWordTimes ? 0 : 10
                                        Repeater {
                                            model: lyrRow.words
                                            delegate: Item {
                                                required property var modelData
                                                required property int index
                                                readonly property string wText: lyrRow.hasWordTimes ? (modelData.text || "") : String(modelData)
                                                readonly property real wStart: {
                                                    if (lyrRow.hasWordTimes) return 0.0
                                                    var acc = 0.0; for (var i = 0; i < index; ++i) acc += lyrRow.wordWeights[i]; return acc / lyrRow.totalWeight
                                                }
                                                readonly property real wEnd: {
                                                    if (lyrRow.hasWordTimes) return 1.0
                                                    var acc = 0.0; for (var i = 0; i <= index; ++i) acc += lyrRow.wordWeights[i]; return acc / lyrRow.totalWeight
                                                }
                                                readonly property real rawFill: lyrRow.hasWordTimes
                                                    ? Math.max(0.0, Math.min(1.0, (music.lyricTimeMs - (modelData.time_ms || 0)) / Math.max(1, modelData.duration_ms || 1)))
                                                    : Math.max(0.0, Math.min(1.0, (music.activeLyricProgress - wStart) / Math.max(0.0001, wEnd - wStart)))
                                                readonly property real wordFill: rawFill
                                                readonly property bool singing: wordFill > 0.0 && wordFill < 1.0
                                                Text { id: wMeasure; visible: false; text: wText.replace(/ /g, "\u00a0"); font.family: "Inter"; font.pixelSize: nowView.activeLyrPx; font.weight: Font.ExtraBold }
                                                width: Math.min(wMeasure.implicitWidth, activeFlow.width); height: wBase.height
                                                Item {
                                                    width: parent.width; height: parent.height
                                                    y: singing ? -2.5 : 0
                                                    scale: singing ? (lyrRow.hasWordTimes ? 1.055 : 1.04) : 1.0
                                                    Behavior on y { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                                    Text { id: wBase; width: parent.width; wrapMode: Text.Wrap; text: wText; font.family: "Inter"; font.pixelSize: nowView.activeLyrPx; font.weight: Font.ExtraBold; color: Qt.rgba(1, 1, 1, 0.34) }
                                                    Item {
                                                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                                        width: parent.width * wordFill; clip: true
                                                        Text { width: wBase.width; wrapMode: Text.Wrap; text: wText; font.family: "Inter"; font.pixelSize: nowView.activeLyrPx; font.weight: Font.ExtraBold; color: singing ? "#e6ffed" : "#ffffff" }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Optional Romaji transliteration sub-line
                                    Text {
                                        id: romajiTxt
                                        visible: lyrRow.showSub
                                        y: (lyrRow.showIntroDots ? 40 : 0) + (lyrRow.isActive ? activeFlow.implicitHeight + 6 : inactiveTxt.implicitHeight + 2)
                                        width: parent.width; wrapMode: Text.Wrap
                                        text: lyrRow.romajiStr
                                        color: lyrRow.isActive ? Qt.rgba(0.48, 0.90, 0.58, 0.88) : Qt.rgba(1, 1, 1, 0.52)
                                        font.family: "Inter"; font.pixelSize: Math.max(12, Math.round(nowView.inactiveLyrPx * 0.52)); font.italic: true
                                    }

                                    // Inline interlude/outro • • • dots
                                    Row {
                                        visible: lyrRow.showAfterDots
                                        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                                        spacing: 12
                                        Repeater {
                                            model: 3
                                            delegate: Rectangle {
                                                required property int index
                                                readonly property real fill: Math.max(0.0, Math.min(1.0, (music.instrumentalProgress - index / 3.0) * 3.0))
                                                width: 12; height: 12; radius: 6; color: "#ffffff"
                                                opacity: 0.26 + 0.74 * fill
                                                scale: (music.playing && fill > 0.05 && fill < 0.98) ? 1.24 : 1.0
                                                Behavior on opacity { NumberAnimation { duration: 180 } }
                                                Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: lyrHover; anchors.fill: parent; hoverEnabled: true; enabled: music.lyricsSynced
                                        cursorShape: music.lyricsSynced ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: music.seekTo(modelData.time_ms || 0)
                                    }
                                }
                            }

                            // Minimal bottom-right Romaji toggle inside Lyrics pane
                            Rectangle {
                                visible: music.lyricsFound
                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: 12
                                height: 24; width: romLbl.implicitWidth + 16; radius: 12
                                color: music.showRomaji ? Qt.rgba(0.19, 0.82, 0.35, 0.28) : Qt.rgba(1, 1, 1, 0.08)
                                border.width: 1; border.color: music.showRomaji ? "#30d158" : Qt.rgba(1,1,1,0.12)
                                opacity: music.showRomaji || romHover.containsMouse ? 1.0 : 0.45
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                                Text { id: romLbl; anchors.centerIn: parent; text: "あ Romaji"; color: music.showRomaji ? "#7ae594" : Qt.rgba(1,1,1,0.78); font.family: "Inter"; font.pixelSize: 10; font.weight: Font.Medium }
                                MouseArea { id: romHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.toggleRomaji() }
                            }
                        }

                        // Right Pane B: Inline Up Next Queue Drawer (also auto-docks on wide >=1560px fullscreen!)
                        ColumnLayout {
                            visible: music.queueOpen || nowView.wide3Col
                            Layout.fillWidth: music.queueOpen
                            Layout.preferredWidth: music.queueOpen ? -1 : Math.round(Math.min(410, Math.max(320, nowView.width * 0.175)))
                            Layout.fillHeight: true
                            Layout.topMargin: nowView.wide3Col ? 56 : 24
                            Layout.bottomMargin: nowView.wide3Col ? 56 : 24
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: "Up Next"
                                    color: nowView.wide3Col ? Qt.rgba(1,1,1,0.88) : "#f5f5f7"
                                    font.family: "Inter"; font.pixelSize: nowView.wide3Col ? 17 : 22; font.weight: Font.Bold
                                }
                                Rectangle {
                                    Layout.preferredWidth: 68; Layout.preferredHeight: 26; radius: 8; color: Qt.rgba(1,1,1,0.12)
                                    Text { anchors.centerIn: parent; text: "Refresh"; color: "#fff"; font.family: "Inter"; font.pixelSize: 11 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.loadQueue() }
                                }
                            }

                            ListView {
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                                model: music.queueTracks
                                delegate: Rectangle {
                                    id: iqRow
                                    required property var modelData
                                    required property int index
                                    width: ListView.view.width; height: 50; radius: 10
                                    color: iqm.containsMouse ? Qt.rgba(1,1,1,0.10) : Qt.rgba(1,1,1,0.04)
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 14; spacing: 12
                                        Rectangle {
                                            Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 6; clip: true; color: Qt.rgba(1,1,1,0.10)
                                            Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                            Text { anchors.centerIn: parent; visible: !modelData.art_url; text: String(index + 1); color: Qt.rgba(1,1,1,0.5); font.pixelSize: 11 }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium }
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.artist || ""; color: Qt.rgba(1,1,1,0.56); font.family: "Inter"; font.pixelSize: 11 }
                                        }
                                        Text { text: music.formatMs(modelData.duration_ms || 0); color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 11 }
                                    }
                                    MouseArea {
                                        id: iqm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: function(m) {
                                            if (m.button === Qt.RightButton) root.openTrackMenu(modelData, iqRow, m.x, m.y)
                                            else music.playUri(modelData.uri || "")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- 2. SEARCH VIEW ----
                ColumnLayout {
                    visible: music.activeView === "search"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.margins: 22; spacing: 14

                    Text { text: "Search Spotify"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 22; font.weight: Font.Bold }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 12
                        color: Qt.rgba(1,1,1,0.09); border.width: 1; border.color: searchBox.activeFocus ? "#1db954" : Qt.rgba(1,1,1,0.14)
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 10; spacing: 8
                            Timer {
                                id: searchDebounce
                                interval: 320
                                repeat: false
                                onTriggered: music.search(searchBox.text)
                            }
                            TextInput {
                                id: searchBox; Layout.fillWidth: true; color: "#fff"; font.family: "Inter"; font.pixelSize: 13
                                onTextChanged: {
                                    if (text.trim().length === 0) {
                                        searchDebounce.stop()
                                        music.search("")
                                    } else {
                                        searchDebounce.restart()
                                    }
                                }
                                onAccepted: {
                                    searchDebounce.stop()
                                    music.search(text)
                                }
                                Text { visible: searchBox.text.length === 0; text: "Search tracks, artists, albums (Ctrl+K)…"; color: Qt.rgba(1,1,1,0.42); font.family: "Inter"; font.pixelSize: 13 }
                            }
                            Rectangle {
                                visible: searchBox.text.length > 0
                                Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 12
                                color: clearSearchM.containsMouse ? Qt.rgba(1,1,1,0.20) : Qt.rgba(1,1,1,0.10)
                                Text { anchors.centerIn: parent; text: "×"; color: "#f5f5f7"; font.pixelSize: 14 }
                                MouseArea {
                                    id: clearSearchM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { searchBox.text = ""; searchBox.forceActiveFocus() }
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 68; Layout.preferredHeight: 28; radius: 8; color: "#1db954"
                                Text { anchors.centerIn: parent; text: "Search"; color: "#0b0f0c"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { searchDebounce.stop(); music.search(searchBox.text) } }
                            }
                        }
                    }
                    // Matching Artists horizontal row
                    ColumnLayout {
                        visible: music.searchArtists.length > 0
                        Layout.fillWidth: true; spacing: 8
                        Text { text: "Artists"; color: Qt.rgba(1,1,1,0.72); font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold }
                        ListView {
                            Layout.fillWidth: true; Layout.preferredHeight: 112
                            orientation: ListView.Horizontal; spacing: 14; clip: true
                            model: music.searchArtists
                            delegate: Item {
                                required property var modelData
                                width: 88; height: 110
                                Column {
                                    anchors.centerIn: parent; spacing: 6
                                    Rectangle {
                                        width: 72; height: 72; radius: 36; clip: true
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        color: Qt.rgba(1,1,1,0.10)
                                        border.width: arM.containsMouse ? 2 : 1
                                        border.color: arM.containsMouse ? "#30d158" : Qt.rgba(1,1,1,0.16)
                                        Rectangle { id: saMask; anchors.fill: parent; radius: 36; visible: false; layer.enabled: true; color: "#fff" }
                                        Image { id: saImg; anchors.fill: parent; visible: false; layer.enabled: true; source: modelData.art_url || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                        MultiEffect { anchors.fill: parent; visible: Boolean(modelData.art_url); source: saImg; maskEnabled: true; maskSource: saMask }
                                        Text { anchors.centerIn: parent; visible: !Boolean(modelData.art_url); text: "♪"; color: Qt.rgba(1,1,1,0.55); font.pixelSize: 22 }
                                    }
                                    Text {
                                        width: 86; elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                                        text: modelData.name || ""
                                        color: arM.containsMouse ? "#30d158" : "#f5f5f7"
                                        font.family: "Inter"; font.pixelSize: 11; font.weight: Font.Medium
                                    }
                                }
                                MouseArea {
                                    id: arM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: music.openArtist(modelData.id || "", modelData.name || "")
                                }
                            }
                        }
                    }
                    Text {
                        visible: music.searchTracks.length > 0 && music.searchArtists.length > 0
                        text: "Tracks"; color: Qt.rgba(1,1,1,0.72); font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                        model: music.searchTracks
                        delegate: Rectangle {
                            id: srRow
                            required property var modelData
                            width: ListView.view.width; height: 48; radius: 10
                            color: sm.containsMouse ? Qt.rgba(1,1,1,0.09) : Qt.rgba(1,1,1,0.03)
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 14; spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 6; clip: true; color: Qt.rgba(1,1,1,0.10)
                                    Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: (modelData.artist || "") + (modelData.album ? " · " + modelData.album : ""); color: Qt.rgba(1,1,1,0.54); font.family: "Inter"; font.pixelSize: 11 }
                                }
                                Text { text: music.formatMs(modelData.duration_ms || 0); color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 11 }
                            }
                            MouseArea {
                                id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(m) {
                                    if (m.button === Qt.RightButton) root.openTrackMenu(modelData, srRow, m.x, m.y)
                                    else music.playUri(modelData.uri || "")
                                }
                            }
                        }
                    }
                }

                // ---- 2B. ARTIST VIEW ----
                ScrollView {
                    id: artistScroll
                    visible: music.activeView === "artist"
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true

                    ColumnLayout {
                        width: Math.max(520, artistScroll.availableWidth - 44)
                        x: 22; y: 12; spacing: 18

                        // Header card
                        Item {
                            Layout.fillWidth: true; Layout.preferredHeight: 112
                            Rectangle {
                                id: artistAvatar
                                width: 96; height: 96; radius: 48; clip: true
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(1,1,1,0.10); border.width: 1; border.color: Qt.rgba(1,1,1,0.20)
                                Rectangle { id: avMask; anchors.fill: parent; radius: 48; visible: false; layer.enabled: true; color: "#fff" }
                                Image { id: avImg; anchors.fill: parent; visible: false; layer.enabled: true; source: music.artistPageArt; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                MultiEffect { anchors.fill: parent; visible: music.artistPageArt.length > 0; source: avImg; maskEnabled: true; maskSource: avMask }
                                Text { anchors.centerIn: parent; visible: music.artistPageArt.length === 0; text: "♪"; color: Qt.rgba(1,1,1,0.65); font.pixelSize: 32 }
                            }
                            ColumnLayout {
                                anchors.left: artistAvatar.right; anchors.leftMargin: 18
                                anchors.right: openSpBtn.left; anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Text { text: "ARTIST"; color: "#30d158"; font.family: "Inter"; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 1.4 }
                                Text { Layout.fillWidth: true; elide: Text.ElideRight; text: music.artistPageName || "Artist"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 28; font.weight: Font.Bold }
                                Text {
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                    visible: music.artistPageMeta.length > 0 || music.artistLoading
                                    text: music.artistLoading ? "Loading artist…" : music.artistPageMeta
                                    color: Qt.rgba(1,1,1,0.62); font.family: "Inter"; font.pixelSize: 12
                                }
                            }
                            Rectangle {
                                id: openSpBtn
                                visible: music.artistPageUri.length > 0
                                width: 128; height: 32; radius: 16
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                color: osM.containsMouse ? "#25d061" : "#1db954"
                                Text { anchors.centerIn: parent; text: "Open in Spotify"; color: "#0b0f0c"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                MouseArea { id: osM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.openExternalSpotify(music.artistPageUri) }
                            }
                        }

                        // Tracks section
                        ColumnLayout {
                            visible: music.artistPageTracks.length > 0
                            Layout.fillWidth: true; spacing: 6
                            Text { text: "Tracks"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 16; font.weight: Font.Bold }
                            Repeater {
                                model: music.artistPageTracks
                                delegate: Rectangle {
                                    id: atRow
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true; Layout.preferredHeight: 52; radius: 10
                                    color: atm.containsMouse ? Qt.rgba(1,1,1,0.09) : (index % 2 === 1 ? Qt.rgba(1,1,1,0.02) : "transparent")
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 14; spacing: 12
                                        Text { Layout.preferredWidth: 22; text: String(index + 1); color: Qt.rgba(1,1,1,0.40); font.family: "Inter"; font.pixelSize: 11; horizontalAlignment: Text.AlignRight }
                                        Rectangle {
                                            Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 7; clip: true; color: Qt.rgba(1,1,1,0.10)
                                            Text { anchors.centerIn: parent; visible: !Boolean(modelData.art_url); text: "♪"; color: Qt.rgba(1,1,1,0.42); font.pixelSize: 14 }
                                            Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium }
                                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.album || modelData.artist || ""; color: Qt.rgba(1,1,1,0.54); font.family: "Inter"; font.pixelSize: 11 }
                                        }
                                        Text { text: music.formatMs(modelData.duration_ms || 0); color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 11 }
                                    }
                                    MouseArea {
                                        id: atm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: function(m) {
                                            if (m.button === Qt.RightButton) root.openTrackMenu(modelData, atRow, m.x, m.y)
                                            else music.playUri(modelData.uri || "")
                                        }
                                    }
                                }
                            }
                        }

                        // Albums & Singles section
                        ColumnLayout {
                            visible: music.artistPageAlbums.length > 0
                            Layout.fillWidth: true; spacing: 10
                            Text { text: "Albums & Singles"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 16; font.weight: Font.Bold }
                            Flow {
                                Layout.fillWidth: true; spacing: 14
                                Repeater {
                                    model: music.artistPageAlbums
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: 148; height: 192; radius: 12
                                        color: albM.containsMouse ? Qt.rgba(1,1,1,0.10) : Qt.rgba(1,1,1,0.04)
                                        border.width: 1; border.color: albM.containsMouse ? Qt.rgba(0.19,0.82,0.35,0.45) : Qt.rgba(1,1,1,0.06)
                                        Column {
                                            anchors.fill: parent; anchors.margins: 10; spacing: 7
                                            Rectangle {
                                                width: 128; height: 128; radius: 8; clip: true; color: Qt.rgba(1,1,1,0.08)
                                                Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                                Text { anchors.centerIn: parent; visible: !Boolean(modelData.art_url); text: "♪"; color: Qt.rgba(1,1,1,0.5); font.pixelSize: 28 }
                                            }
                                            Text { width: 128; elide: Text.ElideRight; text: modelData.name || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                            Text { width: 128; elide: Text.ElideRight; text: (modelData.year || "") + (modelData.type ? " · " + modelData.type : ""); color: Qt.rgba(1,1,1,0.52); font.family: "Inter"; font.pixelSize: 10 }
                                        }
                                        MouseArea {
                                            id: albM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: music.playUri("", modelData.uri || "")
                                        }
                                    }
                                }
                            }
                        }

                        Item { height: 24 }
                    }
                }

                // ---- 3. LIKED / PLAYLIST / QUEUE VIEW ----
                ColumnLayout {
                    visible: music.activeView === "liked" || music.activeView === "playlist" || music.activeView === "queue"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.margins: 22; spacing: 14

                    Text {
                        text: music.activeView === "queue" ? "Up Next" : (music.activeView === "liked" ? "Liked Songs" : music.currentListTitle)
                        color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 22; font.weight: Font.Bold
                    }
                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                        model: music.activeView === "queue" ? music.queueTracks : music.currentTracks
                        delegate: Rectangle {
                            id: trRow
                            required property var modelData
                            required property int index
                            width: ListView.view.width; height: 52; radius: 10
                            color: tm.containsMouse ? Qt.rgba(1,1,1,0.09) : (index % 2 === 1 ? Qt.rgba(1,1,1,0.02) : "transparent")
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 14; spacing: 12
                                Text { Layout.preferredWidth: 22; text: String(index + 1); color: Qt.rgba(1,1,1,0.40); font.family: "Inter"; font.pixelSize: 11; horizontalAlignment: Text.AlignRight }
                                Rectangle {
                                    Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 7; clip: true
                                    color: Qt.rgba(1,1,1,0.10)
                                    Text { anchors.centerIn: parent; visible: !Boolean(modelData.art_url); text: "♪"; color: Qt.rgba(1,1,1,0.42); font.pixelSize: 14 }
                                    Image { anchors.fill: parent; source: modelData.art_url || ""; visible: Boolean(modelData.art_url); fillMode: Image.PreserveAspectCrop; asynchronous: true; smooth: true }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.artist || ""; color: Qt.rgba(1,1,1,0.54); font.family: "Inter"; font.pixelSize: 11 }
                                }
                                Text { text: music.formatMs(modelData.duration_ms || 0); color: Qt.rgba(1,1,1,0.48); font.family: "Inter"; font.pixelSize: 11 }
                            }
                            MouseArea {
                                id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(m) {
                                    if (m.button === Qt.RightButton) root.openTrackMenu(modelData, trRow, m.x, m.y)
                                    else music.playUri(modelData.uri || "", music.activeView === "playlist" ? music.currentContextUri : "")
                                }
                            }
                        }
                    }
                }

                // ---- 4. DEVICES VIEW ----
                ColumnLayout {
                    visible: music.activeView === "devices"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.margins: 22; spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: "Spotify Connect Devices"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 22; font.weight: Font.Bold }
                        Rectangle {
                            Layout.preferredWidth: 74; Layout.preferredHeight: 28; radius: 8; color: Qt.rgba(1,1,1,0.12)
                            Text { anchors.centerIn: parent; text: "Refresh"; color: "#fff"; font.family: "Inter"; font.pixelSize: 12 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.loadDevices() }
                        }
                    }
                    Text {
                        text: "Transfer playback seamlessly between your desktop Lossless engine and your phone."
                        color: Qt.rgba(1,1,1,0.56); font.family: "Inter"; font.pixelSize: 12
                    }
                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                        model: music.devices
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width; height: 60; radius: 14
                            color: modelData.active ? Qt.rgba(0.11, 0.73, 0.33, 0.18) : Qt.rgba(1,1,1,0.06)
                            border.width: 1; border.color: modelData.active ? "#30d158" : Qt.rgba(1,1,1,0.10)
                            Item {
                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16
                                Canvas {
                                    id: devIcon
                                    width: 22; height: 22; antialiasing: true
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    property string dtype: modelData.type || "Computer"
                                    property bool act: Boolean(modelData.active)
                                    onDtypeChanged: requestPaint()
                                    onActChanged: requestPaint()
                                    onPaint: {
                                        var c = getContext("2d"); c.clearRect(0, 0, width, height)
                                        var col = act ? "#30d158" : "#f5f5f7"
                                        c.strokeStyle = col; c.fillStyle = col; c.lineWidth = 1.6; c.lineCap = "round"; c.lineJoin = "round"
                                        if (dtype === "Smartphone") {
                                            c.beginPath(); c.roundedRect(6, 2.5, 10, 17, 2.2, 2.2); c.stroke()
                                            c.beginPath(); c.arc(11, 16.3, 0.9, 0, Math.PI * 2); c.fill()
                                        } else if (dtype === "Speaker") {
                                            c.beginPath(); c.roundedRect(5, 2.5, 12, 17, 2.2, 2.2); c.stroke()
                                            c.beginPath(); c.arc(11, 7, 1.3, 0, Math.PI * 2); c.stroke()
                                            c.beginPath(); c.arc(11, 13.5, 3.2, 0, Math.PI * 2); c.stroke()
                                        } else {
                                            c.beginPath(); c.roundedRect(2.5, 4, 17, 11.5, 1.8, 1.8); c.stroke()
                                            c.beginPath(); c.moveTo(1.5, 17.5); c.lineTo(20.5, 17.5); c.stroke()
                                        }
                                    }
                                }
                                ColumnLayout {
                                    anchors.left: devIcon.right; anchors.leftMargin: 14
                                    anchors.right: switchBtn.visible ? switchBtn.left : parent.right; anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name || ""; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 14; font.weight: Font.DemiBold }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: (modelData.type || "Device") + (modelData.active ? "  ·  Active" : ""); color: modelData.active ? "#30d158" : Qt.rgba(1,1,1,0.52); font.family: "Inter"; font.pixelSize: 11 }
                                }
                                Rectangle {
                                    id: switchBtn
                                    visible: !modelData.active
                                    width: 82; height: 28; radius: 8; color: swM.containsMouse ? "#25d061" : "#1db954"
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: "Switch"; color: "#0b0f0c"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    MouseArea { id: swM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.transferDevice(modelData.id) }
                                }
                            }
                        }
                    }
                }

                // ---- 5. SETTINGS / OAUTH PKCE / NORMALIZATION / SLEEP TIMER ----
                ScrollView {
                    id: settingsScroll
                    visible: music.activeView === "settings"
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true

                    ColumnLayout {
                        width: Math.max(560, settingsScroll.availableWidth - 48)
                        anchors.left: parent.left; anchors.leftMargin: 24; anchors.top: parent.top; anchors.topMargin: 8
                        spacing: 12

                        Text { text: "Spotify Web API & Lossless Setup"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 22; font.weight: Font.Bold }

                        // Soloist 90-day expiry warning banner (< 7 days left)
                        Rectangle {
                            visible: music.expiryDays >= 0 && music.expiryDays < 7
                            Layout.fillWidth: true; Layout.preferredHeight: 54; radius: 12
                            color: Qt.rgba(1.0, 0.62, 0.04, 0.16)
                            border.width: 1; border.color: Qt.rgba(1.0, 0.72, 0.20, 0.55)
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 10
                                Text { text: "⚠"; color: "#ffd60a"; font.pixelSize: 16 }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Soloist API session expires in " + music.expiryDays + (music.expiryDays === 1 ? " day." : " days.") + " Run soloist setup-api-key to renew."
                                    color: "#ffe799"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium
                                }
                            }
                        }

                        // Connected summary card
                        Rectangle {
                            visible: music.spotifyConnected
                            Layout.fillWidth: true; Layout.preferredHeight: 82; radius: 14
                            color: Qt.rgba(0.11, 0.73, 0.33, 0.12); border.width: 1; border.color: Qt.rgba(0.19, 0.82, 0.35, 0.38)
                            Item {
                                anchors.fill: parent; anchors.margins: 16
                                Rectangle {
                                    id: connDot
                                    width: 12; height: 12; radius: 6; color: "#30d158"
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                }
                                ColumnLayout {
                                    anchors.left: connDot.right; anchors.leftMargin: 14
                                    anchors.right: disconnectBtn.left; anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: "Connected to Spotify Web API"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 15; font.weight: Font.Bold }
                                    Text {
                                        Layout.fillWidth: true; elide: Text.ElideRight
                                        text: music.clientId.length >= 8
                                            ? ("App ID: " + music.clientId.slice(0, 4) + "••••" + music.clientId.slice(-4) + "  ·  PKCE OAuth active")
                                            : "PKCE OAuth active"
                                        color: Qt.rgba(1,1,1,0.62); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                    }
                                }
                                Rectangle {
                                    id: disconnectBtn
                                    width: 106; height: 30; radius: 9; color: discM.containsMouse ? "#ff5b52" : "#ff453a"
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: "Disconnect"; color: "#fff"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    MouseArea { id: discM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: music.logout() }
                                }
                            }
                        }

                        // Connecting placeholder
                        Rectangle {
                            visible: !music.daemonConnected && !music.spotifyConnected
                            Layout.fillWidth: true; Layout.preferredHeight: 68; radius: 14
                            color: Qt.rgba(1,1,1,0.06); border.width: 1; border.color: Qt.rgba(1,1,1,0.12)
                            Text { anchors.centerIn: parent; text: "Checking Spotify connection…"; color: Qt.rgba(1,1,1,0.62); font.family: "Inter"; font.pixelSize: 13 }
                        }

                        // Setup card (only when signed out)
                        Rectangle {
                            visible: music.daemonConnected && !music.spotifyConnected
                            Layout.fillWidth: true; Layout.preferredHeight: 168; radius: 14
                            color: Qt.rgba(1,1,1,0.06); border.width: 1; border.color: Qt.rgba(1,1,1,0.12)
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 10
                                Text { text: "1. Personal Tier Client ID (PKCE — no client secret needed)"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 9
                                    color: Qt.rgba(0,0,0,0.32); border.width: 1; border.color: Qt.rgba(1,1,1,0.16)
                                    TextInput {
                                        id: cidInput
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: "#fff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        text: music.clientId
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { text: "Redirect URI: " + music.redirectUri; color: Qt.rgba(1,1,1,0.58); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Rectangle {
                                        Layout.preferredWidth: 64; Layout.preferredHeight: 26; radius: 7; color: Qt.rgba(1,1,1,0.12)
                                        Text { anchors.centerIn: parent; text: "Copy"; color: "#fff"; font.family: "Inter"; font.pixelSize: 11 }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.copyRedirectUri() }
                                    }
                                }
                                RowLayout {
                                    spacing: 10
                                    Rectangle {
                                        Layout.preferredWidth: 92; Layout.preferredHeight: 30; radius: 9; color: Qt.rgba(1,1,1,0.14)
                                        Text { anchors.centerIn: parent; text: "Save ID"; color: "#fff"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Medium }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.saveClientId(cidInput.text) }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 162; Layout.preferredHeight: 30; radius: 9; color: "#1db954"
                                        Text { anchors.centerIn: parent; text: music.authBusy ? "Waiting…" : "Connect Spotify"; color: "#0b0f0c"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Bold }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { music.saveClientId(cidInput.text); music.startAuth() } }
                                    }
                                    Text { text: music.authMessage; color: Qt.rgba(1,1,1,0.62); font.family: "Inter"; font.pixelSize: 11 }
                                }
                            }
                        }

                        // Playback Preferences: Sleep Timer + Soloist Volume Normalization
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 118; radius: 14
                            color: Qt.rgba(1,1,1,0.06); border.width: 1; border.color: Qt.rgba(1,1,1,0.12)
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 12
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { Layout.fillWidth: true; text: "Sleep Timer"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold }
                                    Repeater {
                                        model: [ { m: 0, l: "Off" }, { m: 15, l: "15m" }, { m: 30, l: "30m" }, { m: 60, l: "60m" } ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool active: music.sleepTimerMins === modelData.m
                                            Layout.preferredWidth: 52; Layout.preferredHeight: 28; radius: 8
                                            color: active ? Qt.rgba(0.37, 0.36, 0.90, 0.35) : Qt.rgba(1,1,1,0.10)
                                            border.width: 1; border.color: active ? "#8e8dff" : Qt.rgba(1,1,1,0.14)
                                            Text { anchors.centerIn: parent; text: modelData.l; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 11; font.weight: active ? Font.DemiBold : Font.Normal }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.setSleepTimer(modelData.m) }
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { Layout.fillWidth: true; text: "Volume Normalization (Soloist)"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold }
                                    Repeater {
                                        model: ["auto", "off", "quiet", "normal", "loud"]
                                        delegate: Rectangle {
                                            required property string modelData
                                            readonly property bool active: music.normalizationMode === modelData
                                            Layout.preferredWidth: 58; Layout.preferredHeight: 28; radius: 8
                                            color: active ? Qt.rgba(0.11, 0.73, 0.33, 0.28) : Qt.rgba(1,1,1,0.10)
                                            border.width: 1; border.color: active ? "#30d158" : Qt.rgba(1,1,1,0.14)
                                            Text { anchors.centerIn: parent; text: modelData; color: active ? "#7ae594" : "#f5f5f7"; font.family: "Inter"; font.pixelSize: 11; font.weight: active ? Font.DemiBold : Font.Normal }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: music.setNormalization(modelData) }
                                        }
                                    }
                                }
                            }
                        }

                        // Lossless engine status card
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 100; radius: 14
                            color: Qt.rgba(0.11, 0.73, 0.33, 0.08); border.width: 1; border.color: Qt.rgba(0.19, 0.82, 0.35, 0.26)
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 16; spacing: 6
                                RowLayout {
                                    spacing: 8
                                    Rectangle { width: 8; height: 8; radius: 4; color: music.source === "soloist" ? "#30d158" : "#8e8e93" }
                                    Text {
                                        text: music.source === "soloist" ? "Lossless Audio Engine — Spotify Soloist Active" : "Lossless Audio Engine — Spotify Soloist"
                                        color: "#7ae594"; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.DemiBold
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true; wrapMode: Text.Wrap
                                    text: "Streams up to 24-bit / 44.1 kHz FLAC with zero Electron overhead via WebSocket push. Synced lyrics are cached locally offline."
                                    color: Qt.rgba(1,1,1,0.74); font.family: "Inter"; font.pixelSize: 12
                                }
                            }
                        }

                        // Keyboard shortcuts cheat sheet
                        Text {
                            text: "Shortcuts: Space Play/Pause · ←/→ Seek ±5s · Ctrl+←/→ Prev/Next · L Lyrics · Q Queue · H Like · M Mini · Ctrl+K Search"
                            color: Qt.rgba(1,1,1,0.44); font.family: "Inter"; font.pixelSize: 11
                            Layout.topMargin: 2
                        }
                        Item { height: 18 }
                    }
                }
            }
        }

        // ---- Right-click Track Context Menu ----
        Popup {
            id: trackMenu
            modal: false
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            padding: 6
            background: Rectangle {
                radius: 12
                color: Qt.rgba(0.12, 0.14, 0.19, 0.96)
                border.width: 1; border.color: Qt.rgba(1,1,1,0.18)
            }
            contentItem: Column {
                spacing: 2
                Repeater {
                    model: [
                        { id: "queue", label: "Add to Queue" },
                        { id: "like",  label: "Save to Liked Songs" },
                        { id: "copy",  label: "Copy Spotify Link" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: 176; height: 30; radius: 8
                        color: cmM.containsMouse ? Qt.rgba(0.11, 0.73, 0.33, 0.28) : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
                            text: modelData.label; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 12
                        }
                        MouseArea {
                            id: cmM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.id === "queue") music.addToQueue(root.ctxTrack.uri || "")
                                else if (modelData.id === "like") music.likeTrack(root.ctxTrack.id || "", false)
                                else if (modelData.id === "copy") music.copySpotifyLink(root.ctxTrack.uri || root.ctxTrack.id || "")
                                trackMenu.close()
                            }
                        }
                    }
                }
            }
        }

        // ---- Create Playlist Modal ----
        Rectangle {
            visible: root.newPlaylistOpen
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.52)
            MouseArea { anchors.fill: parent; onClicked: root.newPlaylistOpen = false }

            Rectangle {
                anchors.centerIn: parent
                width: 360; height: 158; radius: 16
                color: Qt.rgba(0.12, 0.14, 0.20, 0.96)
                border.width: 1; border.color: Qt.rgba(1,1,1,0.20)
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 20; spacing: 14
                    Text { text: "New Playlist"; color: "#f5f5f7"; font.family: "Inter"; font.pixelSize: 16; font.weight: Font.Bold }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 36; radius: 10
                        color: Qt.rgba(0,0,0,0.34); border.width: 1; border.color: newPlInput.activeFocus ? "#1db954" : Qt.rgba(1,1,1,0.18)
                        TextInput {
                            id: newPlInput
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            color: "#fff"; font.family: "Inter"; font.pixelSize: 13
                            onAccepted: {
                                music.createPlaylist(newPlInput.text)
                                root.newPlaylistOpen = false
                            }
                            Text { visible: newPlInput.text.length === 0; text: "Playlist name…"; color: Qt.rgba(1,1,1,0.40); font.family: "Inter"; font.pixelSize: 13 }
                        }
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignRight; spacing: 8
                        Rectangle {
                            Layout.preferredWidth: 74; Layout.preferredHeight: 30; radius: 8; color: Qt.rgba(1,1,1,0.12)
                            Text { anchors.centerIn: parent; text: "Cancel"; color: "#fff"; font.family: "Inter"; font.pixelSize: 12 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.newPlaylistOpen = false }
                        }
                        Rectangle {
                            Layout.preferredWidth: 82; Layout.preferredHeight: 30; radius: 8; color: "#1db954"
                            Text { anchors.centerIn: parent; text: "Create"; color: "#0b0f0c"; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.Bold }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    music.createPlaylist(newPlInput.text)
                                    root.newPlaylistOpen = false
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
