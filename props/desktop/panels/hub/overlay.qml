//@ pragma UseQApplication
import Quickshell

// Niri のオーバーレイに置くハブ。通知の受信とポップアップも同じプロセスが持つ。
ShellRoot {
    NotificationStore {
        id: notifStore
    }

    NotificationPopups {
        store: notifStore
    }

    HubFloatingWindow {
        store: notifStore
    }
}
