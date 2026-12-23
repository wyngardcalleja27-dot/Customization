//@ pragma ShellId wp-picker
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // ---- Tweak me ------------------------------------------------------
    readonly property real cardHeight: 0.44    // of screen height
    readonly property real stripWidth: 0.078   // of screen width
    readonly property real cardGap: 14
    readonly property real slant: 0.24         // 0 = upright, 0.24 is about 13 degrees
    readonly property real backdropDim: 0.5
    readonly property real stiffness: 150      // higher = snappier
    readonly property real damping: 19         // lower = bouncier
    // --------------------------------------------------------------------

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/wp-picker.sh"
    property var walls: []        // [{ thumb, path }]
    property string current: ""
    property string rawList: ""
    property bool open: false
    property bool wantOpen: true  // open as soon as the list arrives
    property var picker: null     // live PickerView, when open

    function show() {
        if (open)
            return;
        currentFile.reload();
        current = currentFile.text().trim();
        if (walls.length)
            open = true;
        else
            wantOpen = true;
        lister.running = true;    // picks up added or removed wallpapers
    }

    function wrap(i, n) {
        return ((i % n) + n) % n;
    }

    FileView {
        id: currentFile
        path: Quickshell.env("HOME") + "/.local/state/caelestia/wallpaper/path.txt"
        blockLoading: true
        printErrors: false
    }

    Process {
        id: lister
        command: [root.script, "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text !== root.rawList) {
                    const keep = root.picker?.selectedPath ?? "";
                    root.rawList = text;
                    root.walls = text.split("\n").filter(l => l.includes("\t")).map(l => {
                        const t = l.indexOf("\t");
                        return { thumb: l.slice(0, t), path: l.slice(t + 1) };
                    });
                    root.picker?.jumpTo(keep);
                }
                if (root.wantOpen && root.walls.length)
                    root.open = true;
                root.wantOpen = false;
            }
        }
    }

    Component.onCompleted: show()

    IpcHandler {
        target: "picker"
        function toggle(): void { root.open ? root.picker?.dismiss() : root.show(); }
        function next(): void { root.picker?.step(1); }
        function prev(): void { root.picker?.step(-1); }
        function apply(): void { root.picker?.apply(); }
        function close(): void { root.picker?.dismiss(); }
    }

    LazyLoader {
        active: root.open

        PanelWindow {
            id: win

            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "wp-picker"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            Item {
                id: view

                anchors.fill: parent
                focus: true

                readonly property int count: root.walls.length
                property int target: 0      // unbounded, so looping never rewinds
                property real pos: 0        // springs towards target
                property real vel: 0
                property real time: 0
                property real intro: 0      // seconds of the entrance
                property real leave: 0      // 0..1 dismiss
                property real zoom: 0       // 0..1 apply
                property bool busy: false
                property real mouseX: -1e6
                property real mouseY: -1e6
                property real wheelAcc: 0
                property var hovered: null
                readonly property string selectedPath: count ? root.walls[root.wrap(target, count)].path : ""

                function mix(a, b, t) { return a + (b - a) * t; }

                // Geometry; everything morphs to fullscreen as zoom goes to 1
                readonly property real baseH: height * root.cardHeight
                readonly property real skew: mix(root.slant, 0, zoom) + Math.max(-0.12, Math.min(0.12, vel * 0.012)) * (1 - zoom)
                readonly property real narrow: width * root.stripWidth
                readonly property real wide: mix(baseH * 1.5, width, zoom)
                readonly property real tall: mix(baseH * 1.12, height, zoom)
                readonly property int slots: 2 * Math.ceil((width - baseH * 1.5) / 2 / (narrow + root.cardGap)) + 5

                function offsetFor(d) {
                    const a = Math.abs(d);
                    const first = (wide + narrow) / 2 + root.cardGap;
                    return Math.sign(d) * (a <= 1 ? a * first : first + (a - 1) * (narrow + root.cardGap));
                }

                function step(n) {
                    if (busy)
                        return;
                    target += n;
                    sheenAnim.restart();
                }

                function jumpTo(path) {
                    const i = root.walls.findIndex(w => w.path === path);
                    target = Math.max(0, i);
                    pos = target;
                    vel = 0;
                }

                function apply() {
                    if (busy || !count)
                        return;
                    busy = true;
                    applyAnim.path = selectedPath;
                    applyAnim.start();
                }

                function dismiss() {
                    if (busy)
                        return;
                    busy = true;
                    leaveAnim.start();
                }

                // Card under a point, or null
                function cardAt(x, y) {
                    for (let i = 0; i < cards.count; i++) {
                        const c = cards.itemAt(i);
                        if (!c)
                            continue;
                        const dx = x - (c.x + c.width / 2), dy = y - (c.y + c.height / 2);
                        if (Math.abs(dy) < c.cardH / 2 && Math.abs(dx + dy * skew) < c.cardW / 2)
                            return c;
                    }
                    return null;
                }

                Component.onCompleted: {
                    jumpTo(root.current);
                    pos = target - 1.6;     // spins into place on open
                    root.picker = view;
                }
                Component.onDestruction: root.picker = null

                Keys.onPressed: e => {
                    e.accepted = true;
                    switch (e.key) {
                    case Qt.Key_Right: case Qt.Key_Down: case Qt.Key_L: case Qt.Key_J: case Qt.Key_D: case Qt.Key_Tab:
                        step(1); break;
                    case Qt.Key_Left: case Qt.Key_Up: case Qt.Key_H: case Qt.Key_K: case Qt.Key_A: case Qt.Key_Backtab:
                        step(-1); break;
                    case Qt.Key_R:
                        if (count > 1) step(1 + Math.floor(Math.random() * (count - 1)));
                        break;
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                        if (!e.isAutoRepeat) apply();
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
                        view.intro += dt;
                        // Fixed substeps keep the spring stable if frames drop
                        let p = view.pos, v = view.vel;
                        const h = dt / 4;
                        for (let i = 0; i < 4; i++) {
                            v += (root.stiffness * (view.target - p) - root.damping * v) * h;
                            p += v * h;
                        }
                        view.pos = p;
                        view.vel = v;
                        view.hovered = view.busy ? null : view.cardAt(view.mouseX, view.mouseY);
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
                    id: applyAnim
                    property string path
                    NumberAnimation { target: view; property: "zoom"; to: 1; duration: 520; easing.type: Easing.InOutQuart }
                    // Argument array, no shell: any filename is safe
                    ScriptAction { script: Quickshell.execDetached(["caelestia", "shell", "wallpaper", "set", applyAnim.path]) }
                    PauseAnimation { duration: 320 }   // wallpaper swaps underneath
                    ScriptAction { script: root.open = false }
                }

                SequentialAnimation {
                    id: leaveAnim
                    NumberAnimation { target: view; property: "leave"; to: 1; duration: 260; easing.type: Easing.InCubic }
                    ScriptAction { script: root.open = false }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: root.backdropDim
                }

                // Ambient wash: tiny copy of the selected wallpaper, stretched and crossfaded
                Repeater {
                    model: root.walls
                    Image {
                        required property var modelData
                        required property int index
                        readonly property bool on: root.wrap(view.target, view.count) === index
                        anchors.fill: parent
                        source: on || opacity > 0 ? "file://" + modelData.thumb : ""
                        sourceSize: Qt.size(16, 9)
                        asynchronous: true
                        smooth: true
                        opacity: on ? 0.3 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 450 } }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: view.hovered ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPositionChanged: m => { view.mouseX = m.x; view.mouseY = m.y; }
                    onClicked: m => {
                        const c = view.cardAt(m.x, m.y);
                        if (!c)
                            view.dismiss();
                        else if (c.virtualIndex === view.target)
                            view.apply();
                        else
                            view.step(c.virtualIndex - view.target);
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

                // A fixed pool of slots; each hops to the other end once it is off screen
                Repeater {
                    id: cards
                    model: view.slots

                    ShaderEffect {
                        id: card
                        required property int index
                        readonly property int virtualIndex: index + view.slots * Math.round((view.pos - index) / view.slots)
                        readonly property var wall: view.count ? root.walls[root.wrap(virtualIndex, view.count)] : null
                        readonly property real d: virtualIndex - view.pos
                        readonly property real near: Math.max(0, 1 - Math.abs(d))

                        // Entrance: strips slide in along the slant, alternating up and down
                        readonly property real enterT: Math.max(0, Math.min(1, (view.intro - 0.05 * Math.min(Math.abs(virtualIndex - view.target), 7)) / 0.6))
                        readonly property real enter: 1 - Math.pow(1 - enterT, 4)
                        readonly property real slide: (index % 2 ? 1 : -1) * ((1 - enter) * view.height * 0.5 + view.leave * view.height * 0.35)

                        readonly property real cardW: view.mix(view.narrow, view.wide, near)
                        readonly property real cardH: view.mix(view.baseH, view.tall, near)
                        readonly property real texScale: Math.max((cardW + cardH * Math.abs(view.skew) + 2 * Math.abs(pan)) / 1280, cardH / 720)

                        // Uniforms
                        readonly property vector2d res: Qt.vector2d(width, height)
                        readonly property vector2d card: Qt.vector2d(cardW, cardH)
                        readonly property vector2d img: Qt.vector2d(1280 * texScale, 720 * texScale)
                        readonly property real pan: Math.max(-3, Math.min(3, d)) * -16 * (1 - view.zoom)
                        readonly property real skew: view.skew
                        readonly property real radius: 14 * (1 - view.zoom)
                        readonly property real pad: 110
                        readonly property real lift: near * near * (3 - 2 * near)
                        property real hover: view.hovered === card ? 1 : 0
                        readonly property real sheen: sheenAnim.value
                        readonly property real split: Math.max(-7, Math.min(7, view.vel * 0.6)) * (1 - view.zoom)
                        readonly property real chrome: 1 - view.zoom
                        readonly property real time: view.time
                        readonly property var source: tex

                        Behavior on hover { NumberAnimation { duration: 180 } }

                        width: cardW + cardH * Math.abs(view.skew) + pad * 2
                        height: cardH + pad * 2
                        x: view.width / 2 + view.offsetFor(d) - slide * view.skew - width / 2
                        y: view.height / 2 + slide - height / 2
                        z: near
                        opacity: tex.status === Image.Ready ? enter * (1 - view.leave) : 0
                        visible: opacity > 0 && x < view.width && x + width > 0
                        fragmentShader: "card.frag.qsb"

                        Image {
                            id: tex
                            visible: false
                            source: card.wall ? "file://" + card.wall.thumb : ""
                            asynchronous: true
                            mipmap: true
                        }
                    }
                }
            }
        }
    }
}
