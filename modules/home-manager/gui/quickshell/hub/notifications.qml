import Quickshell

// オーバーレイを使う構成で、外側の Niri に常駐して通知を受けるプロセス。
ShellRoot {
    NotificationStore {
        id: notifStore
    }

    NotificationPopups {
        store: notifStore
    }

    NotificationBridge {
        store: notifStore
    }
}
