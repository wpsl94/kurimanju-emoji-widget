import AppKit
import ApplicationServices

// 쿠리만쥬 이모지 위젯 v2
// - 배경색이 비쳐 이모지 색이 바래지 않도록 단색 패널 사용
// - 자주 쓰는 이모지 + 전체 카테고리(얼굴·사람·자연·음식·활동·여행·사물·기호·깃발)
// - 클릭하면 복사되고, 손쉬운 사용 권한이 있으면 커서 위치에 바로 붙여넣음

final class EmojiPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class EmojiButton: NSButton {
    var onRightClick: ((EmojiButton, NSEvent) -> Void)?
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        font = .systemFont(ofSize: 22)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(self, event)
    }
}

final class TabButton: NSButton {
    var isSelectedTab = false {
        didSet { refresh() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        font = .systemFont(ofSize: 12, weight: .medium)
        wantsLayer = true
        layer?.cornerRadius = 12
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func refresh() {
        if isSelectedTab {
            layer?.backgroundColor = NSColor.white.cgColor
            contentTintColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        } else {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
            contentTintColor = NSColor.white.withAlphaComponent(0.85)
        }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class RootView: NSView {
    var onRightClick: ((NSEvent) -> Void)?
    private var startMouse: NSPoint?
    private var startOrigin: NSPoint?

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 18, yRadius: 18)
        NSColor(calibratedRed: 0.125, green: 0.125, blue: 0.137, alpha: 1).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.10).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        // 제목 영역을 잡고 끌 때만 창을 옮긴다.
        let point = convert(event.locationInWindow, from: nil)
        guard point.y > bounds.height - 40 else { return }
        startMouse = NSEvent.mouseLocation
        startOrigin = window?.frame.origin
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouse, let startOrigin, let window else { return }
        let now = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(
            x: startOrigin.x + now.x - startMouse.x,
            y: startOrigin.y + now.y - startMouse.y
        ))
    }

