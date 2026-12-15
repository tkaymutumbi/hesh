import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import Hesh 1.0

pragma ComponentBehavior: Bound

// A real top-level window is deliberately created without a transient parent.
// This lets a Wayland compositor treat each device as an independent surface.
Window {
    id: root

    property var device: null
    property var manager: null
    property string deviceId: ""
    // Latched off while the controller tears this host down, and while a
    // clear-data wipe is pending.
    property bool browserSurfaceReleased: false
    readonly property bool browserSurfaceActive: browserLoader.active
    property bool suppressCloseSignal: false
    // DevTools opens as its own top-level window so Hyprland can tile it next
    // to the device instead of resizing the device's viewport.
    property bool devToolsOpen: false
    readonly property bool desktopBrowser: root.device && root.device.profileName === "Desktop"
    readonly property real chromeHeight: 0
    function navigate(address) {
        if (!root.device) return
        var value = String(address).trim()
        if (!/^[a-z][a-z0-9+.-]*:/i.test(value)) value = "https://" + value
        if (!/^https?:\/\/[^\s/]+/i.test(value)) return
        root.device.url = value
        if (root.manager) root.manager.startDevice(root.deviceId)
        if (browserLoader.item) browserLoader.item.pageView.forceActiveFocus()
    }
    // Window dimensions are device-independent pixels. Use the compositor's
    // available work area (which excludes reserved bars/panels) and never
    // enlarge the logical viewport; upscaling the WebEngine surface is what
    // makes portrait previews look soft on fractional-scale displays.
    readonly property real viewportWidth: root.device ? Math.max(1, Number(root.device.viewportWidth)) : 412
    readonly property real viewportHeight: root.device ? Math.max(1, Number(root.device.viewportHeight)) : 915
    readonly property real availableScreenWidth: Screen.desktopAvailableWidth > 0
                                                 ? Screen.desktopAvailableWidth : 1200
    readonly property real availableScreenHeight: Screen.desktopAvailableHeight > 0
                                                  ? Screen.desktopAvailableHeight : 675
    readonly property real workAreaVerticalMargin: 64
    // Largest size that is not bigger than 1:1 and still fits the work area.
    // The window is sized to exactly this scaled viewport, so the page fills it
    // with no side bars; a compositor that clamps a taller window would make
    // the page shrink inside it instead.
    readonly property real initialPresentationScale: root.device
                                                     ? Math.min(1.0,
                                                                Math.max(1, root.availableScreenWidth - 32) / root.viewportWidth,
                                                                Math.max(1, root.availableScreenHeight - root.workAreaVerticalMargin) / (root.viewportHeight + root.chromeHeight))
                                                     : 1.0

    signal closedByUser(string id)
    signal deviceUnavailable(string id)
    signal focusChanged(string id, bool focused)

    visible: false
    flags: Qt.Window | Qt.FramelessWindowHint
    transientParent: null
    color: Theme.window
    title: root.device ? root.device.name + " — Hesh" : "Hesh"
    width: Math.max(1, Math.round(root.viewportWidth * root.initialPresentationScale))
    height: Math.max(1, Math.round((root.viewportHeight + root.chromeHeight) * root.initialPresentationScale))
    minimumWidth: root.desktopBrowser ? Math.min(480, root.availableScreenWidth - 32) : 1
    minimumHeight: root.desktopBrowser ? Math.min(300, root.availableScreenHeight - 64) : 1

    onDeviceChanged: {
        if (root.device) root.deviceId = root.device.id
    }

    onActiveChanged: {
        root.focusChanged(root.deviceId, root.active)
        if (root.active && browserLoader.item) {
            Qt.callLater(function() {
                if (root.active && browserLoader.item)
                    browserLoader.item.recoverSurface()
            })
        }
    }

    function reloadPage() {
        if (browserLoader.item) browserLoader.item.reloadPage()
    }

    function focusWindow() {
        if (!root.visible) {
            root.show()
        }
        root.raise()
        root.requestActivate()
        // Wayland can create the surface black until the WebEngineView
        // is forced back to Active after the window is mapped.
        if (browserLoader.item) {
            var frame = browserLoader.item
            if (frame) {
                if (frame.ensureActive) frame.ensureActive()
                if (frame.pageFailed) frame.reloadPage()
            }
        }
    }

    onVisibleChanged: {
        if (root.visible && browserLoader.item) {
            // Give the compositor a frame to map the surface before
            // forcing Active; otherwise the first paint stays #0d1014.
            Qt.callLater(function() {
                if (!root.visible || !browserLoader.item) return
                var f = browserLoader.item
                if (f && f.recoverSurface) f.recoverSurface()
                // If the view is stuck on the dark placeholder (black
                // screenshot) without loading or error, nudge it.
                if (f && !f.pageLoaded && !f.pageLoading && !f.pageFailed) f.reloadPage()
            })
        }
    }

    // An unfocused standalone surface can stay black until the pointer moves
    // over it: Chromium only submits a fresh frame when something asks it to.
    // Ask on every event that can expose the window without focusing it
    // (workspace switch, tiling resize, output change, a load finishing in the
    // background), and ask twice, since the first pass can land before
    // Hyprland has mapped the new buffer.
    function scheduleSurfaceRecovery() {
        surfaceRecoveryTimer.passes = 0
        surfaceRecoveryTimer.interval = 60
        surfaceRecoveryTimer.restart()
    }

    Timer {
        id: surfaceRecoveryTimer
        property int passes: 0
        repeat: false
        onTriggered: {
            var f = browserLoader.item
            if (!root.visible || !f || !f.recoverSurface) return
            f.recoverSurface()
            if (++passes < 2) {
                interval = 400
                restart()
            }
        }
    }

    SurfaceKeepAlive { running: root.visible }

    // Switching workspaces gives Qt no visibility event, but the surface comes
    // back stale. Wake it as soon as the compositor says the desktop changed.
    Connections {
        target: SurfaceProbe
        function onDesktopChanged() { root.scheduleSurfaceRecovery() }
    }

    onVisibilityChanged: root.scheduleSurfaceRecovery()
    onScreenChanged: root.scheduleSurfaceRecovery()
    onWidthChanged: root.scheduleSurfaceRecovery()
    onHeightChanged: root.scheduleSurfaceRecovery()

    Connections {
        target: browserLoader.item
        ignoreUnknownSignals: true
        function onPageLoadedChanged() {
            if (browserLoader.item && browserLoader.item.pageLoaded) root.scheduleSurfaceRecovery()
        }
    }

    // Browser shortcuts for the device window. Ctrl+Shift+R bypasses the profile disk cache.
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.WindowShortcut
        enabled: root.visible && browserLoader.item !== null
        onActivated: browserLoader.item.reloadPage(false)
    }

    Shortcut {
        sequence: "Ctrl+Shift+S"
        context: Qt.WindowShortcut
        enabled: root.visible && browserLoader.item !== null
        onActivated: browserLoader.item.takeScreenshot()
    }

    Shortcut {
        sequence: "Ctrl+Shift+R"
        context: Qt.WindowShortcut
        enabled: root.visible && browserLoader.item !== null
        onActivated: browserLoader.item.reloadPage(true)
    }

    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.WindowShortcut
        enabled: root.desktopBrowser
        onActivated: root.openOptions()
    }

    // Main.qml calls this before restoring the embedded host. Keeping the
    // browser Loader explicit makes the destroy-before-restore ordering clear.
    function releaseBrowserSurface() {
        root.browserSurfaceReleased = true
    }

    function closeForDeviceRemoval() {
        releaseBrowserSurface()
        root.suppressCloseSignal = true
        root.close()
    }

    onClosing: function(closeEvent) {
        optionsWindow.close()
        root.devToolsOpen = false
        releaseBrowserSurface()
        if (!root.suppressCloseSignal) root.closedByUser(root.deviceId)
    }

    Connections {
        target: root.device
        ignoreUnknownSignals: true
        function onDestroyed() {
            root.deviceUnavailable(root.deviceId)
        }
    }

    // Clearing this device's data destroys its WebEngineProfile before the
    // storage directories are removed. Drop the browser surface for the wipe and
    // rebuild it afterwards so the profile and the page session are fresh.
    Connections {
        target: root.device

        function onDataClearing() {
            root.browserSurfaceReleased = true
        }

        function onDataCleared() {
            Qt.callLater(function() {
                if (root.device) root.browserSurfaceReleased = false
            })
        }
    }

    function openOptions() {
        addressField.text = browserLoader.item ? browserLoader.item.pageUrl : root.device ? root.device.url : ""
        optionsWindow.show()
        optionsWindow.raise()
        optionsWindow.requestActivate()
    }

    Window {
        id: optionsWindow
        transientParent: null
        visible: false
        title: "Browser options — Hesh"
        minimumWidth: Math.min(480, root.availableScreenWidth - 32)
        minimumHeight: Math.min(320, root.availableScreenHeight - 64)
        color: Theme.window
        width: Math.min(520, root.availableScreenWidth - 32)
        height: Math.min(340, root.availableScreenHeight - 64)
        Shortcut { sequence: "Escape"; context: Qt.WindowShortcut; onActivated: optionsWindow.close() }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12
            Text { text: "Browser options"; color: Theme.text; font.pixelSize: 22 }
            TextField {
                id: addressField
                Layout.fillWidth: true
                color: Theme.text
                selectByMouse: true
                placeholderText: "Enter a URL"
                onAccepted: { root.navigate(text); optionsWindow.close(); root.focusWindow() }
                background: Rectangle { color: Theme.input; radius: 6; border.color: Theme.border }
            }
            RowLayout {
                Layout.fillWidth: true
                AppButton { compact: true; text: "Back"; enabled: browserLoader.item && browserLoader.item.canGoBack; onClicked: browserLoader.item.goBack() }
                AppButton { compact: true; text: "Forward"; enabled: browserLoader.item && browserLoader.item.canGoForward; onClicked: browserLoader.item.goForward() }
                AppButton { compact: true; text: "Reload"; onClicked: root.reloadPage() }
                AppButton { compact: true; text: "Go"; onClicked: { root.navigate(addressField.text); optionsWindow.close(); root.focusWindow() } }
            }
            RowLayout {
                AppButton { text: "Applications"; onClicked: Automation.openApplications(root.deviceId) }
                AppButton { text: "Saved logins"; onClicked: Automation.openLogins(root.deviceId) }
            }
            RowLayout {
                AppButton { text: "Minimize"; onClicked: { optionsWindow.close(); root.showMinimized() } }
                AppButton { text: "Maximize / restore"; onClicked: root.visibility === Window.Maximized ? root.showNormal() : root.showMaximized() }
            }
            Item { Layout.fillHeight: true }
            RowLayout {
                AppButton { text: "Close device window"; onClicked: root.close() }
                AppButton { text: "Done"; onClicked: { optionsWindow.close(); root.focusWindow() } }
            }
        }
    }

    Rectangle {
        id: surface
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.chromeHeight
        anchors.bottom: parent.bottom
        color: Theme.window
        clip: true

        Loader {
            id: browserLoader
            anchors.centerIn: parent
            active: root.device !== null && !root.browserSurfaceReleased
            sourceComponent: DeviceFrame {
                device: root.device
                manager: root.manager
                availableWidth: surface.width
                // Let width decide the scale at fractional DPI; a 1-2px vertical overflow is clipped.
                availableHeight: root.desktopBrowser ? surface.height : surface.height + 4
                responsiveViewport: root.desktopBrowser
                bezel: 0
                screenRadius: 0
                showChrome: false
                allowUpscale: false
                presentationPadding: 0
                showDevTools: false
            }
        }

        MouseArea {
            // Only right-click is handled here; ordinary page clicks and
            // scrolling continue to go directly to WebEngineView.
            anchors.fill: parent
            z: 4
            acceptedButtons: Qt.RightButton
            onPressed: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                    standaloneMenu.openAt(mouse.x, mouse.y)
                }
            }
        }

        StandaloneContextMenu {
            id: standaloneMenu
            parent: surface
            z: 10
            device: root.device
            canGoBack: browserLoader.item ? browserLoader.item.canGoBack : false
            canGoForward: browserLoader.item ? browserLoader.item.canGoForward : false
            devToolsOpen: root.devToolsOpen
            onOptionsRequested: root.openOptions()
            onDevToolsRequested: root.devToolsOpen = !root.devToolsOpen
            onReloadRequested: if (browserLoader.item) browserLoader.item.reloadPage(false)
            onScreenshotRequested: if (browserLoader.item) browserLoader.item.takeScreenshot()
            onBackRequested: if (browserLoader.item) browserLoader.item.goBack()
            onForwardRequested: if (browserLoader.item) browserLoader.item.goForward()
            onOpenBrowserRequested: (url) => Qt.openUrlExternally(url)
            onCloseRequested: root.close()
        }
    }

    LoginHandoff {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        deviceId: root.deviceId
        z: 30
    }

    Window {
        id: devToolsWindow
        // Only attach while shown: an invisible attached DevTools view still
        // draws Chromium's inspector overlays into the page.
        readonly property var inspected: root.devToolsOpen && browserLoader.item
                                         ? browserLoader.item.pageView : null
        visible: inspected !== null
        transientParent: null
        flags: Qt.Window
        title: (root.device ? root.device.name : "Device") + " DevTools — Hesh"
        color: Theme.panelRaised
        width: 720
        height: Math.max(480, root.height)

        onClosing: root.devToolsOpen = false

        SurfaceKeepAlive { running: devToolsWindow.visible }

        Loader {
            id: devToolsLoader
            anchors.fill: parent
            active: root.devToolsOpen && devToolsWindow.inspected !== null
            sourceComponent: WebEngineView {
                inspectedView: devToolsWindow.inspected
                backgroundColor: Theme.panelRaised
                onLoadingChanged: function(loadRequest) {
                    if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                        devToolsThemeTimer.attempts = 0
                        devToolsThemeTimer.restart()
                    }
                }
            }
        }

        BlackFrameGuard {
            target: devToolsLoader.item
            running: devToolsWindow.visible
            onWake: function(strikes) {
                devToolsLoader.item.lifecycleState = WebEngineView.LifecycleState.Active
                devToolsLoader.item.zoomFactor = devToolsLoader.item.zoomFactor === 1.0 ? 1.001 : 1.0
            }
        }

        // The DevTools frontend builds its settings store after load, so the
        // idempotent dark-theme script is repeated for a short while.
        Timer {
            id: devToolsThemeTimer
            property int attempts: 0
            interval: 150
            repeat: true
            onTriggered: {
                if (!devToolsWindow.visible || !browserLoader.item || !devToolsLoader.item || ++attempts > 12) {
                    stop()
                    return
                }
                devToolsLoader.item.runJavaScript(browserLoader.item.devToolsDarkThemeScript)
            }
        }
    }
}
