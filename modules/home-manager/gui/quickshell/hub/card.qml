//@ pragma UseQApplication
import Quickshell

// qml-overlay-compositor の中でカードとして開くハブ。通知は notifications.qml のプロセスが受ける。
ShellRoot {
    NotificationMirror {
        id: notifStore
    }

    HubFloatingWindow {
        store: notifStore
    }
}