    override func mouseUp(with event: NSEvent) {
        if let origin = window?.frame.origin {
            UserDefaults.standard.set(Double(origin.x), forKey: "emoji.x")
            UserDefaults.standard.set(Double(origin.y), forKey: "emoji.y")
        }
        startMouse = nil
        startOrigin = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSSearchFieldDelegate {
    private var panel: EmojiPanel!
    private var root: RootView!
    private var titleLabel: NSTextField!
    private var searchField: NSSearchField!
    private var collapseButton: NSButton!
    private var tabContainer: NSView!
    private var scrollView: NSScrollView!
    private var gridView: FlippedView!
    private var statusLabel: NSTextField!
    private var statusTimer: Timer?
    private var collapsed = false
    private var selectedTab = "자주"
    private var tabButtons: [TabButton] = []

    private let defaults = UserDefaults.standard
    private let columns = 8
    private let cell: CGFloat = 38
    private let padding: CGFloat = 14
    private let scrollerGutter: CGFloat = 14
    private let currentVersion = 3
    private let updateBase = "https://raw.githubusercontent.com/wpsl94/kurimanju-emoji-widget/main"
    private let headerHeight: CGFloat = 40
    private let tabsHeight: CGFloat = 62

    private let defaultEmojis = [
        "🤍", "❤️", "🖤", "✨", "🌸", "🌿", "🥹", "😭",
        "😂", "🥰", "🫶", "🙏", "☕️", "🍰", "🍓", "🎀",
        "💌", "📸", "🌷", "🕊️", "🍀", "👍", "🔥", "💭"
    ]

    private var favorites: [String] {
        get {
            if let saved = defaults.stringArray(forKey: "emoji.list"), !saved.isEmpty {
                return saved
            }
            return defaultEmojis
        }
        set { defaults.set(newValue, forKey: "emoji.list") }
    }

    private var autoPaste: Bool {
        get { defaults.object(forKey: "emoji.autoPaste") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "emoji.autoPaste") }
    }

    private var tabTitles: [String] {
        ["자주"] + emojiCategories.map { $0.title }
    }

    // 한글 검색어 → 영문 이름 조각. 캡션 쓸 때 자주 찾는 것 위주.
    private var koreanAliases: [String: [String]] {
        [
            "꽃": ["flower", "blossom", "rose", "tulip", "sunflower", "hibiscus", "bouquet"],
            "장미": ["rose"], "튤립": ["tulip"], "해바라기": ["sunflower"],
            "벚꽃": ["cherry blossom"], "부케": ["bouquet"], "꽃다발": ["bouquet"],
            "잎": ["leaf", "leaves"], "나무": ["tree"], "나비": ["butterfly"],
            "새": ["bird", "dove"], "리본": ["ribbon", "bow"],
            "하트": ["heart"], "사랑": ["heart", "love", "kiss"],
            "웃음": ["grinning", "smiling", "laugh", "joy", "smile"],
            "울음": ["cry", "tear", "sob"], "눈물": ["tear", "cry"],
            "놀람": ["surprised", "astonished", "open mouth"],
            "졸림": ["sleep", "tired", "yawning"], "피곤": ["tired", "weary", "sleep"],
            "화남": ["angry", "rage", "pouting"], "뿌듯": ["smiling", "relieved"],
            "커피": ["coffee", "hot beverage"], "차": ["tea"], "와인": ["wine"],
            "케이크": ["cake"], "빵": ["bread", "croissant"], "과일": ["apple", "peach", "strawberry", "lemon", "grapes", "cherries"],
            "딸기": ["strawberry"], "복숭아": ["peach"], "레몬": ["lemon"],
            "고양이": ["cat"], "강아지": ["dog"], "토끼": ["rabbit", "bunny"],
            "곰": ["bear"], "돼지": ["pig"], "펭귄": ["penguin"],
            "별": ["star", "sparkles"], "반짝": ["sparkles", "glowing star", "dizzy"],
            "달": ["moon"], "해": ["sun"], "구름": ["cloud"],
            "비": ["rain", "umbrella"], "눈": ["snow", "snowman", "snowflake"],
            "무지개": ["rainbow"], "바다": ["ocean", "wave", "beach"],
            "크리스마스": ["christmas", "santa", "snowman"], "트리": ["christmas tree", "evergreen"],
            "웨딩": ["wedding", "bride", "ring", "bouquet"], "신부": ["bride", "veil"],
            "반지": ["ring"], "드레스": ["dress"], "구두": ["shoe", "heel"],
            "축하": ["party", "confetti", "tada", "balloon"], "선물": ["gift", "present"],
            "감사": ["pray", "folded hands", "heart hands"], "기도": ["pray", "folded hands"],
            "손": ["hand", "hands"], "박수": ["clap"], "엄지": ["thumbs"],
            "카메라": ["camera"], "사진": ["camera", "framed picture"],
            "여행": ["airplane", "luggage", "map", "compass"], "비행기": ["airplane"],
            "집": ["house", "home"], "촛불": ["candle"], "불": ["fire"],
            "음악": ["musical", "music", "note"], "책": ["book"],
            "돈": ["money", "dollar"], "시계": ["clock", "watch"],
            "체크": ["check", "heavy check"], "엑스": ["cross mark"],
            "물음표": ["question"], "느낌표": ["exclamation"],
            "흰색": ["white"], "검정": ["black"], "분홍": ["pink"], "빨강": ["red"],
            "노랑": ["yellow"], "초록": ["green"], "파랑": ["blue"], "보라": ["purple"],
            "아기": ["baby"], "엄마": ["woman", "mother"], "커플": ["couple", "kiss"],
            "겨울": ["snow", "scarf", "gloves"], "여름": ["sun", "beach", "ice cream"],
            "봄": ["blossom", "flower", "seedling"], "가을": ["fallen leaf", "maple"],
            "밤": ["night", "moon", "star"], "아침": ["sunrise", "sun"],
        ]
    }

    private var currentItems: [EmojiItem] {
        let query = searchField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if !query.isEmpty {
            let terms = koreanAliases
                .filter { $0.key.contains(query) || query.contains($0.key) }
                .flatMap { $0.value }
            return emojiCategories.flatMap { $0.items }
                .filter { item in
                    let name = item.name.lowercased()
                    return name.contains(query) || terms.contains { name.contains($0) }
                }
        }
        if selectedTab == "자주" {
            return favorites.map { EmojiItem(emoji: $0, name: "") }
        }
        return emojiCategories.first { $0.title == selectedTab }?.items ?? []
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildPanel()
        panel.orderFrontRegardless()
    }

    private func contentHeight() -> CGFloat {
        if collapsed { return 0 }
        let rows = max(1, Int(ceil(Double(currentItems.count) / Double(columns))))
        let needed = CGFloat(rows) * cell
        return min(needed, cell * 8)
    }

    private func panelSize() -> NSSize {
        let width = padding * 2 + CGFloat(columns) * cell + scrollerGutter
        if collapsed {
            return NSSize(width: width, height: headerHeight)
        }
        return NSSize(
            width: width,
            height: headerHeight + tabsHeight + contentHeight() + padding
        )
    }

    private func buildPanel() {
        let size = panelSize()
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let savedX = defaults.object(forKey: "emoji.x") as? Double
        let savedY = defaults.object(forKey: "emoji.y") as? Double
        let origin = NSPoint(
            x: savedX.map { CGFloat($0) } ?? screen.maxX - size.width - 24,
            y: savedY.map { CGFloat($0) } ?? screen.maxY - size.height - 24
        )

        panel = EmojiPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .darkAqua)

        root = RootView(frame: NSRect(origin: .zero, size: size))
        root.onRightClick = { [weak self] event in self?.showMenu(event) }
        panel.contentView = root

        titleLabel = NSTextField(labelWithString: "이모지")
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = .white
        root.addSubview(titleLabel)

        searchField = NSSearchField()
        searchField.placeholderString = "검색 · 꽃, 하트, 커피, heart"
        searchField.font = .systemFont(ofSize: 12)
        searchField.delegate = self
        searchField.focusRingType = .none
        root.addSubview(searchField)

        collapseButton = NSButton(title: "–", target: self, action: #selector(toggleCollapsed))
        collapseButton.isBordered = false
        collapseButton.font = .systemFont(ofSize: 16, weight: .medium)
        collapseButton.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        root.addSubview(collapseButton)

        tabContainer = NSView()
        root.addSubview(tabContainer)
        buildTabs()

        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        gridView = FlippedView()
        scrollView.documentView = gridView
        root.addSubview(scrollView)

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .white
        statusLabel.alignment = .center
        statusLabel.wantsLayer = true
        statusLabel.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        statusLabel.layer?.cornerRadius = 12
        statusLabel.isHidden = true
        root.addSubview(statusLabel)

        layout()
        rebuildGrid()
    }

    private func buildTabs() {
        tabButtons.forEach { $0.removeFromSuperview() }
        tabButtons = []
        for title in tabTitles {
            let button = TabButton()
            button.title = title
            button.target = self
            button.action = #selector(tabClicked(_:))
            button.isSelectedTab = (title == selectedTab)
            tabContainer.addSubview(button)
            tabButtons.append(button)
        }
    }

    private func layout() {
        let size = panelSize()
        var frame = panel.frame
        frame.origin.y += frame.size.height - size.height
        frame.size = size
        panel.setFrame(frame, display: true)
        root.frame = NSRect(origin: .zero, size: size)
        root.needsDisplay = true

        let headerY = size.height - headerHeight
        titleLabel.frame = NSRect(x: padding + 2, y: headerY + 10, width: 52, height: 20)
        searchField.isHidden = collapsed
        searchField.frame = NSRect(x: padding + 58, y: headerY + 7, width: size.width - padding * 2 - 58 - 28, height: 26)
        collapseButton.frame = NSRect(x: size.width - padding - 22, y: headerY + 6, width: 24, height: 26)

        tabContainer.isHidden = collapsed
        tabContainer.frame = NSRect(
            x: padding,
            y: headerY - tabsHeight,
            width: size.width - padding * 2,
            height: tabsHeight
        )
        layoutTabs()

        scrollView.isHidden = collapsed
        scrollView.frame = NSRect(
            x: padding,
            y: padding - 4,
            width: CGFloat(columns) * cell + scrollerGutter,
            height: contentHeight()
        )

        statusLabel.frame = NSRect(x: (size.width - 170) / 2, y: 12, width: 170, height: 24)
    }

    private func layoutTabs() {
        // 탭 10개를 두 줄로 나눈다.
        let perRow = 5
        let gap: CGFloat = 6
        let width = (tabContainer.bounds.width - gap * CGFloat(perRow - 1)) / CGFloat(perRow)
        for (index, button) in tabButtons.enumerated() {
            let rowFromTop = index / perRow
            let col = index % perRow
            let y = tabContainer.bounds.height - CGFloat(rowFromTop + 1) * 26 - CGFloat(rowFromTop) * gap + 2
            button.frame = NSRect(
                x: CGFloat(col) * (width + gap),
                y: y,
                width: width,
                height: 24
            )
        }
    }

    private func rebuildGrid() {
        gridView.subviews.forEach { $0.removeFromSuperview() }
        let items = currentItems
        let rows = max(1, Int(ceil(Double(items.count) / Double(columns))))
        gridView.frame = NSRect(
            x: 0,
            y: 0,
            width: CGFloat(columns) * cell,
            height: CGFloat(rows) * cell
        )
        for (index, item) in items.enumerated() {
            let col = index % columns
            let row = index / columns
            let button = EmojiButton(frame: NSRect(
                x: CGFloat(col) * cell + 1,
                y: CGFloat(row) * cell + 1,
                width: cell - 2,
                height: cell - 2
            ))
            button.title = item.emoji
            button.target = self
            button.action = #selector(emojiClicked(_:))
            button.toolTip = item.name.isEmpty ? "클릭하면 복사·입력" : item.name
            button.onRightClick = { [weak self] btn, event in
                self?.showEmojiMenu(btn, event: event)
            }
            gridView.addSubview(button)
        }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        layout()
    }

    func controlTextDidChange(_ obj: Notification) {
        rebuildGrid()
    }

    @objc private func tabClicked(_ sender: TabButton) {
        selectedTab = sender.title
        searchField.stringValue = ""
        for button in tabButtons {
            button.isSelectedTab = (button.title == selectedTab)
        }
        rebuildGrid()
    }

    @objc private func emojiClicked(_ sender: NSButton) {
        let emoji = sender.title
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(emoji, forType: .string)

        guard autoPaste else {
            showStatus("\(emoji) 복사됐어요")
            return
        }
        guard AXIsProcessTrusted() else {
            showStatus("복사됐어요 · ⌘V")
            return
        }

        if NSApp.isActive {
            // 검색창을 쓰느라 이 앱이 활성화된 경우, 원래 앱으로 포커스를 돌려준 뒤 붙여넣는다.
            NSApp.hide(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.sendPaste()
                self?.panel.orderFrontRegardless()
                self?.showStatus("\(emoji) 입력됐어요")
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.sendPaste()
                self?.showStatus("\(emoji) 입력됐어요")
            }
        }
    }

    private func sendPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9 // V
        if let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) {
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func showStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = false
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            self?.statusLabel.isHidden = true
        }
    }

    @objc private func toggleCollapsed() {
        collapsed.toggle()
        collapseButton.title = collapsed ? "+" : "–"
        layout()
    }

    private func showEmojiMenu(_ button: EmojiButton, event: NSEvent) {
        let emoji = button.title
        let menu = NSMenu()
        let isFavorite = favorites.contains(emoji)
        let title = isFavorite ? "자주 쓰는 이모지에서 빼기" : "자주 쓰는 이모지에 추가"
        let item = NSMenuItem(title: title, action: #selector(menuToggleFavorite(_:)), keyEquivalent: "")
        item.representedObject = emoji
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    @objc private func menuToggleFavorite(_ sender: NSMenuItem) {
        guard let emoji = sender.representedObject as? String else { return }
        var list = favorites
        if let index = list.firstIndex(of: emoji) {
            list.remove(at: index)
        } else {
            list.insert(emoji, at: 0)
            list = Array(list.prefix(36))
        }
        favorites = list
        if selectedTab == "자주" { rebuildGrid() }
        showStatus("자주 목록을 바꿨어요")
    }

    private func showMenu(_ event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(withTitle: "자주 쓰는 이모지 편집…", action: #selector(menuEdit), keyEquivalent: "")
        let pasteTitle = autoPaste ? "커서에 바로 입력 끄기" : "커서에 바로 입력 켜기"
        menu.addItem(withTitle: pasteTitle, action: #selector(menuTogglePaste), keyEquivalent: "")
        if !AXIsProcessTrusted() {
            menu.addItem(withTitle: "바로 입력 권한 허용하기…", action: #selector(menuAccessibility), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "자주 목록 기본으로 되돌리기", action: #selector(menuResetEmojis), keyEquivalent: "")
        menu.addItem(withTitle: "오른쪽 위로 위치 초기화", action: #selector(menuResetPosition), keyEquivalent: "")
        menu.addItem(withTitle: "업데이트 확인…", action: #selector(menuUpdate), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "종료", action: #selector(menuQuit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        NSMenu.popUpContextMenu(menu, with: event, for: root)
    }

    @objc private func menuEdit() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "자주 쓰는 이모지"
        alert.informativeText = "원하는 이모지를 띄어쓰기로 구분해 적어주세요. 최대 36개까지 보여요."
        alert.addButton(withTitle: "저장")
        alert.addButton(withTitle: "취소")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 64))
        field.stringValue = favorites.joined(separator: " ")
        field.font = .systemFont(ofSize: 20)
        field.placeholderString = "🤍 ✨ 🌸 🥹 ☕️"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if alert.runModal() == .alertFirstButtonReturn {
            let parsed = field.stringValue
                .split(whereSeparator: { $0.isWhitespace })
                .flatMap { Array($0) }
                .map(String.init)
            if !parsed.isEmpty {
                favorites = Array(parsed.prefix(36))
                selectedTab = "자주"
                searchField.stringValue = ""
                for button in tabButtons { button.isSelectedTab = (button.title == selectedTab) }
                collapsed = false
                collapseButton.title = "–"
                rebuildGrid()
                showStatus("저장됐어요")
            }
        }
    }

    @objc private func menuTogglePaste() {
        autoPaste.toggle()
        if autoPaste && !AXIsProcessTrusted() {
            requestAccessibility()
        }
        showStatus(autoPaste ? "바로 입력 켜짐" : "복사만 해요")
    }

    @objc private func menuAccessibility() {
        requestAccessibility()
    }

    private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        showStatus("권한을 켜주세요")
    }

    @objc private func menuResetEmojis() {
        favorites = defaultEmojis
        selectedTab = "자주"
        searchField.stringValue = ""
        for button in tabButtons { button.isSelectedTab = (button.title == selectedTab) }
        rebuildGrid()
        showStatus("기본으로 돌렸어요")
    }

    @objc private func menuResetPosition() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panelSize()
        panel.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 24, y: screen.maxY - size.height - 24))
        let origin = panel.frame.origin
        defaults.set(Double(origin.x), forKey: "emoji.x")
        defaults.set(Double(origin.y), forKey: "emoji.y")
    }

    @objc private func menuUpdate() {
        showStatus("업데이트 확인 중…")
        guard let versionURL = URL(string: updateBase + "/version.txt") else { return }
        URLSession.shared.dataTask(with: versionURL) { [weak self] data, _, error in
            guard let self else { return }
            DispatchQueue.main.async {
                guard error == nil, let data,
                      let text = String(data: data, encoding: .utf8),
                      let latest = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    self.showStatus("업데이트 확인 실패")
                    return
                }
                if latest <= self.currentVersion {
                    self.showStatus("이미 최신이에요")
                    return
                }
                self.downloadUpdate(version: latest)
            }
        }.resume()
    }

    private func downloadUpdate(version: Int) {
        showStatus("새 버전 받는 중…")
        let fm = FileManager.default
        let srcDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/KurimanjuEmoji/src")
        do { try fm.createDirectory(at: srcDir, withIntermediateDirectories: true) }
        catch { showStatus("업데이트 실패"); return }

        let files = ["main.swift", "EmojiData.swift", "build.command", "icon.png"]
        let group = DispatchGroup()
        var failed = false
        for name in files {
            guard let url = URL(string: updateBase + "/" + name) else { failed = true; continue }
            group.enter()
            URLSession.shared.dataTask(with: url) { data, response, error in
                defer { group.leave() }
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                guard error == nil, ok, let data, !data.isEmpty else { failed = true; return }
                do { try data.write(to: srcDir.appendingPathComponent(name)) }
                catch { failed = true }
            }.resume()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            if failed { self.showStatus("업데이트 실패"); return }
            self.showStatus("업데이트 중… 곧 다시 떠요")
            // 빌드 스크립트를 분리 실행하고 이 앱은 종료한다. 스크립트가 새 앱을 연다.
            let script = "sleep 1; cd \"\(srcDir.path)\" && /bin/zsh build.command"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = ["-c", script]
            do {
                try proc.run()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
            } catch {
                self.showStatus("업데이트 실패")
            }
        }
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
