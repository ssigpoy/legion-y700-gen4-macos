import Carbon
// SPDX-License-Identifier: BSD-2-Clause-Patent
import SwiftUI

enum TypingMode: String, Codable, CaseIterable {
    case system = "系统"
    case pinyin = "中文"
    case english = "英文"

    static func resolve(id: String, language: String, preferSystemChinese: Bool = false) -> Self {
        let name = id.lowercased()
        if name.contains("pinyin") || name.hasSuffix(".itabc") {
            return preferSystemChinese ? .system : .pinyin
        }
        if name.hasPrefix("com.apple.keylayout.") &&
            (language.hasPrefix("en") || ["com.apple.keylayout.abc", "com.apple.keylayout.us"].contains(name)) {
            return .english
        }
        return .system
    }
}
enum Board: String, Codable, CaseIterable {
    case full = "完整键盘"
    case touch = "触屏全拼"
    case nine = "九宫格"
    case digits = "数字"
    case symbols = "符号"

    static let mainLayouts: [Board] = [.full, .touch, .nine]

    var shortTitle: String {
        switch self {
        case .full: return "全键盘"
        case .touch: return "全拼"
        case .nine: return "九宫格"
        case .digits: return "数字"
        case .symbols: return "符号"
        }
    }
}

enum FullKeyboardStyle: String, Codable, CaseIterable {
    case centered = "平板居中（倒 T 方向键）"
    case standard = "标准 MacBook"
}
struct Shortcut: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = ""
    var key = "S"
    var command = true, shift = false, option = false, control = false
    var hold: Bool?
    var isHold: Bool { hold == true }
    var isVoice: Bool { id == Self.voice.id }
    static let voice = Shortcut(id: "豆包语音", name: "语音", key: "Z", command: false, control: true, hold: true)
    static let starters = [
        Shortcut(name: "复制", key: "C"), Shortcut(name: "粘贴", key: "V"), Shortcut(name: "剪切", key: "X"),
        Shortcut(name: "全选", key: "A"), Shortcut(name: "撤销", key: "Z"), Shortcut(name: "重做", key: "Z", shift: true),
        Shortcut(name: "查找", key: "F"), Shortcut(name: "保存", key: "S"), Shortcut(name: "切换应用", key: "Tab"),
        Shortcut(name: "新建标签", key: "T"), Shortcut(name: "关闭标签", key: "W"), Shortcut(name: "截取选区", key: "4", shift: true)
    ]
    var flags: CGEventFlags {
        var f = CGEventFlags()
        if command { f.insert(.maskCommand) }
        if shift { f.insert(.maskShift) }
        if option { f.insert(.maskAlternate) }
        if control { f.insert(.maskControl) }
        return f
    }
    var description: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + key
    }
}

struct Preferences: Codable, Equatable {
    static let tools = [
        "模式", "键盘", "表情", "选择", "复制", "粘贴", "全选", "撤销", "尺寸", "声音", "振动", "Fn", "关闭标签", "剪切", "重做", "简繁", "滑行", "设置",
    ]
    var order = tools
    static let oldHidden: Set<String> = ["剪切", "重做", "简繁", "滑行"]
    var hidden = oldHidden.union(["设置", "声音", "振动", "尺寸", "Fn"])
    var shortcuts = [Shortcut]()
    var voice: Shortcut?
    var localVoice: Bool?
    var speechLanguage: String?
    var voiceShortcut: Shortcut { localVoice == true ? .voice : voice ?? .voice }
    var voiceButtonTitle: String { voiceShortcut.isHold ? "按住说" : "语音" }
    private var addedStarters: Bool?

    // Fixed entries share the existing hidden set but never enter the scrollable
    // order. Both are visible in older preferences without rewriting that order.
    subscript(showsTool id: String) -> Bool {
        get { !hidden.contains(id) }
        set {
            if newValue { hidden.remove(id) } else { hidden.insert(id) }
        }
    }

    var pinnedLayouts: [Board]?

    func showsPinnedLayout(_ layout: Board) -> Bool {
        if let pinned = pinnedLayouts {
            return pinned.contains(layout)
        }
        return layout == qwerty || (layout == .nine && self[showsTool: Board.nine.rawValue])
    }

    mutating func setPinnedLayout(_ layout: Board, shown: Bool) {
        var current = pinnedLayouts ?? Board.mainLayouts.filter { showsPinnedLayout($0) }
        current = current.filter { Board.mainLayouts.contains($0) }
        if shown {
            if !current.contains(layout) {
                current.append(layout)
                current.sort {
                    (Board.mainLayouts.firstIndex(of: $0) ?? 0) < (Board.mainLayouts.firstIndex(of: $1) ?? 0)
                }
            }
        } else {
            current.removeAll { $0 == layout }
        }
        pinnedLayouts = current
        if layout == .nine { self[showsTool: Board.nine.rawValue] = shown }
    }

    func toolbarLayouts(compact: Bool) -> [Board] {
        if let pinned = pinnedLayouts {
            let valid = pinned.filter { Board.mainLayouts.contains($0) }
            if valid.isEmpty { return [] }
            if !compact || valid.count <= 2 { return valid }
            // In narrow panels (e.g., Nine-Key), show current + next pinned layout to avoid crowding.
            if let idx = valid.firstIndex(of: board) {
                let next = valid[(idx + 1) % valid.count]
                return [valid[idx], next]
            }
            return Array(valid.prefix(2))
        }
        // Hiding the tab leaves the current layout and its return path intact.
        guard self[showsTool: Board.nine.rawValue] else { return board == qwerty ? [] : [qwerty] }
        if compact && board == .touch { return [.touch, .nine] }
        return compact ? [board == .nine ? qwerty : .nine] : [qwerty, .nine]
    }

    mutating func addStarterKeys() {
        guard addedStarters != true else { return }
        let existing = Set(shortcuts.map(\.description))
        shortcuts += Shortcut.starters.filter { !existing.contains($0.description) }
        addedStarters = true
    }

    mutating func saveShortcut(_ item: Shortcut) {
        if item.isVoice { voice = item }
        else if let i = shortcuts.firstIndex(where: { $0.id == item.id }) { shortcuts[i] = item }
        else {
            shortcuts.insert(item, at: 0)
            order.insert(item.id, at: 0)
        }
    }

