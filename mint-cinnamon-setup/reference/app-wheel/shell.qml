//@ pragma ShellId app-wheel
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // ---- Tweak me ------------------------------------------------------
    readonly property real innerRadius: 0.215  // of screen height
    readonly property real outerRadius: 0.375  // of screen height
    readonly property real selectedPop: 0.035  // extra reach of the selected wedge
    readonly property real selectedWidth: 1.5  // selected wedge vs the others
    readonly property real wedgeGap: 12
    readonly property real backdropDim: 0.5
    readonly property real stiffness: 150      // higher = snappier
    readonly property real damping: 19         // lower = bouncier
    readonly property string font: "Rubik"
    readonly property string terminal: "kitty" // for apps that run in a terminal
    // --------------------------------------------------------------------

    readonly property var allApps: [...DesktopEntries.applications.values].sort((a, b) => a.name.localeCompare(b.name))
    // Pinned apps that are actually installed; the last wedge (null) is the plus
    readonly property var items: store.apps.map(id => allApps.find(e => e.id === id)).filter(e => e).concat([null])
    property bool open: false
    property var wheel: null      // live view, when open

    // Colours follow the caelestia theme, live
    property string schemeText: schemeFile.text()
    readonly property var scheme: {
        try { return JSON.parse(schemeText); } catch (e) { return null; }
    }
    readonly property bool light: scheme?.mode === "light"
    property real lightness: light ? 1 : 0
    property color glass: light ? "#" + (scheme?.colours?.surface ?? "f9f9f9") : "#0e0f12"
    property color ink: light ? "#" + (scheme?.colours?.onSurface ?? "323232") : "#ffffff"
    property color dim: light ? "#ffffff" : "#000000"
    Behavior on lightness { NumberAnimation { duration: 350 } }
    Behavior on glass { ColorAnimation { duration: 350 } }
    Behavior on ink { ColorAnimation { duration: 350 } }
    Behavior on dim { ColorAnimation { duration: 350 } }

    function inkA(a) {
        return Qt.rgba(ink.r, ink.g, ink.b, a);
    }

    FileView {
        id: schemeFile
        path: Quickshell.env("HOME") + "/.local/state/caelestia/scheme.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    function wrap(i, n) {
        return ((i % n) + n) % n;
    }

    function iconFor(entry) {
        if (!entry)
            return "";
        if (entry.icon.startsWith("/"))
            return "file://" + entry.icon;
        return Quickshell.iconPath(entry.icon, "application-x-executable");
    }

    function pinned(entry) {
        return !!entry && store.apps.includes(entry.id);
    }

    function togglePin(entry) {
        if (!entry)
            return;
        store.apps = pinned(entry) ? store.apps.filter(id => id !== entry.id) : store.apps.concat([entry.id]);
        file.writeAdapter();
    }

    function launch(entry) {
        Quickshell.execDetached({
            command: entry.runInTerminal ? [terminal, ...entry.command] : entry.command,
            workingDirectory: entry.workingDirectory || Quickshell.env("HOME")
        });
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/app-wheel/apps.json"
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
        JsonAdapter {
            id: store
            property list<string> apps: []
        }
    }

    Component.onCompleted: open = true

    IpcHandler {
        target: "wheel"
        function toggle(): void { root.open ? root.wheel?.dismiss() : (root.open = true); }
        function next(): void { root.wheel?.step(1); }
        function prev(): void { root.wheel?.step(-1); }
        function launch(): void { root.wheel?.activate(root.wheel.selectedIndex); }
        function add(): void { root.wheel?.setAdding(true); }
        function close(): void { root.wheel?.dismiss(); }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: win

            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "app-wheel"
            WlrLayershell.layer: WlrLayer.Overlay
            // Let go of the keyboard as soon as an app is launching, so it can take focus
            WlrLayershell.keyboardFocus: view.launching >= 0 ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive

            Item {
                id: view

                anchors.fill: parent
                focus: true

                property int count: 1       // wedges, plus included
                property int target: 0      // unbounded, so looping never rewinds
                property real pos: 0        // springs towards target
                property real vel: 0
                property real time: 0
                property real leave: 0      // 0..1 dismiss
                property real zoom: 0       // 0..1 launch
                property real reveal: 0     // 0..1 fade to the app
                property int launching: -1
                property bool busy: false
                property bool adding: false
                property real mouseX: -1e6
                property real mouseY: -1e6
                property bool mouseLive: false   // false while steering with keys
                property real wheelAcc: 0
                property int hovered: -1
                readonly property int selectedIndex: root.wrap(target, count)
                readonly property int focusIndex: hovered >= 0 ? hovered : selectedIndex
                readonly property var focusItem: root.items[focusIndex] ?? null

                function mix(a, b, t) { return a + (b - a) * t; }
                function clamp01(t) { return Math.max(0, Math.min(1, t)); }

                // Geometry
                readonly property real rIn: height * root.innerRadius
                readonly property real rOut: height * root.outerRadius
                readonly property real diag: Math.hypot(width, height) / 2 + 60
                property real smoothCount: count
                readonly property real wideRatio: count < 4 ? 1 : root.selectedWidth
                readonly property real narrow: 2 * Math.PI / (smoothCount - 1 + wideRatio)
                readonly property real wide: narrow * wideRatio
                Behavior on smoothCount { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }

                function angleFor(d) {
                    const a = Math.abs(d);
                    const first = (wide + narrow) / 2;
                    return Math.sign(d) * (a <= 1 ? a * first : first + (a - 1) * narrow);
                }

                // Shortest way round the wheel from the selection to wedge i
                function delta(i, from) {
                    const d = i - from;
                    return d - count * Math.round(d / count);
                }

                // Apps were added or removed: keep the spring's position on the new wheel
                function resync() {
                    const n = root.items.length;
                    if (n === count)
                        return;
                    const lag = pos - target;
                    const sel = Math.min(root.wrap(target, count), n - 1);
                    count = n;
                    target = sel;
                    pos = sel + lag;
                    hovered = -1;
                }

                Connections {
                    target: root
                    function onItemsChanged() { view.resync(); }
                }

                function step(n) {
                    if (busy)
                        return;
                    mouseLive = false;
                    target += n;
                    sheenAnim.restart();
                }

                function goTo(i) {
                    target += Math.round(delta(i, target));
                    sheenAnim.restart();
                }

                function activate(i) {
                    if (busy)
                        return;
                    const entry = root.items[i];
                    if (!entry) {
                        goTo(i);
                        setAdding(!adding);
                        return;
                    }
                    busy = true;
                    adding = false;
                    launching = i;
                    root.launch(entry);
                    launchAnim.start();
                }

                function unpin(i) {
                    if (!busy && root.items[i])
                        root.togglePin(root.items[i]);
                }

                function setAdding(on) {
                    if (busy)
                        return;
                    adding = on;
                    search.text = "";
                    list.currentIndex = 0;
                    if (on)
                        search.forceActiveFocus();
                    else
                        view.forceActiveFocus();
                }

                function pick(entry) {
                    const adding = !root.pinned(entry);
                    root.togglePin(entry);
                    resync();
                    if (adding)
                        goTo(Math.max(0, count - 2));   // spin the new app into view
                }

                function dismiss() {
                    if (busy)
                        return;
                    busy = true;
                    leaveAnim.start();
                }

                // Wedge under a point, or -1
                function wedgeAt(x, y) {
                    const dx = x - width / 2, dy = y - height / 2, r = Math.hypot(dx, dy);
                    if (r < rIn)
                        return -1;
                    for (let i = 0; i < wedges.count; i++) {
                        const c = wedges.itemAt(i);
                        if (!c || r > c.rOut)
                            continue;
                        const a = Math.atan2(dy, dx) - c.angle;
                        if (Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) < c.halfAng)
                            return i;
                    }
                    return -1;
                }

                Component.onCompleted: {
                    count = root.items.length;
                    pos = target - 1.6;     // spins into place on open
                    root.wheel = view;
                }
                Component.onDestruction: root.wheel = null

                Keys.onPressed: e => {
                    e.accepted = true;
                    switch (e.key) {
                    case Qt.Key_Right: case Qt.Key_Down: case Qt.Key_L: case Qt.Key_J: case Qt.Key_D: case Qt.Key_Tab:
                        step(1); break;
                    case Qt.Key_Left: case Qt.Key_Up: case Qt.Key_H: case Qt.Key_K: case Qt.Key_A: case Qt.Key_Backtab:
                        step(-1); break;
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                        if (!e.isAutoRepeat) activate(focusIndex);
                        break;
                    case Qt.Key_Plus: case Qt.Key_Equal: case Qt.Key_N:
                        goTo(count - 1); setAdding(true); break;
                    case Qt.Key_Delete: case Qt.Key_X:
                        if (!e.isAutoRepeat) unpin(focusIndex);
                        break;
                    case Qt.Key_Escape: case Qt.Key_Q:
                        dismiss(); break;
                    }
                }

                FrameAnimation {
                    running: true
                    onTriggered: {
                        const dt = Math.min(frameTime, 0.05);
                        view.time += dt;
                        // Fixed substeps keep the spring stable if frames drop
                        let p = view.pos, v = view.vel;
                        const h = dt / 4;
                        for (let i = 0; i < 4; i++) {
                            v += (root.stiffness * (view.target - p) - root.damping * v) * h;
                            p += v * h;
                        }
                        view.pos = p;
                        view.vel = v;
                        view.hovered = view.busy || !view.mouseLive ? -1 : view.wedgeAt(view.mouseX, view.mouseY);
                    }
                }

                NumberAnimation {
                    id: sheenAnim
                    property real value: 0
                    target: sheenAnim; property: "value"
                    from: 0; to: 1; duration: 850
                    easing.type: Easing.InOutQuad
                    running: true
                }

                SequentialAnimation {
                    id: launchAnim
                    NumberAnimation { target: view; property: "zoom"; to: 1; duration: 520; easing.type: Easing.InOutQuart }
                    PauseAnimation { duration: 180 }
                    NumberAnimation { target: view; property: "reveal"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                    ScriptAction { script: root.open = false }
                }

                SequentialAnimation {
                    id: leaveAnim
                    NumberAnimation { target: view; property: "leave"; to: 1; duration: 260; easing.type: Easing.InCubic }
                    ScriptAction { script: root.open = false }
                }

                Rectangle {
                    anchors.fill: parent
                    color: root.dim
                    opacity: root.backdropDim * (1 - view.reveal)
                }

                // Ambient wash: tiny copy of the selected icon, stretched and crossfaded
                Repeater {
                    model: root.items
                    Image {
                        required property var modelData
                        required property int index
                        readonly property bool on: view.selectedIndex === index && !!modelData && !view.busy
                        anchors.centerIn: parent
                        width: parent.width * 1.3
                        height: width
                        source: root.iconFor(modelData)
                        sourceSize: Qt.size(8, 8)
                        asynchronous: true
                        smooth: true
                        opacity: on ? 0.16 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 450 } }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: view.hovered >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPositionChanged: m => { view.mouseX = m.x; view.mouseY = m.y; view.mouseLive = true; }
                    onClicked: m => {
                        const i = view.wedgeAt(m.x, m.y);
                        if (m.button === Qt.RightButton)
                            view.unpin(i);
                        else if (i >= 0)
                            view.activate(i);
                        else if (Math.hypot(m.x - width / 2, m.y - height / 2) > view.rOut)
                            view.dismiss();
                    }
                    onWheel: w => {
                        view.wheelAcc += w.angleDelta.y || w.angleDelta.x;
                        const n = Math.trunc(view.wheelAcc / 120);
                        if (n) {
                            view.wheelAcc -= n * 120;
                            view.step(-n);
                        }
                    }
                }

                Repeater {
                    id: wedges
                    model: view.count

                    ShaderEffect {
                        id: wedge
                        required property int index
                        readonly property var entry: root.items[index] ?? null
                        readonly property real d: view.delta(index, view.pos)
                        readonly property real near: Math.max(0, 1 - Math.abs(d))
                        readonly property bool chosen: view.launching === index
                        readonly property real z01: chosen ? view.zoom : 0
                        readonly property real away: view.launching >= 0 && !chosen ? view.zoom : 0
                        readonly property real angle: view.angleFor(d) - Math.PI / 2

                        // Entrance: wedges fly in along their spoke, alternating from outside and inside
                        property real born: 0
                        Component.onCompleted: born = view.time
                        readonly property real enterT: view.clamp01((view.time - born - 0.05 * Math.min(Math.abs(d), 7)) / 0.6)
                        readonly property real enter: 1 - Math.pow(1 - enterT, 4)
                        readonly property real slide: (index % 2 ? -0.6 : 1) * ((1 - enter) * view.height * 0.4 + view.leave * view.height * 0.3)
                            + away * view.height * 0.5

                        // Uniforms
                        readonly property real lift: near * near * (3 - 2 * near)
                        property real hover: view.hovered === index ? 1 : 0
                        readonly property real rIn: view.mix(view.rIn, -view.diag, z01)
                        readonly property real rOut: view.mix(view.rOut + lift * view.height * root.selectedPop + hover * 10, view.diag, z01)
                        readonly property real halfAng: Math.min(view.mix(view.narrow, view.wide, near) / 2, Math.PI / 3)
                        readonly property real open: z01 * z01 * view.diag * 2
                        readonly property real gap: root.wedgeGap
                        readonly property real twist: Math.max(-0.35, Math.min(0.35, view.vel * -0.03))
                        readonly property real radius: 18 * (1 - z01)
                        readonly property real pad: 100
                        readonly property real sheen: sheenAnim.value
                        readonly property real split: Math.max(-7, Math.min(7, view.vel * 0.6))
                        readonly property real chrome: 1 - z01
                        readonly property real time: view.time
                        readonly property real plus: entry ? 0 : 1
                        readonly property real light: root.lightness
                        readonly property color glass: root.glass
                        readonly property color ink: root.ink
                        readonly property var source: tex

                        // Item: a square around the wedge, or the whole screen while launching
                        readonly property vector2d axis: Qt.vector2d(Math.cos(angle), Math.sin(angle))
                        readonly property real rMid: (view.rIn + view.mix(rOut, view.rOut, z01)) / 2
                        readonly property real reach: Math.max(rOut - rMid,
                            Math.hypot(rOut * Math.cos(halfAng) - rMid, rOut * Math.sin(halfAng)),
                            Math.hypot(rIn * Math.cos(halfAng) - rMid, rIn * Math.sin(halfAng))) + pad
                        readonly property real cx: chosen ? 0 : axis.x * (rMid + slide)
                        readonly property real cy: chosen ? 0 : axis.y * (rMid + slide)
                        readonly property vector2d hub: chosen ? Qt.vector2d(0, 0) : Qt.vector2d(-axis.x * rMid, -axis.y * rMid)
                        readonly property vector2d iconPos: chosen ? Qt.vector2d(axis.x * rMid * (1 - z01), axis.y * rMid * (1 - z01)) : Qt.vector2d(0, 0)
                        readonly property real iconSize: view.mix(Math.min(view.mix(68, 92, lift) + hover * 8, rMid * halfAng * 1.5), 190, z01)
                        readonly property vector2d res: Qt.vector2d(width, height)

                        Behavior on hover { NumberAnimation { duration: 180 } }

                        width: chosen ? view.width : reach * 2
                        height: chosen ? view.height : reach * 2
                        x: view.width / 2 + cx - width / 2
                        y: view.height / 2 + cy - height / 2
                        z: chosen ? 10 : lift + hover * 0.5
                        opacity: !entry || tex.status !== Image.Loading
                            ? enter * (1 - view.leave) * (1 - view.reveal) * (1 - away) * (view.adding && entry === null ? 0.6 : 1) : 0
                        visible: opacity > 0
                        fragmentShader: "wedge.frag.qsb"

                        Image {
                            id: tex
                            visible: false
                            source: wedge.entry ? root.iconFor(wedge.entry) : Quickshell.iconPath("list-add", "application-x-executable")
                            sourceSize: Qt.size(256, 256)
                            asynchronous: true
                            mipmap: true
                        }
                    }
                }

                // Middle of the wheel: app name, or the add-apps list
                Rectangle {
                    id: hubDisc
                    readonly property real show: view.clamp01(view.time / 0.5)
                    anchors.centerIn: parent
                    width: (view.rIn - root.wedgeGap) * 2
                    height: width
                    radius: width / 2
                    color: Qt.rgba(root.glass.r, root.glass.g, root.glass.b, view.adding ? 0.92 : view.mix(0.6, 0.78, root.lightness))
                    border { width: 1; color: root.inkA(0.12) }
                    scale: (0.6 + 0.4 * (1 - Math.pow(1 - show, 4))) * (1 - 0.4 * view.leave)
                    opacity: show * (1 - view.leave) * view.clamp01(1 - view.zoom * 3)
                    visible: opacity > 0
                    Behavior on color { ColorAnimation { duration: 200 } }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width * 0.78
                        spacing: 10
                        opacity: view.adding ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 160 } }

                        Text {
                            width: parent.width
                            text: view.focusItem?.name ?? "Add apps"
                            color: root.ink
                            font { family: root.font; pixelSize: 30; weight: Font.DemiBold }
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: view.focusItem ? (view.focusItem.genericName || view.focusItem.comment) : "Pick what goes on the wheel"
                            visible: text !== ""
                            color: root.inkA(0.6)
                            font { family: root.font; pixelSize: 15 }
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: "Right-click to remove"
                            visible: !!view.focusItem
                            color: root.inkA(0.35)
                            font { family: root.font; pixelSize: 12 }
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    Item {
                        id: adder
                        anchors.centerIn: parent
                        width: parent.width * 0.72
                        height: parent.width * 0.68
                        opacity: view.adding ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 160 } }

                        // Swallow stray clicks so the wheel underneath ignores them
                        MouseArea { anchors.fill: parent }

                        Rectangle {
                            id: searchBox
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width * 0.86
                            height: 38
                            radius: 19
                            color: root.inkA(0.08)

                            TextInput {
                                id: search
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                                verticalAlignment: TextInput.AlignVCenter
                                color: root.ink
                                selectionColor: root.inkA(0.3)
                                clip: true
                                font { family: root.font; pixelSize: 15 }
                                onTextChanged: { list.currentIndex = 0; list.positionViewAtBeginning(); }
                                Keys.onPressed: e => {
                                    switch (e.key) {
                                    case Qt.Key_Down: case Qt.Key_Tab: list.incrementCurrentIndex(); break;
                                    case Qt.Key_Up: case Qt.Key_Backtab: list.decrementCurrentIndex(); break;
                                    case Qt.Key_Return: case Qt.Key_Enter:
                                        if (!e.isAutoRepeat) view.pick(list.model[list.currentIndex]);
                                        break;
                                    case Qt.Key_Escape: view.setAdding(false); break;
                                    default: return;
                                    }
                                    e.accepted = true;
                                }
                            }
                            Text {
                                anchors { left: search.left; verticalCenter: parent.verticalCenter }
                                visible: !search.text
                                text: "Search apps to add"
                                color: root.inkA(0.4)
                                font: search.font
                            }
                        }

                        ListView {
                            id: list
                            anchors { top: searchBox.bottom; topMargin: 10; left: parent.left; right: parent.right; bottom: parent.bottom }
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            highlightMoveDuration: 120
                            model: {
                                const q = search.text.trim().toLowerCase();
                                return q ? root.allApps.filter(e => (e.name + " " + e.genericName + " " + e.id).toLowerCase().includes(q)) : root.allApps;
                            }
                            highlight: Rectangle { radius: 12; color: root.inkA(0.1) }

                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool on: root.pinned(modelData)
                                width: list.width
                                height: 42

                                Image {
                                    id: rowIcon
                                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                    width: 26; height: 26
                                    sourceSize: Qt.size(52, 52)
                                    source: root.iconFor(row.modelData)
                                    asynchronous: true
                                }
                                Text {
                                    anchors { left: rowIcon.right; leftMargin: 12; right: mark.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    text: row.modelData.name
                                    color: root.ink
                                    elide: Text.ElideRight
                                    font { family: root.font; pixelSize: 15 }
                                }
                                Text {
                                    id: mark
                                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                    text: row.on ? "check" : "add"
                                    color: row.on ? (root.light ? "#1e8e4a" : "#8ee6a8") : root.inkA(0.5)
                                    font { family: "Material Symbols Rounded"; pixelSize: 20 }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPositionChanged: list.currentIndex = row.index
                                    onClicked: view.pick(row.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
