import AppKit
import CoreAudio

// MARK: - Config

struct Config: Codable {
    var preferredDeviceUID: String
    var preferredDeviceName: String
}

let configDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/default-input-device")
let configFile = configDir.appendingPathComponent("config.json")

func loadConfig() -> Config? {
    guard let data = try? Data(contentsOf: configFile) else { return nil }
    return try? JSONDecoder().decode(Config.self, from: data)
}

func saveConfig(_ config: Config) {
    try? FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
    guard let data = try? JSONEncoder().encode(config) else {
        log("Failed to encode config")
        return
    }
    do {
        try data.write(to: configFile)
    } catch {
        log("Failed to write config: \(error)")
    }
}

// MARK: - Logging

func log(_ message: String) {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let timestamp = formatter.string(from: Date())
    fputs("[\(timestamp)] \(message)\n", stderr)
}

// MARK: - CoreAudio Helpers

func getAllDevices() -> [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var dataSize: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize
    )
    guard status == noErr else { return [] }

    let deviceCount = Int(dataSize) / MemoryLayout<AudioObjectID>.size
    var devices = [AudioObjectID](repeating: 0, count: deviceCount)
    let status2 = AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &devices
    )
    guard status2 == noErr else { return [] }
    return devices
}

func hasInputStreams(deviceID: AudioObjectID) -> Bool {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamConfiguration,
        mScope: kAudioObjectPropertyScopeInput,
        mElement: kAudioObjectPropertyElementMain
    )
    var dataSize: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize)
    guard status == noErr, dataSize > 0 else { return false }

    let bufferList = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: 1)
    defer { bufferList.deallocate() }
    let status2 = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, bufferList)
    guard status2 == noErr else { return false }
    return bufferList.pointee.mNumberBuffers > 0
}

func getStringProperty(deviceID: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: Unmanaged<CFString>?
    var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &value)
    guard status == noErr, let cfString = value?.takeUnretainedValue() else { return nil }
    return cfString as String
}

func getDeviceName(deviceID: AudioObjectID) -> String {
    getStringProperty(deviceID: deviceID, selector: kAudioObjectPropertyName) ?? "Unknown"
}

func getDeviceUID(deviceID: AudioObjectID) -> String {
    getStringProperty(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID) ?? ""
}

struct InputDevice {
    let id: AudioObjectID
    let uid: String
    let name: String
}

func getInputDevices() -> [InputDevice] {
    getAllDevices()
        .filter { hasInputStreams(deviceID: $0) }
        .map { InputDevice(id: $0, uid: getDeviceUID(deviceID: $0), name: getDeviceName(deviceID: $0)) }
}

func getDefaultInputDevice() -> AudioObjectID {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var deviceID: AudioObjectID = 0
    var dataSize = UInt32(MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceID
    )
    return deviceID
}

@discardableResult
func setDefaultInputDevice(_ deviceID: AudioObjectID) -> Bool {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var id = deviceID
    let status = AudioObjectSetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
        UInt32(MemoryLayout<AudioObjectID>.size), &id
    )
    return status == noErr
}

func findDeviceByUID(_ uid: String) -> AudioObjectID? {
    for device in getAllDevices() {
        if getDeviceUID(deviceID: device) == uid {
            return device
        }
    }
    return nil
}

// MARK: - Status Bar Controller