    mutating func removeShortcut(_ id: String) {
        order.removeAll { $0 == id }
        hidden.remove(id)
        shortcuts.removeAll { $0.id == id }
    }
    var letters = Board.full
    // Optional so existing Typing.v2 preferences decode without a migration.
    private var lastQwerty: Board?
    var qwerty: Board { (letters == .touch || (letters == .nine && lastQwerty == .touch)) ? .touch : .full }
    var board = Board.full {
        didSet {
            if board == .nine && (letters == .touch || letters == .full) { lastQwerty = letters }
            if board == .touch || board == .full || board == .nine { letters = board }
        }
    }
    var traditional = false, punctuation = true, glide = true, autoSpace = true
    var numberRow = false, spaceCursor = true, alternate = true
    var delay = 0.38
    var fuzzy = Set<String>()
    var sounds = UserDefaults.standard.object(forKey: "KeySounds") as? Bool ?? true
    var haptics = UserDefaults.standard.object(forKey: "KeyHaptics") as? Bool ?? true
    var auto = UserDefaults.standard.object(forKey: "AutoShowOnFocus") as? Bool ?? true
    var windowAvoidance: WindowAvoidanceMode?
    var expandWindowOnHide: Bool?
    var systemChinese: Bool?
    var fullStyle: FullKeyboardStyle?
    var showAccessBadge: Bool?
    var effectiveWindowAvoidance: WindowAvoidanceMode {
        get { windowAvoidance ?? .portrait }
        set { windowAvoidance = newValue }
    }
    var effectiveExpandWindowOnHide: Bool {
        get { expandWindowOnHide ?? true }
        set { expandWindowOnHide = newValue }
    }
    var usesSystemChinese: Bool {
        get { systemChinese == true }
        set { systemChinese = newValue }
    }
    var effectiveFullStyle: FullKeyboardStyle {
        get { fullStyle ?? .centered }
        set { fullStyle = newValue }
    }
    var showsAccessBadge: Bool {
        get { showAccessBadge == true }
        set { showAccessBadge = newValue }
    }
    // Switching temporarily to numbers or symbols should not move the keys.
    var usesNineSize: Bool {
        board == .nine || ((board == .digits || board == .symbols) && letters == .nine)
    }
    var usesTouchSize: Bool {
        board == .touch || ((board == .digits || board == .symbols) && letters == .touch)
    }
    var supportsGlide: Bool { board == .full || board == .touch }
}

@MainActor final class KeyboardState: ObservableObject {
    private static func loadPreferences() -> Preferences {
        var p = savedPreferences()
        p.addStarterKeys()
        return p
    }
    private static func savedPreferences() -> Preferences {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "Typing.v2"),
           let prefs = try? JSONDecoder().decode(Preferences.self, from: data) { return prefs }
        guard let data = defaults.data(forKey: "Typing.v1"),
              var old = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        // Move only the unchanged default toolbar. Preserve a user's pinned actions.
        if old.order == Preferences.tools && old.hidden == Preferences.oldHidden {
            old.hidden = Preferences().hidden
        }
        return old
    }
    // A preview has its own output and does not persist layout changes.
    @Published var previewText: String?
    @Published var shortcutNotice: String?
    @Published var settingsTab = 0
    @Published var editing: Shortcut?
    let shortcutPress = ShortcutPress()
    var shortcutDown: ((Shortcut, ShortcutPress.Owner?) -> Void)?
    var showPad: ((Bool) -> Void)?
    @Published var spellings = [String]()
    @Published var spelling: String?
    var filterSpelling: ((String?) -> Void)?
    enum Strip { case normal, layouts, more }
    @Published var strip = Strip.normal
    @Published var prefs = KeyboardState.loadPreferences() {
        didSet {
            defer { changed?(oldValue) }
            guard previewText == nil else { return }
            let defaults = UserDefaults.standard
            defaults.set(try? JSONEncoder().encode(prefs), forKey: "Typing.v2")
            defaults.set(prefs.auto, forKey: "AutoShowOnFocus")
            defaults.set(prefs.sounds, forKey: "KeySounds")
            defaults.set(prefs.haptics, forKey: "KeyHaptics")
        }
    }
    @Published var raw = ""
    private(set) var nineKeyOwner: pid_t?
    @Published private(set) var restartDigits = false
    @Published var choices = [Suggestion]()
    @Published var page = 0
    @Published var panel = "" {
        didSet { if oldValue != panel { showPad?(panel == "快捷键") } }
    }
    @Published var secure = false
    @Published var needsAccess = false
    @Published var windowFitted = false
    @Published var commitHint: String?
    @Published var fn = false
    @Published var size = ""
    @Published var loading = true
    @Published var restarting = false
    var keys = [String: CGKeyCode]()
    var changed: ((Preferences) -> Void)?
    var action: ((String) -> Void)?
    var pick: ((Int) -> Void)?
    @Published var sourceMode = TypingMode.system
    @Published var sourceName = "系统"
    var mode: TypingMode {
        if secure { return .system }
        if board == .nine || (previewText != nil && board == .full) { return .pinyin }
        return sourceMode
    }
    var usesNineSize: Bool { !secure && prefs.usesNineSize }
    var usesTouchSize: Bool { !secure && prefs.usesTouchSize }
    var showsNumberPad: Bool { board == .digits && prefs.letters == .nine && panel.isEmpty }
    var showsLayoutSwitch: Bool {
        !secure && strip == .normal && raw.isEmpty && panel.isEmpty
    }
    var canGlide: Bool { mode != .system && prefs.supportsGlide }
    var badge: String {
        if board == .nine || (previewText != nil && board == .full) { return prefs.traditional ? "繁" : "中" }
        switch sourceMode {
        case .english: return "EN"
        case .pinyin: return prefs.traditional ? "繁" : "中"
        case .system: return String(sourceName.prefix(3))
        }
    }
    var board: Board { secure ? .full : prefs.board }
    @Published private(set) var pageSize = 5
    func updatePageSize(for width: CGFloat) {
        let count = width < 420 ? 2 : width < 610 ? 3 : width < 710 ? 4 : 5
        if count != pageSize {
            page = page * pageSize / count
            pageSize = count
        }
    }
    // A key-up can arrive before the asynchronous focus probe sees the new app.
    func appendDigit(_ digit: Int, owner: pid_t?, lexicon: Lexicon?) {
        guard board == .nine, (2...9).contains(digit) else { return }
        if owner != nineKeyOwner || restartDigits { clear() }
        guard raw.count < 30 else { return }
        nineKeyOwner = owner
        raw += String(digit)
        refreshDigits(lexicon: lexicon)
    }

    func refreshDigits(lexicon: Lexicon?, spelling: String? = nil) {
        page = 0
        commitHint = nil
        self.spelling = spelling
        spellings = lexicon?.spellings(for: raw) ?? []
        choices = lexicon?.lookupDigits(raw, spelling: spelling, traditional: prefs.traditional) ?? []
        restartDigits = !raw.isEmpty && choices.isEmpty && spellings.isEmpty
            && lexicon?.canContinueDigits(raw) == false
        if raw.isEmpty { nineKeyOwner = nil }
    }

    func focusChanged(to pid: pid_t, attaching: Bool) {
        if attaching && board == .nine && nineKeyOwner == pid { return }
        clear()
    }

    func clear() {
        nineKeyOwner = nil
        if restartDigits { restartDigits = false }
        if commitHint != nil { commitHint = nil }
        if !spellings.isEmpty { spellings = [] }
        if spelling != nil { spelling = nil }
        if !raw.isEmpty { raw = "" }
        if !choices.isEmpty { choices = [] }
        if page != 0 { page = 0 }
    }
}

