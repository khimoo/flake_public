import QtQuick
import QtQuick.Controls.Basic as QQC
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Calc.js" as Calc

// ハブの中身。外枠のウィンドウは HubWindow（全画面の layer-shell）か HubFloatingWindow（通常のウィンドウ）が持つ。
Item {
    id: hubWin

    required property var store
    // トレイのメニューを出す位置の基準になる Quickshell のウィンドウ。
    required property var hostWindow
    // true のとき、ハブは常に開いたまま置かれ、閉じる操作は dismissRequested で外枠に任せる。
    property bool embedded: false

    signal dismissRequested()

    property bool hubOpen: false
    property int currentTab: 0 // 0:All, 1:Windows, 2:Files, 3:Clipboard, 4:Vault, 5:Notify
    property string query: ""
    property int selectedIndex: 0

    property var workspaces: []
    property var niriWindows: []
    property int openGeneration: 0
    property bool windowsLoaded: false
    property var fileResults: []
    property var clipEntries: []
    property var vaultEntries: []
    property string vaultStatus: "" // "", "loading", or error/status message
    property bool vaultLoaded: false

    readonly property var tabDefs: [
        { id: "all", label: "All" },
        { id: "windows", label: "Windows" },
        { id: "files", label: "Files" },
        { id: "clipboard", label: "Clipboard" },
        { id: "vault", label: "Vault" },
        { id: "notify", label: "Notify" }
    ]

    // プレフィックス解析（どのタブでも = ? を解釈、All タブでは @ / ~ : も自動ルーティング）
    readonly property var parsedQuery: {
        var q = query;
        if (q.startsWith("=")) {
            return { mode: "calc", term: q.slice(1).trim(), raw: q };
        }
        if (q.startsWith("?")) {
            return { mode: "web", term: q.slice(1).trim(), raw: q };
        }
        if (currentTab === 0) {
            if (q.startsWith("@")) return { mode: "vault", term: q.slice(1).trim(), raw: q };
            if (q.startsWith("/") || q.startsWith("~")) return { mode: "files", term: q.slice(1).trim(), raw: q };
            if (q.startsWith(":")) return { mode: "clipboard", term: q.slice(1).trim(), raw: q };
            return { mode: "all", term: q.trim(), raw: q };
        }
        var tabMode = tabDefs[currentTab].id;
        return { mode: tabMode, term: q.trim(), raw: q };
    }

    readonly property string effectiveMode: parsedQuery.mode
    readonly property string searchTerm: parsedQuery.term
    readonly property bool needsWindowList: hubOpen && (effectiveMode === "windows" || effectiveMode === "notify" || (effectiveMode === "all" && searchTerm.length > 0))

    readonly property var itemsModel: computeItems()

    Component.onCompleted: {
        if (!embedded) return;
        openHub();
        cardActiveChanged();
    }

    // Window.active はウィンドウのフォーカスを表し、オーバーレイの表示状態とは別なので、開閉は Niri のイベントで追う。
    property bool overlayVisible: !embedded
    property bool overlaySearchFocusRestored: false
    onOverlayVisibleChanged: {
        if (!overlayVisible) {
            overlaySearchFocusRestored = false;
            return;
        }
        if (!wsProc.running) wsProc.running = true;
        // オーバーレイを閉じている間に開閉されたウィンドウを、次の一覧で拾い直す。
        openGeneration++;
        windowsLoaded = false;
        refreshWindows();
        restoreOverlaySearchFocus();
    }

    Process {
        id: overlayEvents
        command: ["niri", "msg", "--json", "event-stream"]
        running: hubWin.embedded
        stdout: SplitParser {
            onRead: line => {
                if (line.indexOf("OverlayOpenedOrClosed") === -1) return;
                try {
                    hubWin.overlayVisible = JSON.parse(line).OverlayOpenedOrClosed.is_open === true;
                } catch (e) {}
            }
        }
        onExited: if (hubWin.embedded) overlayEventsRestart.restart()
    }

    Timer {
        id: overlayEventsRestart
        interval: 2000
        onTriggered: overlayEvents.running = true
    }

    function openHub() {
        query = "";
        currentTab = 0;
        selectedIndex = 0;
        vaultLoaded = false;
        vaultStatus = "";
        // 前回の候補や、閉じる前に始まった取得結果は再表示しない。
        openGeneration++;
        niriWindows = [];
        clipEntries = [];
        windowsLoaded = false;
        hubOpen = true;
        // 開いた直後に使うのは右カラムのワークスペース一覧だけ。
        if (!wsProc.running) wsProc.running = true;
        if (!embedded) focusTimer.restart();
    }

    function closeHub() {
        if (embedded) {
            openHub();
            dismissRequested();
            return;
        }
        hubOpen = false;
        query = "";
        selectedIndex = 0;
    }

    function toggleHub() {
        if (hubOpen) closeHub();
        else openHub();
    }

    function focusSearch() {
        searchInput.forceActiveFocus(Qt.OtherFocusReason);
    }

    function cardActiveChanged() {
        if (!Window.active) {
            overlaySearchFocusRestored = false;
            return;
        }
        // 表示状態のイベントを待たずに検索欄へフォーカスする。
        restoreOverlaySearchFocus();
        // ウィンドウ側のフォーカス更新がまだ終わっていなければ、次のイベントループで再試行する。
        Qt.callLater(restoreOverlaySearchFocus);
    }

    function restoreOverlaySearchFocus() {
        // 遅れて届く表示通知で、利用者が Tab などで移したフォーカスを戻さない。
        if (!embedded || !hubOpen || !Window.active || overlaySearchFocusRestored) return;
        focusSearch();
        overlaySearchFocusRestored = searchInput.activeFocus;
    }

    function switchTab(idx, keepTabBarFocus) {
        var next = (idx + tabDefs.length) % tabDefs.length;
        currentTab = next;
        selectedIndex = 0;
        if (tabDefs[next].id === "notify") {
            store.markAllRead();
        }
        ensureModeDataLoaded();
        if (keepTabBarFocus) {
            tabBarFocus.forceActiveFocus(Qt.TabFocusReason);
        } else {
            focusSearch();
        }
    }

    function handleEscape(event) {
        if (event.key === Qt.Key_Escape) {
            closeHub();
            event.accepted = true;
            return true;
        }
        return false;
    }

    function ensureModeDataLoaded() {
        var mode = effectiveMode;
        if (mode === "vault" && !vaultLoaded && vaultStatus !== "loading") {
            refreshVault();
        } else if (mode === "clipboard") {
            refreshClipboard();
        } else if (mode === "files") {
            fileSearchDebounce.restart();
        }
    }

    onEffectiveModeChanged: {
        selectedIndex = 0;
        if (hubOpen) {
            if (effectiveMode === "notify") {
                store.markAllRead();
            }
            ensureModeDataLoaded();
        }
    }

    onSearchTermChanged: {
        selectedIndex = 0;
        if (hubOpen && effectiveMode === "files") {
            fileSearchDebounce.restart();
        }
    }

    onNeedsWindowListChanged: refreshWindows()

    Timer {
        id: focusTimer
        interval: 30
        repeat: false
        onTriggered: hubWin.focusSearch()
    }

    Timer {
        id: fileSearchDebounce
        interval: 160
        repeat: false
        onTriggered: refreshFiles()
    }

    function refreshWindows() {
        // 成功した結果だけを使い回す。失敗時は次に一覧が必要になったとき再取得する。
        if (!needsWindowList || windowsLoaded || winProc.running) return;
        winProc.generation = openGeneration;
        winProc.running = true;
    }

    function refreshClipboard() {
        if (!hubOpen || effectiveMode !== "clipboard" || clipListProc.running) return;
        clipListProc.generation = openGeneration;
        clipListProc.running = true;
    }

    // ファイル検索の対象は user-dirs.dirs に登録されたホーム配下のフォルダ（デスクトップ・ダウンロード・画像など）に限る。
    // ホームそのもの（無効化された項目）やホーム外は対象にせず、ファイルが無ければ何も検索しない。
    function fileSearchRoots() {
        var home = Quickshell.env("HOME") || "";
        if (!home) return [];
        var roots = [];
        var lines = userDirsFile.text().split("\n");
        for (var i = 0; i < lines.length; i++) {
            var m = lines[i].match(/^XDG_[A-Z]+_DIR="(.*)"\s*$/);
            if (!m) continue;
            var dir = m[1].replace(/^\$HOME(?=\/|$)/, home).replace(/\/+$/, "");
            if (!dir.startsWith(home + "/") || dir.split("/").indexOf("..") >= 0) continue;
            if (roots.indexOf(dir) < 0) roots.push(dir);
        }
        return roots;
    }

    function refreshFiles() {
        if (fileProc.running) fileProc.running = false;
        var roots = fileSearchRoots();
        if (roots.length === 0) {
            fileResults = [];
            return;
        }
        var term = searchTerm;
        var args = ["fd", "--max-results", "40", "--exclude", ".git"];
        if (term.length === 0) {
            args = args.concat(["--max-depth", "2", "--", "."]);
        } else {
            args = args.concat(["--hidden", "--ignore-case", "--fixed-strings", "--", term]);
        }
        fileProc.command = args.concat(roots);
        fileProc.running = true;
    }

    FileView {
        id: userDirsFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/user-dirs.dirs"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }

    function refreshVault() {
        vaultStatus = "loading";
        if (vaultListProc.running) vaultListProc.running = false;
        vaultListProc.running = true;
    }

    Process {
        id: wsProc
        command: ["niri", "msg", "--json", "workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var parsed = JSON.parse(this.text);
                    parsed.sort(function(a, b) { return (a.idx || 0) - (b.idx || 0); });
                    hubWin.workspaces = parsed;
                } catch (e) {}
            }
        }
    }

    Process {
        id: winProc
        property int generation: 0
        command: ["niri", "msg", "--json", "windows"]
        stdout: StdioCollector { id: winOutput }
        onExited: (code, status) => {
            if (generation !== hubWin.openGeneration) {
                hubWin.refreshWindows();
                return;
            }
            if (!hubWin.hubOpen || code !== 0 || status !== 0) return;
            try {
                var parsed = JSON.parse(winOutput.text);
                if (Array.isArray(parsed)) {
                    hubWin.niriWindows = parsed;
                    hubWin.windowsLoaded = true;
                }
            } catch (e) {}
        }
    }

    Process {
        id: clipListProc
        property int generation: 0
        command: ["cliphist", "list"]
        stdout: StdioCollector { id: clipOutput }
        onExited: (code, status) => {
            if (generation !== hubWin.openGeneration) {
                hubWin.refreshClipboard();
                return;
            }
            if (!hubWin.hubOpen || code !== 0 || status !== 0) return;
            var lines = clipOutput.text.split("\n");
            var out = [];
            for (var i = 0; i < lines.length && out.length < 100; i++) {
                var line = lines[i];
                if (!line) continue;
                var tabIdx = line.indexOf("\t");
                if (tabIdx <= 0) continue;
                out.push({
                    clipId: line.slice(0, tabIdx),
                    preview: line.slice(tabIdx + 1).trim()
                });
            }
            hubWin.clipEntries = out;
        }
    }

    Process {
        id: fileProc
        stdout: StdioCollector {
            onStreamFinished: {
                var home = Quickshell.env("HOME") || "";
                var lines = this.text.split("\n");
                var out = [];
                for (var i = 0; i < lines.length; i++) {
                    var p = lines[i].trim();
                    if (!p) continue;
                    var display = (home && p.startsWith(home + "/")) ? ("~/" + p.slice(home.length + 1)) : p;
                    var parts = display.split("/");
                    var base = parts[parts.length - 1] || display;
                    out.push({ fullPath: p, display: display, basename: base });
                }
                hubWin.fileResults = out;
            }
        }
    }

    Process {
        id: vaultListProc
        command: ["qs-hub-vault", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var parsed = JSON.parse(this.text);
                    if (parsed.ok) {
                        hubWin.vaultEntries = parsed.items || [];
                        hubWin.vaultStatus = "";
                        hubWin.vaultLoaded = true;
                    } else {
                        hubWin.vaultEntries = [];
                        hubWin.vaultStatus = parsed.error || "rbw のロック解除または設定が必要です";
                        hubWin.vaultLoaded = true;
                    }
                } catch (e) {
                    hubWin.vaultEntries = [];
                    hubWin.vaultStatus = "rbw の出力を読み取れませんでした";
                    hubWin.vaultLoaded = true;
                }
            }
        }
    }

    function wsIndexMap() {
        var map = {};
        for (var i = 0; i < workspaces.length; i++) {
            map[workspaces[i].id] = workspaces[i].idx;
        }
        return map;
    }

    function computeItems() {
        var mode = effectiveMode;
        var term = searchTerm;
        var lower = term.toLowerCase();
        var list = [];

        if (mode === "calc") {
            var val = Calc.evaluate(term);
            if (val !== null) {
                list.push({
                    kind: "calc",
                    title: "= " + val,
                    subtitle: term + "  （Enter でコピー）",
                    badge: "Calc",
                    payload: val
                });
            }
            return list;
        }

        if (mode === "web") {
            if (term.length > 0) {
                list.push({
                    kind: "web",
                    title: "Web 検索: " + term,
                    subtitle: "Zen Browser の新しいタブで検索",
                    badge: "Web",
                    payload: term
                });
            }
            return list;
        }

        if (mode === "windows" || (mode === "all" && lower.length > 0)) {
            var wsMap = wsIndexMap();
            var wins = [];
            for (var wi = 0; wi < niriWindows.length; wi++) {
                var w = niriWindows[wi];
                if (w.app_id === "org.quickshell" && w.title === "Hub") continue;
                var wTitle = w.title || "";
                var wApp = w.app_id || "";
                var hay = (wTitle + " " + wApp).toLowerCase();
                if (lower.length === 0 || hay.indexOf(lower) !== -1) {
                    var isInOverlay = Boolean(w.is_in_overlay);
                    var wsIdx = wsMap[w.workspace_id] || 0;
                    wins.push({
                        kind: "window",
                        title: wTitle || wApp,
                        subtitle: wApp,
                        badge: isInOverlay ? "Overlay" : ("WS " + wsIdx),
                        wsIdx: wsIdx,
                        isInOverlay: isInOverlay,
                        payload: w.id
                    });
                }
            }
            wins.sort(function(a, b) { return a.wsIdx - b.wsIdx; });
            if (mode === "windows") {
                return wins;
            }
            for (var k = 0; k < wins.length && k < 6; k++) {
                list.push(wins[k]);
            }
        }

        if (mode === "all") {
            var apps = DesktopEntries.applications.values;
            var prefixMatches = [];
            var subMatches = [];
            for (var ai = 0; ai < apps.length; ai++) {
                var app = apps[ai];
                if (app.noDisplay) continue;
                var name = app.name || "";
                var comment = app.comment || app.genericName || "";
                var kws = app.keywords ? app.keywords.join(" ") : "";
                var nameL = name.toLowerCase();
                var allL = (name + " " + comment + " " + kws).toLowerCase();
                if (lower.length === 0 || allL.indexOf(lower) !== -1) {
                    var item = {
                        kind: "app",
                        title: name,
                        subtitle: comment,
                        badge: "App",
                        icon: app.icon ? Quickshell.iconPath(app.icon, true) : "",
                        payload: app
                    };
                    if (lower.length > 0 && nameL.startsWith(lower)) prefixMatches.push(item);
                    else subMatches.push(item);
                }
                // 検索語が無いときの一覧は、アプリだけにして短く保つ。
                if (lower.length === 0) continue;
                for (var aj = 0; aj < app.actions.length; aj++) {
                    var action = app.actions[aj];
                    var actionTitle = name + ": " + action.name;
                    var actionTitleL = actionTitle.toLowerCase();
                    if (actionTitleL.indexOf(lower) === -1) continue;
                    var actionIcon = action.icon || app.icon;
                    var actionItem = {
                        kind: "app",
                        title: actionTitle,
                        subtitle: comment,
                        badge: "Action",
                        icon: actionIcon ? Quickshell.iconPath(actionIcon, true) : "",
                        payload: {
                            command: action.command,
                            workingDirectory: app.workingDirectory,
                            runInTerminal: app.runInTerminal
                        }
                    };
                    if (actionTitleL.startsWith(lower)) prefixMatches.push(actionItem);
                    else subMatches.push(actionItem);
                }
            }
            prefixMatches.sort(function(a, b) { return a.title.localeCompare(b.title); });
            subMatches.sort(function(a, b) { return a.title.localeCompare(b.title); });
            list = list.concat(prefixMatches, subMatches);
            if (term.length > 0) {
                list.push({
                    kind: "web",
                    title: "Web 検索: " + term,
                    subtitle: "Zen Browser の新しいタブで検索",
                    badge: "Web",
                    payload: term
                });
            }
            return list;
        }

        if (mode === "files") {
            for (var fi = 0; fi < fileResults.length; fi++) {
                var f = fileResults[fi];
                list.push({
                    kind: "file",
                    title: f.basename,
                    subtitle: f.display,
                    badge: "File",
                    payload: f.fullPath
                });
            }
            return list;
        }

        if (mode === "clipboard") {
            for (var ci = 0; ci < clipEntries.length; ci++) {
                var c = clipEntries[ci];
                if (lower.length === 0 || c.preview.toLowerCase().indexOf(lower) !== -1) {
                    list.push({
                        kind: "clip",
                        title: c.preview,
                        subtitle: "Enter でクリップボードへコピー",
                        badge: "Clip",
                        payload: c.clipId
                    });
                }
            }
            return list;
        }

        if (mode === "vault") {
            for (var vi = 0; vi < vaultEntries.length; vi++) {
                var v = vaultEntries[vi];
                var vHay = ((v.name || "") + " " + (v.user || "") + " " + (v.folder || "")).toLowerCase();
                if (lower.length === 0 || vHay.indexOf(lower) !== -1) {
                    list.push({
                        kind: "vault",
                        title: v.name || "(無題)",
                        subtitle: (v.user || "") + (v.folder ? ("  [" + v.folder + "]") : ""),
                        badge: "Vault",
                        payload: v
                    });
                }
            }
            return list;
        }

        if (mode === "notify") {
            var hist = store.history;
            for (var ni = 0; ni < hist.length; ni++) {
                var n = hist[ni];
                var nHay = ((n.appName || "") + " " + (n.summary || "") + " " + (n.body || "")).toLowerCase();
                if (lower.length === 0 || nHay.indexOf(lower) !== -1) {
                    list.push({
                        kind: "notify",
                        title: (n.summary || n.appName),
                        subtitle: n.appName + " · " + n.timeText + (n.body ? (" — " + n.body) : ""),
                        badge: n.isCritical ? "重要" : "通知",
                        isCritical: n.isCritical,
                        payload: n
                    });
                }
            }
            return list;
        }

        return list;
    }

    function hasOverlayWindow(appName) {
        if (!appName) return false;
        var target = String(appName).toLowerCase();
        for (var i = 0; i < niriWindows.length; i++) {
            var w = niriWindows[i];
            if (!w.is_in_overlay) continue;
            var appId = String(w.app_id || "").toLowerCase();
            if (appId === target || appId.endsWith("." + target) || String(w.title || "").toLowerCase() === target) return true;
        }
        return false;
    }

    // 新しいウィンドウは見えている層に開くので、オーバーレイを閉じ終えてから起動する。
    function launchOutside(command, workingDirectory) {
        var argv = embedded
            ? ["sh", "-c", "niri msg action close-overlay; exec \"$@\"", "sh", ...command]
            : [...command];
        Launch.run({ command: argv, workingDirectory: workingDirectory || "" });
        closeHub();
    }

    function activateItem(item) {
        if (!item) return;
        if (item.kind === "app") {
            var entry = item.payload;
            // DesktopEntry.execute() は Terminal=true を無視するので、端末アプリ（yazi など）は
            // tty の無いまま起動して即終了する。xdg-terminal-exec で端末に包んで開く。
            launchOutside(entry.runInTerminal ? ["xdg-terminal-exec", ...entry.command] : entry.command, entry.workingDirectory);
        } else if (item.kind === "window") {
            Launch.run(["niri", "msg", "action", "focus-window", "--id", String(item.payload)]);
            if (!item.isInOverlay) closeHub();
        } else if (item.kind === "file") {
            launchOutside(["xdg-open", String(item.payload)]);
        } else if (item.kind === "clip") {
            Launch.run(["qs-hub-cliphist-copy", String(item.payload)]);
            closeHub();
        } else if (item.kind === "vault") {
            Launch.run(["qs-hub-vault", "copy-pass", String(item.payload.id)]);
            closeHub();
        } else if (item.kind === "calc") {
            Launch.run(["wl-copy", String(item.payload)]);
            closeHub();
        } else if (item.kind === "web") {
            launchOutside(["qs-hub-web-search", String(item.payload)]);
        } else if (item.kind === "notify") {
            store.invokeDefault(item.payload);
            // オーバーレイのアプリは自分のウィンドウを xdg-activation で前に出すので、ここで閉じると競合する。
            if (!hasOverlayWindow(item.payload && item.payload.appName)) closeHub();
        }
    }

    // 外クリックで閉じるための透明バックドロップ
    MouseArea {
        anchors.fill: parent
        enabled: !hubWin.embedded
        onClicked: hubWin.closeHub()
    }

    // 中央フローティングカード（モデル B: 左右 2 カラム）
    Rectangle {
        id: card
        anchors.centerIn: hubWin.embedded ? undefined : parent
        anchors.fill: hubWin.embedded ? parent : undefined
        width: Math.min(880, parent.width - 48)
        height: Math.max(0, Math.min(Math.max(540, rightCol.preferredHeight || 0), parent.height - 48))
        radius: hubWin.embedded ? 0 : Theme.radiusLarge
        color: Theme.base
        border.width: hubWin.embedded ? 0 : 1
        border.color: Theme.surface1
        clip: true

        // カード内クリックがバックドロップへ抜けないよう吸収する
        MouseArea {
            anchors.fill: parent
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // 左カラム: タブ・検索・操作メモ・アクションボタン・一覧
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 14
                spacing: 8

                // タブバー（Tab / Shift+Tab でここにフォーカスが当たった状態で ← / → により切替）
                FocusScope {
                    id: tabBarFocus
                    Layout.fillWidth: true
                    implicitHeight: 32
                    activeFocusOnTab: true

                    Keys.onPressed: function(event) {
                        if (hubWin.handleEscape(event)) return;
                        if (event.key === Qt.Key_Left) {
                            hubWin.switchTab(hubWin.currentTab - 1, true);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Right) {
                            hubWin.switchTab(hubWin.currentTab + 1, true);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            hubWin.focusSearch();
                            event.accepted = true;
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: "transparent"
                        border.width: tabBarFocus.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 4

                        Repeater {
                            model: hubWin.tabDefs

                            Rectangle {
                                id: tabBtn
                                required property var modelData
                                required property int index
                                readonly property bool active: hubWin.currentTab === index || (hubWin.currentTab === 0 && hubWin.effectiveMode === modelData.id && modelData.id !== "all")

                                implicitWidth: tabLabel.implicitWidth + 18
                                height: 28
                                radius: Theme.radiusSmall
                                color: active ? Theme.accentSoft : (tabMouse.containsMouse ? Theme.surface0 : "transparent")
                                border.width: active ? (tabBarFocus.activeFocus ? 2 : 1) : 0
                                border.color: Theme.accent

                                Text {
                                    id: tabLabel
                                    anchors.centerIn: parent
                                    text: {
                                        if (tabBtn.modelData.id === "notify" && hubWin.store.unreadCount > 0) {
                                            return tabBtn.modelData.label + " (" + hubWin.store.unreadCount + ")";
                                        }
                                        return tabBtn.modelData.label;
                                    }
                                    color: tabBtn.active ? Theme.accent : Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.bold: tabBtn.active
                                }

                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: hubWin.switchTab(tabBtn.index, false)
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }
                }

                // 検索窓（Tab / Shift+Tab は標準のフォーカス移動に譲る）
                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: Theme.radiusMedium
                    color: Theme.mantle
                    border.width: searchInput.activeFocus ? 2 : 1
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.surface1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            text: "󰍉"
                            color: Theme.accent
                            font.family: Theme.monoFamily
                            font.pixelSize: 15
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            focus: hubWin.embedded
                            activeFocusOnTab: true
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            selectionColor: Theme.accentSoft
                            selectedTextColor: Theme.text
                            clip: true
                            text: hubWin.query

                            onTextChanged: hubWin.query = text

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: parent.text.length === 0
                                text: "検索...（アプリ・ウィンドウ・ファイル・履歴・Vault）"
                                color: Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                            }

                            Keys.onPressed: function(event) {
                                var ctrl = Boolean(event.modifiers & Qt.ControlModifier);
                                if (event.key === Qt.Key_Escape) {
                                    hubWin.closeHub();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    if (hubWin.itemsModel.length > 0) {
                                        hubWin.selectedIndex = (hubWin.selectedIndex + 1) % hubWin.itemsModel.length;
                                        resultList.positionViewAtIndex(hubWin.selectedIndex, ListView.Contain);
                                    }
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up) {
                                    if (hubWin.itemsModel.length > 0) {
                                        hubWin.selectedIndex = (hubWin.selectedIndex - 1 + hubWin.itemsModel.length) % hubWin.itemsModel.length;
                                        resultList.positionViewAtIndex(hubWin.selectedIndex, ListView.Contain);
                                    }
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (hubWin.itemsModel.length > 0 && hubWin.selectedIndex < hubWin.itemsModel.length) {
                                        hubWin.activateItem(hubWin.itemsModel[hubWin.selectedIndex]);
                                    }
                                    event.accepted = true;
                                } else if (hubWin.effectiveMode === "vault" && ctrl && event.key === Qt.Key_U) {
                                    var itU = hubWin.itemsModel[hubWin.selectedIndex];
                                    if (itU && itU.kind === "vault") {
                                        Launch.run(["qs-hub-vault", "copy-user", String(itU.payload.id)]);
                                        hubWin.closeHub();
                                    }
                                    event.accepted = true;
                                } else if (hubWin.effectiveMode === "vault" && ctrl && event.key === Qt.Key_T) {
                                    var itT = hubWin.itemsModel[hubWin.selectedIndex];
                                    if (itT && itT.kind === "vault") {
                                        Launch.run(["qs-hub-vault", "copy-totp", String(itT.payload.id)]);
                                        hubWin.closeHub();
                                    }
                                    event.accepted = true;
                                } else if (hubWin.effectiveMode === "notify" && event.key === Qt.Key_Delete) {
                                    var itN = hubWin.itemsModel[hubWin.selectedIndex];
                                    if (itN && itN.kind === "notify") {
                                        hubWin.store.removeEntry(itN.payload.entryId);
                                        if (hubWin.selectedIndex >= hubWin.itemsModel.length) {
                                            hubWin.selectedIndex = Math.max(0, hubWin.itemsModel.length - 1);
                                        }
                                    }
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                }

                // プレフィックス・フォーカス操作メモ
                Text {
                    Layout.fillWidth: true
                    text: "@ Vault  / Files  : Clip  ? Web  = 電卓  Tab フォーカス移動  ←→ タブ/スライダー"
                    color: Theme.muted
                    font.family: Theme.monoFamily
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                // Notify タブの標準コントロール（Tab でそのままフォーカス到達）
                RowLayout {
                    visible: hubWin.effectiveMode === "notify"
                    Layout.fillWidth: true
                    spacing: 8

                    QQC.Button {
                        id: dndBtn
                        activeFocusOnTab: hubWin.effectiveMode === "notify"
                        implicitHeight: 28
                        leftPadding: 10
                        rightPadding: 10

                        onClicked: hubWin.store.dnd = !hubWin.store.dnd

                        Keys.onPressed: function(event) {
                            if (hubWin.handleEscape(event)) return;
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                dndBtn.clicked();
                                event.accepted = true;
                            }
                        }

                        background: Rectangle {
                            radius: Theme.radiusSmall
                            color: hubWin.store.dnd ? Theme.accentSoft : (dndBtn.hovered ? Theme.surface1 : Theme.surface0)
                            border.width: dndBtn.activeFocus ? 2 : (hubWin.store.dnd ? 1 : 0)
                            border.color: Theme.accent
                        }

                        contentItem: Text {
                            text: hubWin.store.dnd ? "󰂛 おやすみ中（ON）" : "󰂚 おやすみモード（OFF）"
                            color: hubWin.store.dnd ? Theme.accent : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    Item { Layout.fillWidth: true }

                    QQC.Button {
                        id: clearNotifBtn
                        visible: hubWin.store.history.length > 0
                        activeFocusOnTab: visible && hubWin.effectiveMode === "notify"
                        implicitHeight: 28
                        leftPadding: 10
                        rightPadding: 10

                        onClicked: hubWin.store.clearAll()

                        Keys.onPressed: function(event) {
                            if (hubWin.handleEscape(event)) return;
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                clearNotifBtn.clicked();
                                event.accepted = true;
                            }
                        }

                        background: Rectangle {
                            radius: Theme.radiusSmall
                            color: clearNotifBtn.hovered ? Theme.redSoft : Theme.surface0
                            border.width: clearNotifBtn.activeFocus ? 2 : 0
                            border.color: Theme.red
                        }

                        contentItem: Text {
                            text: "すべて消去"
                            color: Theme.red
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }

                // Vault 未解錠／状態バナー（解錠ボタンも標準 QQC.Button で Tab 到達）
                Rectangle {
                    visible: hubWin.effectiveMode === "vault" && hubWin.vaultStatus.length > 0
                    Layout.fillWidth: true
                    implicitHeight: vaultBannerRow.implicitHeight + 14
                    radius: Theme.radiusSmall
                    color: Theme.surface0

                    RowLayout {
                        id: vaultBannerRow
                        anchors.fill: parent
                        anchors.margins: 7
                        spacing: 8

                        Text {
                            text: hubWin.vaultStatus === "loading" ? "Bitwarden（rbw）を読み込み中..." : hubWin.vaultStatus
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        QQC.Button {
                            id: unlockBtn
                            visible: hubWin.vaultStatus !== "loading" && hubWin.vaultStatus.indexOf("未設定") === -1
                            activeFocusOnTab: visible && hubWin.effectiveMode === "vault"
                            implicitHeight: 26
                            leftPadding: 10
                            rightPadding: 10

                            onClicked: {
                                hubWin.vaultLoaded = false;
                                hubWin.closeHub();
                                Launch.run(["qs-hub-vault", "unlock"]);
                            }

                            Keys.onPressed: function(event) {
                                if (hubWin.handleEscape(event)) return;
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    unlockBtn.clicked();
                                    event.accepted = true;
                                }
                            }

                            background: Rectangle {
                                radius: Theme.radiusSmall
                                color: Theme.accent
                                border.width: unlockBtn.activeFocus ? 2 : 0
                                border.color: Theme.text
                            }

                            contentItem: Text {
                                text: "解錠 (rbw)"
                                color: "#11111b"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.bold: true
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }

                // メイン一覧
                ListView {
                    id: resultList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    model: hubWin.itemsModel
                    currentIndex: hubWin.selectedIndex

                    delegate: Rectangle {
                        id: rowItem
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === hubWin.selectedIndex

                        width: resultList.width
                        height: 46
                        radius: Theme.radiusMedium
                        color: selected ? Theme.accentSoft : (rowMouse.containsMouse ? Theme.surface0 : "transparent")
                        border.width: selected ? 1 : 0
                        border.color: Theme.accent

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            Image {
                                visible: Boolean(rowItem.modelData.icon && rowItem.modelData.icon.length > 0)
                                source: rowItem.modelData.icon || ""
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    text: rowItem.modelData.title
                                    color: rowItem.modelData.isCritical ? Theme.red : Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.bold: rowItem.selected
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: text.length > 0
                                    text: rowItem.modelData.subtitle || ""
                                    color: Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            // Vault 用の ID / TOTP コピーボタン
                            RowLayout {
                                visible: rowItem.modelData.kind === "vault"
                                spacing: 4

                                Rectangle {
                                    implicitWidth: 32
                                    height: 22
                                    radius: 4
                                    color: Theme.surface1
                                    Text {
                                        anchors.centerIn: parent
                                        text: "ID"
                                        color: Theme.text
                                        font.family: Theme.monoFamily
                                        font.pixelSize: 10
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Launch.run(["qs-hub-vault", "copy-user", String(rowItem.modelData.payload.id)]);
                                            hubWin.closeHub();
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 42
                                    height: 22
                                    radius: 4
                                    color: Theme.surface1
                                    Text {
                                        anchors.centerIn: parent
                                        text: "TOTP"
                                        color: Theme.text
                                        font.family: Theme.monoFamily
                                        font.pixelSize: 10
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Launch.run(["qs-hub-vault", "copy-totp", String(rowItem.modelData.payload.id)]);
                                            hubWin.closeHub();
                                        }
                                    }
                                }
                            }

                            // Notify 用の削除ボタン
                            Rectangle {
                                visible: rowItem.modelData.kind === "notify"
                                width: 22
                                height: 22
                                radius: 4
                                color: delNotifMouse.containsMouse ? Theme.redSoft : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    color: Theme.subtext
                                    font.pixelSize: 13
                                }

                                MouseArea {
                                    id: delNotifMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: hubWin.store.removeEntry(rowItem.modelData.payload.entryId)
                                }
                            }

                            // カテゴリバッジ
                            Rectangle {
                                visible: Boolean(rowItem.modelData.badge)
                                implicitWidth: badgeText.implicitWidth + 10
                                height: 20
                                radius: 4
                                color: rowItem.modelData.isCritical ? Theme.redSoft : Theme.surface0

                                Text {
                                    id: badgeText
                                    anchors.centerIn: parent
                                    text: rowItem.modelData.badge || ""
                                    color: rowItem.modelData.isCritical ? Theme.red : Theme.muted
                                    font.family: Theme.monoFamily
                                    font.pixelSize: 10
                                }
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            z: -1
                            onEntered: hubWin.selectedIndex = rowItem.index
                            onClicked: hubWin.activateItem(rowItem.modelData)
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: resultList.count === 0 && !(hubWin.effectiveMode === "vault" && hubWin.vaultStatus.length > 0)
                        text: {
                            if (hubWin.effectiveMode === "notify") return "通知履歴はありません";
                            if (hubWin.effectiveMode === "clipboard") return "クリップボード履歴はありません";
                            if (hubWin.effectiveMode === "calc") return "数式を入力してください（例: =1280*1.2）";
                            if (hubWin.effectiveMode === "web") return "検索語を入力してください（例: ?nix quickshell）";
                            return "一致する項目がありません";
                        }
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                    }
                }
            }

            // 縦の仕切り線
            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: Theme.surface0
            }

            // 右カラム: 時計・電池・WS・音量・明るさ・トレイ・電源（全要素が標準コントロール）
            RightColumn {
                id: rightCol
                hubWindow: hubWin.hostWindow
                hubOpen: hubWin.hubOpen && hubWin.overlayVisible
                workspaces: hubWin.workspaces
                onRequestClose: hubWin.closeHub()
            }
        }
    }
}