class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private var config: Config?
    private let listenerQueue = DispatchQueue(label: "audio.listener", qos: .utility)
    private var pendingEnforce: DispatchWorkItem?
    private var isEnforcing = false
    private let enforceDelay: TimeInterval = 2.0

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        config = loadConfig()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Default Input Device")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        setupDeviceListListener()

        if let config = config {
            log("Monitoring for device changes. Preferred: \(config.preferredDeviceName)")
        } else {
            log("No preferred device configured. Select one from the menu bar.")
        }
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "Preferred Input Device", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let devices = getInputDevices()
        let currentDefaultID = getDefaultInputDevice()

        for device in devices {
            let isPreferred = config?.preferredDeviceUID == device.uid
            let isCurrent = device.id == currentDefaultID

            var title = device.name
            if isCurrent && !isPreferred {
                title += " (current)"
            }

            let item = NSMenuItem(title: title, action: #selector(selectDevice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.uid
            if isPreferred {
                item.state = .on
            }
            menu.addItem(item)
        }

        if devices.isEmpty {
            let noDevices = NSMenuItem(title: "No input devices found", action: nil, keyEquivalent: "")
            noDevices.isEnabled = false
            menu.addItem(noDevices)
        }

        menu.addItem(.separator())

        let statusText: String
        if let config = config {
            let currentUID = getDeviceUID(deviceID: currentDefaultID)
            if currentUID == config.preferredDeviceUID {
                statusText = "Active"
            } else if findDeviceByUID(config.preferredDeviceUID) != nil {
                statusText = "Will restore on next device change"
            } else {
                statusText = "Preferred device not connected"
            }
        } else {
            statusText = "Select a preferred device above"
        }
        let statusMenuItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func selectDevice(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String else { return }
        let devices = getInputDevices()
        guard let device = devices.first(where: { $0.uid == uid }) else { return }

        // Cancel any pending enforcement since user is making a choice
        pendingEnforce?.cancel()
        pendingEnforce = nil

        config = Config(preferredDeviceUID: device.uid, preferredDeviceName: device.name)
        saveConfig(config!)
        log("Preferred device set to: \(device.name)")
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: Device Monitoring

    private func setupDeviceListListener() {
        // Only listen for device connect/disconnect — NOT default input changes.
        // This way, manual user changes (via System Settings) are respected.
        // We only enforce the preferred device when the device list changes
        // (i.e., a new device is plugged in or a device is disconnected).
        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddress,
            listenerQueue
        ) { [weak self] _, _ in
            self?.handleDeviceListChanged()
        }

        if status != noErr {
            log("Warning: Failed to register device list listener (status: \(status))")
        }
    }

    private func handleDeviceListChanged() {
        guard !isEnforcing, let config = config else { return }

        // Cancel any previously scheduled enforcement
        pendingEnforce?.cancel()

        log("Device list changed. Will check default input after delay...")

        // Debounce: Bluetooth devices connect in stages and macOS may switch
        // the default input multiple times over several seconds. Wait for
        // things to settle before switching back.
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }

            let currentID = getDefaultInputDevice()
            let currentUID = getDeviceUID(deviceID: currentID)

            if currentUID == config.preferredDeviceUID {
                log("Default input is still preferred device. No action needed.")
                return
            }

            let currentName = getDeviceName(deviceID: currentID)

            if let preferredID = findDeviceByUID(config.preferredDeviceUID) {
                self.isEnforcing = true
                if setDefaultInputDevice(preferredID) {
                    log("Switched back to: \(config.preferredDeviceName) (was: \(currentName))")
                } else {
                    log("Failed to switch to preferred device")
                }
                self.isEnforcing = false
            } else {
                log("Preferred device not connected.")
            }
        }
        pendingEnforce = work
        listenerQueue.asyncAfter(deadline: .now() + enforceDelay, execute: work)
    }
}

// MARK: - CLI Commands

func printDeviceList() {
    let devices = getInputDevices()
    if devices.isEmpty {
        print("No input devices found.")
        return
    }
    let currentID = getDefaultInputDevice()
    for (index, device) in devices.enumerated() {
        let marker = device.id == currentID ? " *" : ""
        print("  [\(index + 1)] \(device.name)\(marker)")
    }
    if devices.contains(where: { $0.id == currentID }) {
        print("\n  * = current default")
    }
}

func printStatus() {
    let currentID = getDefaultInputDevice()
    let currentName = getDeviceName(deviceID: currentID)
    let currentUID = getDeviceUID(deviceID: currentID)

    print("Current:   \(currentName) (\(currentUID))")

    if let config = loadConfig() {
        print("Preferred: \(config.preferredDeviceName) (\(config.preferredDeviceUID))")
        if currentUID == config.preferredDeviceUID {
            print("Status:    Matched")
        } else if findDeviceByUID(config.preferredDeviceUID) != nil {
            print("Status:    Will restore on next device change")
        } else {
            print("Status:    Preferred device not connected")
        }
    } else {
        print("Preferred: Not configured")
    }
}

// MARK: - Main

let args = CommandLine.arguments

if args.contains("--help") || args.contains("-h") {
    print("""
    default-input-device — Keep your preferred macOS audio input device as the default.

    Usage:
      default-input-device              Start menu bar app
      default-input-device --list       List available input devices
      default-input-device --status     Show current and preferred device
      default-input-device --help       Show this help

    The app runs in the menu bar. Click the microphone icon to select your
    preferred input device. When a new audio device is connected and macOS
    switches away from your choice, the app switches it back.

    Manual changes (e.g. via System Settings) are respected.
    """)
    exit(0)
}

if args.contains("--list") {
    printDeviceList()
    exit(0)
}

if args.contains("--status") {
    printStatus()
    exit(0)
}

// Start the menu bar app
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = StatusBarController()
withExtendedLifetime(controller) {
    app.run()
}