struct TopStrip: View {
    @ObservedObject var model: KeyboardState
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.colorScheme) private var colorScheme
    // The nine-key panel has its own neutral background inside the glass.
    // Its toolbar must follow that background rather than the window behind it.
    private var ink: Color {
        guard model.usesNineSize else { return .primary }
        return Color(white: colorScheme == .dark ? 0.95 : 0.10)
    }
    private var toolBackground: Color { model.usesNineSize ? .clear : .primary.opacity(0.055) }
    let icons = [
        "键盘": "keyboard", "表情": "face.smiling", "选择": "selection.pin.in.out", "复制": "doc.on.doc",
        "粘贴": "doc.on.clipboard", "全选": "text.badge.checkmark", "撤销": "arrow.uturn.backward",
        "重做": "arrow.uturn.forward", "关闭标签": "xmark.rectangle", "剪切": "scissors", "滑行": "scribble", "设置": "gearshape",
        "收起": "keyboard.chevron.compact.down", "授权": "lock.open", "取消": "xmark.circle", "声音": "speaker.wave.2",
        "振动": "waveform", WindowAvoidanceTool.id: WindowAvoidanceTool.symbol,
    ]
    @ViewBuilder func tool(_ id: String) -> some View {
        let p = model.prefs
        let title = (id == "模式"
                ? model.badge
                : id == "尺寸" ? model.size : id == "简繁" ? (p.traditional ? "繁" : "简") : id)
        let active =
            model.panel == id || (id == "Fn" && model.fn) || (id == "滑行" && p.glide && model.canGlide)
            || (id == "声音" && p.sounds) || (id == "振动" && p.haptics)
            || (id == WindowAvoidanceTool.id && model.windowFitted)
        if let item = p.shortcuts.first(where: { $0.id == id }) {
            ShortcutButton(model: model, shortcut: item) {
                Text(item.name).font(.system(size: 14, weight: .medium)).padding(.horizontal, 5)
                    .frame(minWidth: 36, minHeight: 32)
            }
        } else {
            Button {
                model.action?(id)
            } label: {
                Group {
                    if let symbol = icons[id] {
                        Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                    } else {
                        Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1).padding(.horizontal, 5)
                    }
                }
                .frame(minWidth: 36, minHeight: 32)
                .foregroundStyle(active || id == "授权" ? Color.accentColor : ink)
                .background(active ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
            }.help(
                id == "模式" ? "切换系统输入源 · " + model.sourceName
                    : id == WindowAvoidanceTool.id ? (model.windowFitted ? "恢复前台窗口" : "将前台窗口适配到键盘上方")
                    : id
            ).accessibilityLabel(title)
                .disabled(
                    (id == "滑行" && !model.canGlide) || (id == "简繁" && model.mode != .pinyin)
                        || (id == "Fn" && model.board != .full))
        }
    }
    private func layoutSwitch(_ layouts: [Board]) -> some View {
        HStack(spacing: 2) {
            ForEach(layouts, id: \.self) { layout in
                let selected = model.board == layout
                    || (layout == .nine && model.showsNumberPad)
                    || ((model.board == .digits || model.board == .symbols) && model.prefs.letters == layout)
                Button {
                    if model.board != layout {
                        model.action?(layout.rawValue)
                    } else if layout == .touch {
                        model.action?("切换全拼尺寸")
                    }
                } label: {
                    Text(layout.shortTitle)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(minWidth: 46, minHeight: 30)
                        .foregroundStyle(selected ? Color.accentColor : ink)
                        .background(selected ? Color.accentColor.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.help(layout == .touch && model.board == .touch ? "再次点击切换手机小尺寸 / 标准尺寸" : layout.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(2).background(toolBackground, in: RoundedRectangle(cornerRadius: 10))
            .fixedSize()
    }

    var body: some View {
        HStack(spacing: 4) {
            if !model.secure && model.panel != "快捷键" && model.previewText == nil && !(model.usesNineSize && !model.raw.isEmpty) {
                Button {
                    model.strip = model.strip == .normal ? .more : .normal
                } label: {
                    Image(systemName: model.strip == .normal ? "ellipsis" : "chevron.backward")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 36, height: 34).contentShape(Rectangle())
                }.help(model.strip == .normal ? "更多" : "返回")
                Divider().frame(height: 18)
            }
            if model.showsLayoutSwitch {
                let layouts = model.prefs.toolbarLayouts(compact: model.pageSize == 2 && model.previewText == nil)
                if !layouts.isEmpty { layoutSwitch(layouts) }
                if model.prefs[showsTool: Shortcut.voice.id] {
                    ShortcutButton(model: model, shortcut: model.prefs.voiceShortcut) {
                        HStack(spacing: 3) {
                            if !model.usesNineSize { Image(systemName: "mic.fill") }
                            Text(model.prefs.voiceButtonTitle)
                        }.font(.system(size: 13, weight: .medium))
                            .frame(width: 62, height: 32)
                            .background(toolBackground, in: RoundedRectangle(cornerRadius: 9))
                    }
                }
                if model.prefs[showsTool: "快捷键"] {
                    Button { model.action?("快捷键") } label: {
                        Text("快捷键").font(.system(size: 13, weight: .medium))
                            .frame(width: 50, height: 32)
                            .background(toolBackground, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }.help("打开组合快捷键")
                }
            }
            if model.secure {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                Text("安全输入")
                Spacer()
                tool("尺寸")
            } else if model.panel == "快捷键" {
                Button { model.action?("返回") } label: {
                    Label("返回", systemImage: "chevron.backward").frame(minHeight: 34)
                }
                Spacer(minLength: 2)
                Text(model.shortcutNotice ?? "快捷键").font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                Button("添加") { model.action?("添加快捷键") }.frame(minWidth: 42, minHeight: 34)
                Button("配置") { model.action?("配置快捷键") }.frame(minWidth: 42, minHeight: 34)
            } else if model.strip == .layouts {
                ForEach(Board.allCases, id: \.self) { layout in
                    Button {
                        model.action?(layout.rawValue)
                    } label: {
                        Text(model.usesNineSize && layout == .touch ? "全拼" :
                             model.usesNineSize && layout == .full ? "完整" : layout.rawValue)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(layout == model.board ? Color.accentColor : ink)
                            .background(layout == model.board ? Color.accentColor.opacity(0.15) : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }
                }
            } else if model.strip == .more {
                Button { model.action?("设置") } label: {
                    Label("设置", systemImage: "gearshape").frame(height: 34).padding(.horizontal, 8)
                        .contentShape(Rectangle())
                }
                Divider().frame(height: 18)
                tool("尺寸")
                tool("声音")
                tool("振动")
                if !model.usesNineSize { tool("Fn") }
                tool("键盘")
                Spacer(minLength: 0)
            } else if !model.raw.isEmpty {
                if let hint = model.commitHint {
                    Text(hint).font(.caption).lineLimit(2).frame(width: 80)
                } else if model.board == .nine {
                    Menu(model.spelling ?? model.spellings.first ?? "拼音") {
                        Button("全部读音") { model.filterSpelling?(nil) }
                        ForEach(model.spellings, id: \.self) { reading in
                            Button(reading) { model.filterSpelling?(reading) }
                        }
                        Divider()
                        Button("输入原始数字") { model.action?("原文") }
                    }.menuStyle(.borderlessButton).frame(width: 80, height: 34).help("按读音选字")
                } else {
                    Button(model.raw) { model.action?("原文") }.foregroundStyle(Color.accentColor)
                        .lineLimit(1).truncationMode(.head).frame(maxWidth: 120).help("输入原文")
                }
                Divider().frame(height: 20)
                if model.loading {
                    ProgressView().controlSize(.small)
                } else if model.choices.isEmpty {
                    Text(model.restartDigits ? "请重输或退格" : "继续拼写").foregroundStyle(.secondary)
                }
                ForEach(0..<model.pageSize, id: \.self) { n in
                    let i = model.page * model.pageSize + n
                    if model.choices.indices.contains(i) {
                        Button {
                            model.pick?(i)
                        } label: {
                            HStack(spacing: 3) {
                                if model.board != .nine {
                                    Text(String(n + 1)).font(.caption2).foregroundStyle(.secondary)
                                }
                                Text(model.choices[i].text).truncationMode(.middle).font(
                                    .system(size: 17, weight: n == 0 ? .semibold : .regular)
                                ).lineLimit(1).minimumScaleFactor(0.65)
                            }.padding(.horizontal, 5).frame(minWidth: 38, minHeight: 32)
                                .background(
                                    n == 0 ? Color.accentColor.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 9)
                                )
                                .contentShape(Rectangle())
                        }
                    }
                }
                Spacer(minLength: 0)
                Button {
                    model.page -= 1
                } label: {
                    Image(systemName: "chevron.left").frame(width: 30, height: 32)
                }.disabled(model.page == 0)
                Button {
                    model.page += 1
                } label: {
                    Image(systemName: "chevron.right").frame(width: 30, height: 32)
                }.disabled((model.page + 1) * model.pageSize >= model.choices.count)
                // The nine-key pad already has a dedicated cancel key.
                if model.board != .nine { tool("取消") }
            } else if model.showsLayoutSwitch, let notice = model.shortcutNotice {
                Text(notice).font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
            } else if model.previewText != nil {
                Spacer()
                Text(previewHint)
                    .foregroundStyle(model.usesNineSize ? ink : Color.secondary).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                if model.needsAccess && model.prefs.showsAccessBadge { tool("授权") }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(model.prefs.order.filter { model.prefs[showsTool: $0] }, id: \.self) { id in
                            tool(id)
                        }
                    }.fixedSize()
                }.frame(height: 34)
            }
            if model.previewText == nil && !model.secure && model.raw.isEmpty
                && model.strip == .normal && model.panel != "快捷键"
                && model.prefs[showsTool: WindowAvoidanceTool.id]
            {
                Divider().frame(height: 18)
                tool(WindowAvoidanceTool.id)
            }
            Divider().frame(height: 18)
            if model.previewText == nil {
                tool("收起")
            } else {
                Button { model.action?("退出试打") } label: {
                    Text("退出").frame(width: 40, height: 32).contentShape(Rectangle())
                }.help("退出试打").accessibilityLabel("退出试打")
            }
        }.buttonStyle(.plain).foregroundStyle(ink).padding(.horizontal, 6)
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: model.raw.isEmpty)
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: model.strip)
    }

    private var previewHint: String {
        if model.showsNumberPad { return model.pageSize == 2 ? "数字" : "数字键盘" }
        if model.board == .nine { return model.pageSize == 2 ? "试打" : "64426 → 你好" }
        if model.board == .full { return "nihao → 你好" }
        return "点「九宫格」返回"
    }
}

