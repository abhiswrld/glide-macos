import AppKit
import Carbon.HIToolbox
import Foundation

enum GlideShortcutAction: String, CaseIterable, Identifiable {
    case toggleTopUp
    case toggleForceDischarge
    case cycleProfile
    case openPopover

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toggleTopUp: return "Top-Up 100%"
        case .toggleForceDischarge: return "Force Discharge"
        case .cycleProfile: return "Next Profile"
        case .openPopover: return "Open Glide"
        }
    }

    var icon: String {
        switch self {
        case .toggleTopUp: return "arrow.up.circle.fill"
        case .toggleForceDischarge: return "minus.circle"
        case .cycleProfile: return "square.stack.fill"
        case .openPopover: return "menubar.arrow.up.rectangle"
        }
    }

    var isProOnly: Bool {
        self == .toggleForceDischarge
    }

    var hotKeyID: UInt32 {
        switch self {
        case .toggleTopUp: return 1
        case .toggleForceDischarge: return 2
        case .cycleProfile: return 3
        case .openPopover: return 4
        }
    }

    var defaultCombo: GlideKeyCombo {
        let mods = UInt32(controlKey | optionKey)
        switch self {
        case .toggleTopUp: return GlideKeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: mods)
        case .toggleForceDischarge: return GlideKeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: mods)
        case .cycleProfile: return GlideKeyCombo(keyCode: UInt32(kVK_ANSI_P), modifiers: mods)
        case .openPopover: return GlideKeyCombo(keyCode: UInt32(kVK_ANSI_G), modifiers: mods)
        }
    }

    var storageKey: String { "shortcutCombo_\(rawValue)" }
}

struct GlideKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier mask (controlKey, optionKey, shiftKey, cmdKey)

    var displayString: String {
        var out = ""
        if modifiers & UInt32(controlKey) != 0 { out += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { out += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { out += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { out += "⌘" }
        out += Self.keyName(for: keyCode)
        return out
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        return mods
    }

    private static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: return "Key\(keyCode)"
        }
    }
}

@MainActor
final class ShortcutManager: ObservableObject {
    static let shared = ShortcutManager()

    @Published private(set) var revision: Int = 0
    var onAction: ((GlideShortcutAction) -> Void)?

    private var hotKeyRefs: [GlideShortcutAction: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private let signature: OSType = 0x474C4445 // 'GLDE'

    private init() {}

    func start() {
        installHandlerIfNeeded()
        reloadAll()
    }

    func stop() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    func combo(for action: GlideShortcutAction) -> GlideKeyCombo? {
        guard let data = UserDefaults.standard.data(forKey: action.storageKey) else { return nil }
        return try? JSONDecoder().decode(GlideKeyCombo.self, from: data)
    }

    func setCombo(_ combo: GlideKeyCombo?, for action: GlideShortcutAction) {
        if let combo, let data = try? JSONEncoder().encode(combo) {
            UserDefaults.standard.set(data, forKey: action.storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: action.storageKey)
        }
        register(action: action, combo: combo)
        revision += 1
    }

    func enableDefaults() {
        for action in GlideShortcutAction.allCases {
            setCombo(action.defaultCombo, for: action)
        }
    }

    func clearAll() {
        for action in GlideShortcutAction.allCases {
            setCombo(nil, for: action)
        }
    }

    func reloadAll() {
        for action in GlideShortcutAction.allCases {
            register(action: action, combo: combo(for: action))
        }
    }

    private func register(action: GlideShortcutAction, combo: GlideKeyCombo?) {
        if let existing = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(existing)
        }
        guard let combo else { return }

        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: action.hotKeyID)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[action] = ref
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if err == noErr {
                let rawID = hkID.id
                Task { @MainActor in
                    if let action = GlideShortcutAction.allCases.first(where: { $0.hotKeyID == rawID }) {
                        ShortcutManager.shared.onAction?(action)
                    }
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }
}
