import CoreBluetooth
import Foundation
import IOBluetooth

/// Shows a compact activity when a Bluetooth device connects/disconnects (AirPods, keyboard, mouse…).
final class BluetoothMonitor: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothMonitor()

    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var startDate = Date.distantFuture
    /// Last announcement time per device; connections that come and go in a short time are not shown again and again.
    private var lastAnnounced: [String: Date] = [:]
    /// Kept only to ask for permission; released once the permission is answered.
    private var permissionProbe: CBCentralManager?

    func start() {
        guard connectNotification == nil else { return }
        switch CBCentralManager.authorization {
        case .allowedAlways:
            register()
        case .notDetermined:
            // Registering with IOBluetooth blocks the main thread until the permission prompt is answered, and the app freezes.
            // So the prompt is shown first through CoreBluetooth, which asks without waiting; registration happens once permission is granted.
            guard permissionProbe == nil else { return }
            permissionProbe = CBCentralManager(delegate: self, queue: .main,
                                               options: [CBCentralManagerOptionShowPowerAlertKey: false])
        default:
            break   // permission not granted: registers on the next launch once enabled in System Settings
        }
    }

    private func register() {
        guard connectNotification == nil else { return }
        startDate = .now
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in BluetoothMonitor.shared.permissionAnswered() }
    }

    private func permissionAnswered() {
        let authorization = CBCentralManager.authorization
        guard authorization != .notDetermined else { return }
        permissionProbe = nil
        if authorization == .allowedAlways { register() }
    }

    // Since macOS 27, IOBluetooth notifications arrive from a background queue; touching
    // them without hopping to the main actor crashed the app, so the callbacks are nonisolated and hand the work to the main actor.
    @objc nonisolated private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let device = device
        Task { @MainActor in self.handleConnect(device) }
    }

    @objc nonisolated private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        nonisolated(unsafe) let device = device
        Task { @MainActor in self.handleDisconnect(device) }
    }

    private func handleConnect(_ device: IOBluetoothDevice) {
        let address = device.addressString ?? UUID().uuidString
        disconnectNotifications[address] = device.register(forDisconnectNotification: self,
                                                           selector: #selector(deviceDisconnected(_:device:)))
        // Ignore notifications for devices that were already connected at registration time.
        guard Date.now.timeIntervalSince(startDate) > 3 else { return }
        announce(device, connected: true)
    }

    private func handleDisconnect(_ device: IOBluetoothDevice) {
        if let address = device.addressString {
            disconnectNotifications[address]?.unregister()
            disconnectNotifications[address] = nil
        }
        announce(device, connected: false)
    }

    private func announce(_ device: IOBluetoothDevice, connected: Bool) {
        guard AppSettings.shared.bluetoothAlerts, Self.isUserAccessory(device) else { return }
        // With an iPhone/Mac nearby, the connection can drop and come back within seconds; per-device cooldown.
        let key = device.addressString ?? device.name ?? "?"
        if let last = lastAnnounced[key], Date.now.timeIntervalSince(last) < 60 { return }
        lastAnnounced[key] = .now
        let name = device.name ?? "Bluetooth"
        // The AirPods battery may not be reported right after connecting; read it after a short delay.
        Task { @MainActor in
            if connected { try? await Task.sleep(for: .milliseconds(900)) }
            let battery = connected ? Self.batteryLevel(of: device) : nil
            LiveActivityCenter.shared.show(
                .bluetooth(name: name, symbol: Self.symbol(for: device), battery: battery, connected: connected),
                for: 3)
        }
    }

    /// Only accessories the user plugged in (headphones, speakers, keyboard, mouse…).
    /// Devices such as iPhone, iPad and Mac connect and disconnect constantly in the background for Handoff/AirDrop/Universal Control,
    /// so they are not announced; neither are devices of unknown class.
    static func isUserAccessory(_ device: IOBluetoothDevice) -> Bool {
        let name = (device.name ?? "").lowercased()
        if ["iphone", "ipad", "macbook", "imac", "mac mini", "mac studio", "mac pro", "apple watch"]
            .contains(where: name.contains) { return false }
        if name.contains("airpods") || name.contains("beats") { return true }
        switch device.deviceClassMajor {
        case UInt32(kBluetoothDeviceClassMajorAudio), UInt32(kBluetoothDeviceClassMajorPeripheral): return true
        default: return false
        }
    }

    static func symbol(for device: IOBluetoothDevice) -> String {
        let name = (device.name ?? "").lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("beats") { return "beats.headphones" }
        if name.contains("keyboard") || name.contains("klavye") { return "keyboard" }
        if name.contains("mouse") { return "magicmouse.fill" }
        if name.contains("trackpad") { return "rectangle.and.hand.point.up.left.fill" }
        switch device.deviceClassMajor {
        case UInt32(kBluetoothDeviceClassMajorAudio): return "headphones"
        case UInt32(kBluetoothDeviceClassMajorPeripheral): return "keyboard"
        case UInt32(kBluetoothDeviceClassMajorPhone): return "iphone"
        case UInt32(kBluetoothDeviceClassMajorComputer): return "laptopcomputer"
        default: return "dot.radiowaves.left.and.right"
        }
    }

    /// Undocumented battery properties of IOBluetoothDevice; nil if absent.
    static func batteryLevel(of device: IOBluetoothDevice) -> Int? {
        for key in ["batteryPercentCombined", "batteryPercentSingle", "batteryPercentLeft", "batteryPercentRight"] {
            guard device.responds(to: NSSelectorFromString(key)),
                  let value = device.value(forKey: key) as? NSNumber else { continue }
            let level = value.intValue
            if level > 0 && level <= 100 { return level }
        }
        return nil
    }
}