struct KeyboardSettings: View {
    @ObservedObject var model: KeyboardState

    private func toolbarToggle(_ id: String, title: String? = nil) -> some View {
        Toggle(title ?? id, isOn: $model.prefs[showsTool: id]).toggleStyle(.checkbox)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.previewText == nil {
                Picker("设置", selection: $model.settingsTab) {
                    Text("键盘").tag(0)
                    Text("书写").tag(1)
                    Text("中文").tag(2)
                    Text("快捷栏").tag(3)
                    Text("快捷键").tag(4)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 420).padding()
            } else {
                Text("试打配置 · 仅本次预览有效").padding()
            }
            Form {
                switch model.settingsTab {
                case 0:
                    Section("输入") {
                        LabeledContent("系统输入源") {
                            Button(model.sourceName) { model.action?("模式") }.help("切换系统输入源")
                        }
                        Picker("默认布局", selection: $model.prefs.board) {
                            ForEach(Board.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        Picker("完整键盘风格", selection: $model.prefs.effectiveFullStyle) {
                            ForEach(FullKeyboardStyle.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        Toggle("触屏全拼显示数字行", isOn: $model.prefs.numberRow).disabled(model.board != .touch)
                        Toggle("聚焦输入框时自动显示", isOn: $model.prefs.auto)
                        HStack {
                            Button("打开辅助功能设置…") { model.action?("授权") }
                            Spacer()
                            Button(model.restarting ? "正在重启…" : "重启输入法", systemImage: "arrow.clockwise") {
                                model.action?("重启输入法")
                            }
                            .disabled(model.restarting)
                            .help("重新启动触控键盘并检查辅助功能权限，保留当前设置")
                        }
                        Text("拖动键盘四角调节宽高，拖动键盘外侧的横条移动。内置文字和表情上屏需辅助功能权限，外接键盘始终使用系统输入源。").foregroundStyle(.secondary)
                    }
                    Section("按键反馈") {
                        Toggle("按键音", isOn: $model.prefs.sounds)
                        Toggle("触感反馈", isOn: $model.prefs.haptics)
                    }
                    Section("窗口适配") {
                        Picker("窗口自动避让键盘", selection: $model.prefs.effectiveWindowAvoidance) {
                            ForEach(WindowAvoidanceMode.allCases, id: \.self) { Text($0.rawValue) }
                        }
                        Toggle("收起键盘时自动充满屏幕", isOn: $model.prefs.effectiveExpandWindowOnHide)
                        Text("弹出键盘时将前台窗口调整到键盘上方，收起时自动恢复或充满屏幕；也可点顶栏「适配窗口」按钮手动触发。需辅助功能权限。").foregroundStyle(.secondary)
                    }
                case 1:
                    Section("手势") {
                        Toggle("滑行输入", isOn: $model.prefs.glide).disabled(!model.canGlide)
                        Toggle("英文滑行选词后添加空格", isOn: $model.prefs.autoSpace).disabled(
                            model.mode != .english || !model.canGlide || !model.prefs.glide)
                        Toggle("在空格键上横滑移动光标", isOn: $model.prefs.spaceCursor)
                        Text("在中文或英文的完整、触屏布局上连续划过字母，再点选候选。按住修饰键或长按出符号后不会触发滑行。").foregroundStyle(.secondary)
                    }
                    Section("长按") {
                        Toggle("长按输入键角符号", isOn: $model.prefs.alternate)
                        Slider(value: $model.prefs.delay, in: 0.25...0.8, step: 0.05) {
                            Text("等待 \(Int((model.prefs.delay*1000).rounded())) 毫秒")
                        }.disabled(!model.prefs.alternate)
                    }
                case 2:
                    Section("内置拼音") {
                        Toggle("全拼使用系统原生输入法", isOn: $model.prefs.usesSystemChinese)
                        Toggle("输出繁体中文", isOn: $model.prefs.traditional)
                        Toggle("使用中文标点", isOn: $model.prefs.punctuation)
                        Text("开启原生输入法后，完整键盘和触屏全拼直接使用系统候选栏，九宫格仍使用内置拼音。九宫格用 2–9 输入拼音，点左侧读音筛选，回车输入数字原文，空格选首词。").foregroundStyle(.secondary)
                    }
                    Section("模糊拼音") {
                        LazyVGrid(columns: [GridItem(), GridItem()], alignment: .leading, spacing: 12) {
                            ForEach(Lexicon.pairs, id: \.self) { rule in
                                Toggle(
                                    rule.replacingOccurrences(of: "/", with: "  ↔  "),
                                    isOn: Binding(
                                        get: { model.prefs.fuzzy.contains(rule) },
                                        set: {
                                            if $0 {
                                                model.prefs.fuzzy.insert(rule)
                                            } else {
                                                model.prefs.fuzzy.remove(rule)
                                            }
                                        })
                                ).toggleStyle(.checkbox)
                            }
                        }.padding(.vertical, 6)
                    }
                case 4:
                    ShortcutConfiguration(model: model)
                default:
                    Section("顶栏布局快速切换") {
                        ForEach(Board.mainLayouts, id: \.self) { layout in
                            Toggle(layout.rawValue + "（" + layout.shortTitle + "）", isOn: Binding(
                                get: { model.prefs.showsPinnedLayout(layout) },
                                set: { model.prefs.setPinnedLayout(layout, shown: $0) }
                            )).toggleStyle(.checkbox)
                        }
                        Text("可任意勾选 1–3 个布局直接显示在顶栏，方便一键切换；全部取消则隐藏布局切换条。").foregroundStyle(.secondary)
                    }
                    Section("顶栏固定入口") {
                        toolbarToggle(Shortcut.voice.id, title: model.prefs.voiceButtonTitle)
                        toolbarToggle("快捷键")
                        toolbarToggle(WindowAvoidanceTool.id)
                        Toggle("未授权提醒（锁图标）", isOn: $model.prefs.showsAccessBadge).toggleStyle(.checkbox)
                        Text("取消勾选只隐藏顶栏按钮，不影响对应功能或自动避让设置。").foregroundStyle(.secondary)
                    }
                    Section {
                        Button("添加组合快捷键…", systemImage: "plus") { model.editing = Shortcut() }
                        Text("按以下顺序显示，超出宽度时可横向滚动。也可从菜单栏右键打开设置。").foregroundStyle(.secondary)
                    }
                    Section {
                        ForEach(model.prefs.order, id: \.self) { id in
                            let custom = model.prefs.shortcuts.first { $0.id == id }
                            HStack {
                                toolbarToggle(id, title: custom.map { $0.name + "   " + $0.description })
                                Spacer()
                                if let custom {
                                    Button("编辑") { model.editing = custom }
                                    Button(role: .destructive) {
                                        var p = model.prefs
                                        p.removeShortcut(id)
                                        model.prefs = p
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                }
                                ForEach([-1, 1], id: \.self) { direction in
                                    let index = model.prefs.order.firstIndex(of: id) ?? 0
                                    Button {
                                        model.prefs.order.swapAt(index, index + direction)
                                    } label: {
                                        Image(systemName: direction == -1 ? "chevron.up" : "chevron.down")
                                    }
                                    .disabled(!model.prefs.order.indices.contains(index + direction))
                                }
                            }
                        }
                    }
                }
            }.formStyle(.grouped)
        }.frame(minWidth: 480, idealWidth: 540, minHeight: 410, idealHeight: 510)
            .sheet(item: $model.editing) { shortcut in ShortcutEditor(model: model, draft: shortcut) }
    }
}

private struct ShortcutEditor: View {
    @ObservedObject var model: KeyboardState
    @State var draft: Shortcut
    @FocusState private var naming: Bool
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(draft.isVoice ? "豆包语音快捷键" : "组合快捷键").font(.headline)
            if draft.isVoice {
                Text("请与豆包输入法的设置保持一致。按住适用于长按说话，点按适用于单次触发的免按模式。").foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("按钮名称（留空使用组合键）", text: $draft.name).textFieldStyle(.roundedBorder).focused($naming)
                    if model.previewText == nil {
                        Button {
                            naming = true
                            model.action?("输入名称")
                        } label: { Image(systemName: "keyboard") }.help("显示或隐藏触控键盘")
                    }
                }
            }
            Picker("触发方式", selection: Binding(get: { draft.isHold }, set: { draft.hold = $0 })) {
                Text("点按一次").tag(false)
                Text("按住，松开结束").tag(true)
            }.pickerStyle(.segmented)
            HStack {
                Toggle("⌃ Ctrl", isOn: $draft.control)
                Toggle("⌥ Opt", isOn: $draft.option)
                Toggle("⇧ Shift", isOn: $draft.shift)
                Toggle("⌘ Cmd", isOn: $draft.command)
                Picker("按键", selection: $draft.key) {
                    ForEach(model.keys.keys.sorted(), id: \.self) { Text($0) }
                }.labelsHidden().frame(width: 105)
            }.toggleStyle(.button)
            HStack {
                Text(draft.description).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    var p = model.prefs
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if draft.name.isEmpty { draft.name = draft.description }
                    p.saveShortcut(draft)
                    model.prefs = p
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(
                    model.keys[draft.key] == nil)
            }
        }.padding(22).frame(width: 470).onDisappear {
            if model.previewText == nil { model.action?("结束命名") }
        }
    }
}

enum PanelSizePreset: Int, CaseIterable {
    case compact = 0
    case standard = 1
    case wide = 2

