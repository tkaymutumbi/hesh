import QtQuick
import QtQuick.Window
import Hesh 1.0

pragma ComponentBehavior: Bound

// Hesh has no main window. This invisible root only owns the device windows
// (one floating window per device) plus the Logins, Applications and phone
// menu helpers. Everything else is driven from the `hesh` CLI or MCP.
Window {
    id: window

    visible: false
    width: 1
    height: 1
    title: "Hesh controller"

    Shortcut {
        sequence: "Ctrl+Alt+P"
        context: Qt.ApplicationShortcut
        onActivated: Automation.paused = !Automation.paused
    }

    function showPhoneMenu(id) {
        var phone = deviceManager.deviceById(id)
        if (phone) phoneMenu.openFor(phone)
    }
    function showApplications(id) { applicationsWindow.openFor(id) }
    function showLogins(id) { loginsWindow.openFor(id) }
    // quiet: opened for an AI agent, so the window appears without taking focus.
    function previewDevice(id, quiet) {
        openStandaloneForDevice(deviceManager.deviceById(id), quiet)
    }
    function removeDeviceById(id) {
        closeStandaloneForDevice(id)
        deviceManager.removeDevice(id)
    }
    function reloadDevice(id) {
        var d = deviceManager.deviceById(id)
        if (DesktopBrowsers.usesNative(d)) { DesktopBrowsers.reload(id); return }
        var host = standaloneWindows[id]
        if (host) host.reloadPage()
    }

    Binding { target: Theme; property: "accent"; value: Preferences.accent; restoreMode: Binding.RestoreNone }
    Binding { target: Theme; property: "accentStrong"; value: Preferences.accentStrong; restoreMode: Binding.RestoreNone }
    Binding { target: Theme; property: "accentSoft"; value: Preferences.accentSoft; restoreMode: Binding.RestoreNone }
    Binding { target: Theme; property: "accentBorder"; value: Preferences.accentBorder; restoreMode: Binding.RestoreNone }

    // Presentation is session-only. The maps are replaced (rather than
    // mutated in place) so all QML bindings observing them are invalidated.
    property var standaloneWindows: ({})
    property var detachedDeviceIds: ({})
    property var pendingStandaloneIds: ({})
    property bool shuttingDown: false

    function copyMap(source) {
        var result = {}
        for (var key in source) result[key] = source[key]
        return result
    }

    function setDetached(deviceId, detached) {
        if (!deviceId) return
        var next = copyMap(window.detachedDeviceIds)
        if (detached) next[deviceId] = true
        else delete next[deviceId]
        window.detachedDeviceIds = next
    }

    function setPending(deviceId, pending) {
        if (!deviceId) return
        var next = copyMap(window.pendingStandaloneIds)
        if (pending) next[deviceId] = true
        else delete next[deviceId]
        window.pendingStandaloneIds = next
    }

    function isDeviceDetached(deviceId) {
        return !!(deviceId && window.detachedDeviceIds[deviceId] === true)
    }

    function rememberStandalone(deviceId, host) {
        var next = copyMap(window.standaloneWindows)
        next[deviceId] = host
        window.standaloneWindows = next
    }

    function forgetStandalone(deviceId) {
        var next = copyMap(window.standaloneWindows)
        delete next[deviceId]
        window.standaloneWindows = next
    }

    function finishStandalone(deviceId, host) {
        if (!deviceId) return
        var current = window.standaloneWindows[deviceId]
        if (current && current !== host) return
        if (host) {
            // Release the WebEngine surface first. This guarantees the
            // embedded Loader cannot create a second live page while the
            // standalone object's deferred destruction is pending.
            host.releaseBrowserSurface()
            host.suppressCloseSignal = true
            host.destroy()
        }
        forgetStandalone(deviceId)
        setDetached(deviceId, false)
    }

    function closeStandaloneForDevice(deviceId) {
        DesktopBrowsers.close(deviceId)
        var host = window.standaloneWindows[deviceId]
        if (!host) {
            setPending(deviceId, false)
            setDetached(deviceId, false)
            return
        }
        host.releaseBrowserSurface()
        host.suppressCloseSignal = true
        host.close()
        host.destroy()
        forgetStandalone(deviceId)
        setDetached(deviceId, false)
    }

    function openStandaloneForDevice(device, quiet) {
        if (!device || !device.id) return
        // Android devices are shown by scrcpy, not by a web window.
        if (device.type === "android") { device.showScreen(); return }
        var deviceId = device.id
        if (DesktopBrowsers.usesNative(device)) {
            DesktopBrowsers.open(device, !quiet)
            return
        }
        var existing = window.standaloneWindows[deviceId]
        if (existing) {
            if (!quiet) existing.focusWindow()
            return
        }
        if (window.pendingStandaloneIds[deviceId]) return

        // Detach first. The actual Window is created on the next turn, after
        // DeviceWorkspace's Loader has synchronously torn down its WebEngineView.
        setPending(deviceId, true)
        setDetached(deviceId, true)
        Qt.callLater(function() {
            if (!window.detachedDeviceIds[deviceId]) {
                setPending(deviceId, false)
                return
            }
            setPending(deviceId, false)
            if (window.shuttingDown || !device || !device.id) {
                setDetached(deviceId, false)
                return
            }
            if (window.standaloneWindows[deviceId]) {
                if (!quiet) window.standaloneWindows[deviceId].focusWindow()
                return
            }
            var host = standaloneWindowComponent.createObject(null, { device: device, manager: deviceManager })
            if (!host) {
                setDetached(deviceId, false)
                return
            }
            rememberStandalone(deviceId, host)
            host.closedByUser.connect(function(closedId) {
                window.finishStandalone(closedId || deviceId, host)
            })
            host.deviceUnavailable.connect(function(unavailableId) {
                window.finishStandalone(unavailableId || deviceId, host)
            })
            host.show()
            if (!quiet) host.focusWindow()
        })
    }

    function closeAllStandaloneWindows() {
        var snapshot = copyMap(window.standaloneWindows)
        for (var deviceId in snapshot) {
            var host = snapshot[deviceId]
            if (!host) continue
            host.releaseBrowserSurface()
            host.suppressCloseSignal = true
            host.close()
            host.destroy()
        }
        window.standaloneWindows = ({})
        window.pendingStandaloneIds = ({})
    }

    Connections {
        target: Qt.application
        function onAboutToQuit() {
            if (!window.shuttingDown) {
                window.shuttingDown = true
                window.closeAllStandaloneWindows()
            }
        }
    }

    Connections {
        target: Automation
        function onApplicationsRequested(id) { window.showApplications(id) }
        function onLoginRequired(id) {
            var d = deviceManager.deviceById(id)
            if (DesktopBrowsers.usesNative(d)) { DesktopBrowsers.focusForLogin(id); return }
            var host = window.standaloneWindows[id]
            if (host) host.focusWindow()
        }
        function onLoginsRequested(id) { window.showLogins(id) }
    }

    ApplicationsWindow {
        id: applicationsWindow
        manager: deviceManager
        onLaunchRequested: function(id, url) {
            var device = deviceManager.deviceById(id)
            if (!device || device.type !== "web") return
            device.url = url
            deviceManager.startDevice(id)
            window.previewDevice(id, false)
        }
    }
    Connections {
        target: DesktopBrowsers
        function onOpened(id) { window.setDetached(id, true) }
        function onClosed(id) { window.setDetached(id, false) }
    }
    LoginsWindow { id: loginsWindow; manager: deviceManager }
    PhoneMenu { id: phoneMenu }

    Component {
        id: standaloneWindowComponent
        StandaloneDeviceWindow { }
    }
}
