import AppKit
import Carbon.HIToolbox

extension ClippyVoice {
    private func item(_ title: String, _ action: Selector, key: String = "", checked: Bool = false,
                      value: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = checked ? .on : .off
        item.representedObject = value
        return item
    }

    func setUpMenu() {
        let main = NSMenu()
        func add(_ name: String, _ menu: NSMenu) {
            let item = NSMenuItem()
            item.title = name
            main.addItem(item)
            item.submenu = menu
        }
        let app = NSMenu(title: "Clippy Voice")
        app.addItem(item("Show Clippy", #selector(show), key: "0"))
        app.addItem(item("New conversation", #selector(reset), key: "n"))
        app.addItem(item("Talk / Stop", #selector(talk), key: "t"))
        app.addItem(item("Hide balloon", #selector(hide), key: "w"))
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Clippy Voice", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        add("Clippy Voice", app)
        let edit = NSMenu(title: "Edit")
        for (name, action, key) in [
            ("Undo", #selector(UndoManager.undo), "z"), ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] { edit.addItem(withTitle: name, action: action, keyEquivalent: key) }
        add("Edit", edit)
        NSApp.mainMenu = main
    }

    private func replyMenu() -> NSMenu {
        let menu = NSMenu()
        for mode in ReplyMode.allCases {
            menu.addItem(item(mode.rawValue, #selector(changeMode), checked: replyMode == mode, value: mode.rawValue))
        }
        return menu
    }

    @objc func modes() {
        replyMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: bubble.mode.bounds.height + 2), in: bubble.mode)
    }

    @objc private func changeMode(_ sender: NSMenuItem) {
        defaults.set(sender.representedObject, forKey: "mode")
        bubble.mode.title = replyMode.rawValue + " ▾"
    }

    @objc func options() {
        let menu = NSMenu()
        menu.addItem(item("New conversation", #selector(reset)))
        if let exchange = conversation.exchanges.last, phase == .ready {
            menu.addItem(item("Read last answer aloud", #selector(replay)))
            menu.addItem(item("Copy last answer", #selector(copyReply), value: exchange.answer))
        }
        if phase == .ready {
            menu.addItem(.separator())
            let language = NSMenu()
            for (name, code) in [("English (US)", "en-US"), ("English (UK)", "en-GB"),
                                 ("Español (España)", "es-ES"), ("Русский", "ru-RU"),
                                 ("Français", "fr-FR"), ("Deutsch", "de-DE"), ("Italiano", "it-IT")] {
                language.addItem(item(name, #selector(changeLanguage), checked: code == locale, value: code))
            }
            menu.addItem(withTitle: "Dictation language", action: nil, keyEquivalent: "").submenu = language
            menu.addItem(withTitle: "Reply with", action: nil, keyEquivalent: "").submenu = replyMenu()
            menu.addItem(item("Review before sending", #selector(toggleSetting), checked: !autoSend, value: "review"))
            menu.addItem(item("Allow Apple online recognition", #selector(toggleSetting),
                              checked: defaults.bool(forKey: "networkSpeech"), value: "networkSpeech"))
            menu.addItem(item("Global shortcut  ⌥⇧Space", #selector(toggleSetting), checked: hotKey != nil, value: "noShortcut"))
        } else {
            menu.addItem(item("Cancel", #selector(stopCurrent)))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clippy Voice", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        if panel.isVisible {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bubble.options.bounds.height), in: bubble.options)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    @objc private func stopCurrent() { cancel(); show() }
    @objc private func changeLanguage(_ sender: NSMenuItem) { defaults.set(sender.representedObject, forKey: "locale") }
    @objc private func copyReply(_ sender: NSMenuItem) {
        if let text = sender.representedObject as? String {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
    @objc private func replay() {
        if let last = conversation.exchanges.last { show(); reply(last.answer, replay: true) }
    }
    @objc private func toggleSetting(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        defaults.set(!defaults.bool(forKey: key), forKey: key)
        if key == "noShortcut" {
            if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
            if !defaults.bool(forKey: key) && !registerShortcut() {
                defaults.set(true, forKey: key)
                update(.ready, "Another app is using ⌥⇧Space. Click Talk or press ⌘T here.")
                show()
            }
        }
    }

    // Register just this chord. No event tap, keyboard monitoring or Accessibility permission.
    func configureHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x434C4950, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { (NSApplication.shared.delegate as? ClippyVoice)?.talk() }
            return noErr
        }, 1, &spec, nil, nil)
        if !defaults.bool(forKey: "noShortcut") && (status != noErr || !registerShortcut()) {
            defaults.set(true, forKey: "noShortcut")
        }
    }

    private func registerShortcut() -> Bool {
        let id = EventHotKeyID(signature: 0x434C4950, id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey | shiftKey), id,
                                   GetApplicationEventTarget(), 0, &hotKey) == noErr
    }
}