    var title: String {
        switch self {
        case .compact:  return "紧凑"
        case .standard: return "标准"
        case .wide:     return "宽屏"
        }
    }

    func size(for vf: CGSize, nine: Bool, touch: Bool = false, numberRow: Bool = false) -> CGSize {
        if nine {
            // Four rows with three letter columns and a narrower editing column.
            // Scale the keypad as a unit, before adding the optional scratchpad.
            let maxHeight: CGFloat
            switch self {
            case .compact: maxHeight = min(350, vf.height * 0.44)
            case .standard: maxHeight = min(400, vf.height * 0.50)
            case .wide: maxHeight = min(450, vf.height * 0.56)
            }
            let ratio: CGFloat = 1.12
            let height = min(maxHeight, (vf.width - 16) / ratio)
            return CGSize(width: height * ratio, height: height)
        }
        if touch {
            // Mobile/tablet 26-key proportions (4 typing rows + 32-34pt iPhone-style chin bar + 44pt top bar):
            // - compact: true iPhone 16 Pro Max floating 26-key (~416x286pt, one-handed)
            // - standard/wide: iPad mini 8.3" full-width proportions (~50-54pt tall keys)
            let isPortrait = vf.height > vf.width
            if self == .compact {
                return NSSize(width: min(vf.width - 16, 416),
                              height: min(vf.height * 0.38, 286) + (numberRow ? 34 : 0))
            }
            if isPortrait {
                switch self {
                case .compact:
                    return NSSize(width: min(vf.width - 16, 416),
                                  height: min(vf.height * 0.38, 286) + (numberRow ? 34 : 0))
                case .standard:
                    return NSSize(width: min(vf.width - 16, 746),
                                  height: min(vf.height * 0.40, 314) + (numberRow ? 40 : 0))
                case .wide:
                    return NSSize(width: min(vf.width - 12, 750),
                                  height: min(vf.height * 0.44, 344) + (numberRow ? 44 : 0))
                }
            }
            switch self {
            case .compact:
                return NSSize(width: min(vf.width - 16, 416),
                              height: min(vf.height * 0.38, 286) + (numberRow ? 34 : 0))
            case .standard:
                return NSSize(width: min(vf.width - 28, 860),
                              height: min(vf.height * 0.43, 296) + (numberRow ? 38 : 0))
            case .wide:
                return NSSize(width: min(vf.width - 20, 1020),
                              height: min(vf.height * 0.46, 326) + (numberRow ? 42 : 0))
            }
        }
        switch self {
        case .compact:
            return NSSize(width: min(vf.width - 32, 740), height: min(vf.height * 0.36, 300))
        case .standard:
            return NSSize(width: min(vf.width - 28, 920), height: min(vf.height * 0.41, 350))
        case .wide:
            return NSSize(width: min(vf.width - 20, 1140), height: min(vf.height * 0.45, 390))
        }
    }
}

struct PanelSizing {
    enum Bucket {
        case full, touch, nine

