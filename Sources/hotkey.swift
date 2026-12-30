import Carbon.HIToolbox

// คีย์ลัดใช้ได้จากทุกแอป โดยไม่ต้องขอสิทธิ์อ่านแป้นพิมพ์
enum HotKey {
    static var action: () -> Void = {}
    private static var reference: EventHotKeyRef?

    // ⌘⌥⌃Z (ดูจากตำแหน่งปุ่ม จึงกดได้แม้แป้นพิมพ์เป็นภาษาไทย)
    static func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            HotKey.action()
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5343_544C), id: 1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_Z), UInt32(cmdKey | optionKey | controlKey), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
