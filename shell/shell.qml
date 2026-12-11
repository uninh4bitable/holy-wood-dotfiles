//@ pragma UseQApplication
//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray
// Greyscale text AA, as the desktop asks (font-antialiasing 'grayscale'). Unset, Qt picks subpixel
// whenever the portal is up when the process starts, so the same text changed look across restarts.

import QtQuick
import Quickshell
import Quickshell.Services.Notifications as NS
import "./windows" as Windows

ShellRoot {
    id: root

    Windows.Bar {
        id: barWindow
        // screen is resolved in Bar.qml: it needs SettingsManager, which lives inside the bar window.
    }

    Connections {
        target: Quickshell

        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup()
        }

        function onReloadFailed(errorString) {
            Quickshell.inhibitReloadPopup()
        }
    }

    NS.NotificationServer {
        id: notifySrv

        bodySupported: true
        bodyMarkupSupported: false
        bodyHyperlinksSupported: false
        bodyImagesSupported: false
        actionsSupported: true
        actionIconsSupported: false
        imageSupported: true
        persistenceSupported: true
        // The screen recorder's hints; Quickshell drops any hint not listed here.
        extraHints: ["x-mugen-quiet", "x-mugen-open"]
    }

    Connections {
        target: notifySrv

        function onNotification(n) {
            if (!n.summary && !n.body) {
                return
            }
            // Untracked, the object is freed as soon as this returns, taking its actions with it.
            n.tracked = true
            barWindow.notificationManager.addNotification(n)
        }
    }
}