        var prefix: String {
            switch self {
            case .full: return ""
            case .touch: return "Touch"
            case .nine: return "NineKey"
            }
        }
    }

    var preset: PanelSizePreset
    var custom: CGSize?
    var usingCustom: Bool
    var title: String { usingCustom && custom != nil ? "自定" : preset.title }

    init(bucket: Bucket, defaults: UserDefaults = .standard) {
        let prefix = bucket.prefix
        preset = PanelSizePreset(rawValue: defaults.object(forKey: prefix + "PanelSize") as? Int ?? 1) ?? .standard
        custom = defaults.string(forKey: prefix + "CustomPanelSize").map(NSSizeFromString)
        usingCustom = defaults.bool(forKey: prefix + "UsesCustomSize") && custom != nil
    }

    init(nine: Bool, defaults: UserDefaults = .standard) {
        self.init(bucket: nine ? .nine : .full, defaults: defaults)
    }

    func save(bucket: Bucket, defaults: UserDefaults = .standard) {
        let prefix = bucket.prefix
        defaults.set(preset.rawValue, forKey: prefix + "PanelSize")
        defaults.set(usingCustom, forKey: prefix + "UsesCustomSize")
        if let custom { defaults.set(NSStringFromSize(custom), forKey: prefix + "CustomPanelSize") }
    }

    func save(nine: Bool, defaults: UserDefaults = .standard) {
        save(bucket: nine ? .nine : .full, defaults: defaults)
    }

    mutating func cycle() {
        if usingCustom {
            usingCustom = false
            preset = .compact
        } else if preset == .wide && custom != nil {
            usingCustom = true
        } else {
            preset = PanelSizePreset.allCases[(preset.rawValue + 1) % PanelSizePreset.allCases.count]
        }
    }
}

enum KeyboardGeometry {
    enum Corner: CaseIterable {
        case topLeft, topRight, bottomLeft, bottomRight
        var left: Bool { self == .topLeft || self == .bottomLeft }
        var top: Bool { self == .topLeft || self == .topRight }
    }

    static func resized(_ frame: CGRect, corner: Corner, delta: CGPoint, in limit: CGRect,
                        nine: Bool = false, touch: Bool = false, previewHeight: CGFloat = 0) -> CGRect {
        let requested = CGSize(width: frame.width + (corner.left ? -delta.x : delta.x),
                               height: frame.height + (corner.top ? delta.y : -delta.y))
        let fitted = fit(requested, in: limit.size, nine: nine, touch: touch, previewHeight: previewHeight)
        let width = min(fitted.width, corner.left ? frame.maxX - limit.minX : limit.maxX - frame.minX)
        let height = min(fitted.height, corner.top ? limit.maxY - frame.minY : frame.maxY - limit.minY)
        return CGRect(x: corner.left ? frame.maxX - width : frame.minX,
                      y: corner.top ? frame.minY : frame.maxY - height, width: width, height: height)
    }

    static let gripSize = CGSize(width: 104, height: 30)

    static func gripFrame(for keyboard: CGRect, in screen: CGRect) -> CGRect {
        let above = keyboard.midY <= screen.midY
        return CGRect(x: keyboard.midX - gripSize.width / 2,
                      y: above ? keyboard.maxY : keyboard.minY - gripSize.height,
                      width: gripSize.width, height: gripSize.height)
    }

    static func fit(_ size: CGSize, in available: CGSize, nine: Bool = false,
                    touch: Bool = false, previewHeight: CGFloat = 0) -> CGSize {
        let minWidth: CGFloat = nine ? 384 : touch ? 360 : 530
        let minHeight: CGFloat = (nine ? 300 : touch ? 210 : 240) + previewHeight
        return CGSize(
            width: min(available.width, max(minWidth, size.width.rounded())),
            height: min(max(1, available.height - 2 * gripSize.height),
                        max(minHeight, size.height.rounded())))
    }

    static func frame(size: CGSize, bottomCenter: CGPoint, in limit: CGRect) -> CGRect {
        CGRect(x: max(limit.minX, min(bottomCenter.x - size.width / 2, limit.maxX - size.width)),
               y: max(limit.minY, min(bottomCenter.y, limit.maxY - size.height)),
               width: size.width, height: size.height)
    }
}

/// Pure phone/tablet 26-key QWERTY geometry:
/// - Equal 1.0u letter width across Q-P (10), A-L (9 with exact 0.5u side stagger), and Z-M (7).
/// - Symmetric Shift & Backspace (~1.5u) with extra side separation from Z and M.
/// - Clean Row 4 ([123, 符号, space(4.40u), comma, dot, return]) with compact left side.
/// - Authentic iPhone-style bottom chin row ([globe, emoji] on left, [size-toggle, dismiss] on right).
enum TouchKeyboardLayout {
    /// Main bottom typing row: [123, 符号, space, comma, dot, return] (exact sum = 10.0)
    static let bottomWeights: [CGFloat] = [1.15, 1.05, 4.40, 0.85, 0.85, 1.70]

    static func rowFrames(in bounds: CGRect, hasNumberRow: Bool) -> [[CGRect]] {
        let compactPhone = bounds.width < 500
        let padX: CGFloat = compactPhone ? 5 : 8
        let padY: CGFloat = compactPhone ? 5 : 7
        let gapX: CGFloat = compactPhone ? 4 : 6
        let gapY: CGFloat = compactPhone ? 6 : 8
        let chinGap: CGFloat = compactPhone ? 4 : 5
        let chinH: CGFloat = compactPhone ? 30 : 32
        let sideExtraGap: CGFloat = compactPhone ? 2 : 4
        let availW = max(100, bounds.width - padX * 2)
        let availH = max(80, bounds.height - padY * 2)
        let keysAvailH = max(60, availH - chinH - chinGap)

        let rowWeights: [CGFloat] = hasNumberRow ? [0.76, 1.0, 1.0, 1.0, 1.0] : [1.0, 1.0, 1.0, 1.0]
        let totalRowW = rowWeights.reduce(0, +)
        let usableH = keysAvailH - gapY * CGFloat(rowWeights.count - 1)
        let unitW = (availW - gapX * 9) / 10
        let letterW = floor(unitW)
        // Distribute sub-pixel rounding symmetrically so the 10-column block stays centered.
        let tenRowW = letterW * 10 + gapX * 9
        let blockLeft = padX + floor((availW - tenRowW) / 2)
        let blockRight = blockLeft + tenRowW

        func tenColumnRow(y: CGFloat, h: CGFloat) -> [CGRect] {
            var rects: [CGRect] = []
            rects.reserveCapacity(10)
            var x = blockLeft
            for _ in 0..<10 {
                rects.append(CGRect(x: x, y: y, width: letterW, height: h))
                x += letterW + gapX
            }
            return rects
        }

        var result: [[CGRect]] = []
        var y = padY
        var rowIdx = 0

        func nextRowHeight() -> CGFloat {
            let h = (rowIdx == rowWeights.count - 1)
                ? max(20, padY + keysAvailH - y)
                : floor(usableH * (rowWeights[rowIdx] / totalRowW))
            rowIdx += 1
            return h
        }

        // Optional number row (10 equal keys)
        if hasNumberRow {
            let rh = nextRowHeight()
            result.append(tenColumnRow(y: y, h: rh))
            y += rh + gapY
        }

        // Row 1: Q W E R T Y U I O P (10 equal keys)
        do {
            let rh = nextRowHeight()
            result.append(tenColumnRow(y: y, h: rh))
            y += rh + gapY
        }

        // Row 2: A S D F G H J K L (9 equal keys, exact 0.5-pitch stagger inset on both sides)
        do {
            let rh = nextRowHeight()
            let nineW = letterW * 9 + gapX * 8
            var x = blockLeft + floor((tenRowW - nineW) / 2)
            var rects: [CGRect] = []
            rects.reserveCapacity(9)
            for _ in 0..<9 {
                rects.append(CGRect(x: x, y: y, width: letterW, height: rh))
                x += letterW + gapX
            }
            result.append(rects)
            y += rh + gapY
        }

        // Row 3: Shift + Z X C V B N M + Backspace (7 centered equal letters + symmetric side keys)
        do {
            let rh = nextRowHeight()
            let sevenW = letterW * 7 + gapX * 6
            let sideGap = gapX + sideExtraGap
            let lettersStartX = blockLeft + floor((tenRowW - sevenW) / 2)
            var rects: [CGRect] = []
            rects.reserveCapacity(9)
            // Left Shift (flush with Q's left edge)
            rects.append(CGRect(x: blockLeft, y: y, width: max(20, lettersStartX - sideGap - blockLeft), height: rh))
            // Z..M
            var x = lettersStartX
            for _ in 0..<7 {
                rects.append(CGRect(x: x, y: y, width: letterW, height: rh))
                x += letterW + gapX
            }
            // Right Backspace (symmetric width, flush with P's right edge)
            let bsX = lettersStartX + sevenW + sideGap
            rects.append(CGRect(x: bsX, y: y, width: max(20, blockRight - bsX), height: rh))
            result.append(rects)
            y += rh + gapY
        }

        // Row 4: Main bottom typing row [123, 符号, space, comma, dot, return]
        do {
            let rh = nextRowHeight()
            let totalW = bottomWeights.reduce(0, +)
            let usableW = tenRowW - gapX * CGFloat(bottomWeights.count - 1)
            var x = blockLeft
            var rects: [CGRect] = []
            rects.reserveCapacity(bottomWeights.count)
            for (idx, weight) in bottomWeights.enumerated() {
                let w = (idx == bottomWeights.count - 1)
                    ? max(20, blockRight - x)
                    : floor(usableW * (weight / totalW))
                rects.append(CGRect(x: x, y: y, width: w, height: rh))
                x += w + gapX
            }
            result.append(rects)
            y += rh + chinGap
        }

        // Row 5: iPhone-style bottom chin [globe, emoji] ... [size-toggle, dismiss]
        do {
            let actualChinH = max(24, padY + availH - y)
            let globeW: CGFloat = compactPhone ? 68 : 82
            let iconW: CGFloat = compactPhone ? 46 : 54
            let innerGap: CGFloat = compactPhone ? 8 : 10
            result.append([
                CGRect(x: blockLeft, y: y, width: globeW, height: actualChinH),
                CGRect(x: blockLeft + globeW + innerGap, y: y, width: iconW, height: actualChinH),
                CGRect(x: blockRight - iconW * 2 - innerGap, y: y, width: iconW, height: actualChinH),
                CGRect(x: blockRight - iconW, y: y, width: iconW, height: actualChinH),
            ])
        }

        return result
    }
}

/// Phone-style vertical left-sidebar symbol panel layout (modeled on WeChat / Sogou / iOS):
/// - Left vertical rail: category tabs (e.g., 常用/中文/英文/邮箱/网址/数符)
/// - Right grid: 4x8 single-char symbols OR 4x3 wide email/URL quick-insert chips
/// - Bottom action bar: [返回] under sidebar, [123, 空格, ⌫, ↵] under symbol grid
struct SymbolPanelLayout {
    let tabRects: [CGRect]
    let itemRects: [CGRect]
    let bottomRects: [CGRect] // [back, 123, space, bs, ret]

    init(in bounds: CGRect, tabCount: Int, itemCount: Int, columns: Int) {
        let compactPhone = bounds.width < 500
        let padX: CGFloat = compactPhone ? 6 : 10
        let padY: CGFloat = compactPhone ? 6 : 7
        let gap: CGFloat = compactPhone ? 4 : 6
        let tabGap: CGFloat = compactPhone ? 3 : 4
        let availW = max(120, bounds.width - padX * 2)
        let availH = max(100, bounds.height - padY * 2)

        let bottomH = max(36, min(48, floor(availH * 0.21)))
        let contentH = max(60, availH - bottomH - gap)
        let sidebarW: CGFloat = compactPhone ? 62 : 84
        let gridX = padX + sidebarW + gap
        let gridW = max(60, availW - sidebarW - gap)

        // Left vertical category rail
        var tabs: [CGRect] = []
        let nTabs = max(1, tabCount)
        let tabStep = (contentH + tabGap) / CGFloat(nTabs)
        for i in 0..<nTabs {
            let top = floor(CGFloat(i) * tabStep)
            let bottom = (i == nTabs - 1) ? contentH : floor(CGFloat(i + 1) * tabStep) - tabGap
            tabs.append(CGRect(x: padX, y: padY + top, width: sidebarW, height: max(18, bottom - top)))
        }
        self.tabRects = tabs

        // Right symbol/chip grid
        let cols = max(1, columns)
        let rows = max(1, (itemCount + cols - 1) / cols)
        let colStep = (gridW + gap) / CGFloat(cols)
        let rowStep = (contentH + gap) / CGFloat(rows)
        var items: [CGRect] = []
        items.reserveCapacity(itemCount)
        for idx in 0..<itemCount {
            let r = idx / cols
            let c = idx % cols
            let x0 = floor(CGFloat(c) * colStep)
            let x1 = (c == cols - 1) ? gridW : floor(CGFloat(c + 1) * colStep) - gap
            let y0 = floor(CGFloat(r) * rowStep)
            let y1 = (r == rows - 1) ? contentH : floor(CGFloat(r + 1) * rowStep) - gap
            items.append(CGRect(x: gridX + x0, y: padY + y0,
                                width: max(16, x1 - x0), height: max(16, y1 - y0)))
        }
        self.itemRects = items

        // Bottom bar: [back (under sidebar), 123, space, bs, ret (under right grid)]
        let botY = padY + contentH + gap
        let actualBotH = max(24, padY + availH - botY)
        var bottom: [CGRect] = [CGRect(x: padX, y: botY, width: sidebarW, height: actualBotH)]
        let rightWeights: [CGFloat] = [1.4, 3.8, 1.5, 1.7]
        let totalW = rightWeights.reduce(0, +)
        let usableW = gridW - gap * CGFloat(rightWeights.count - 1)
        var x = gridX
        for (idx, weight) in rightWeights.enumerated() {
            let w = (idx == rightWeights.count - 1)
                ? max(20, gridX + gridW - x)
                : floor(usableW * (weight / totalW))
            bottom.append(CGRect(x: x, y: botY, width: w, height: actualBotH))
            x += w + gap
        }
        self.bottomRects = bottom
    }
}
