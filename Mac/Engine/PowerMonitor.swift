import Foundation
import IOKit.ps

/// The battery: level, plugged in, charging. IOKit tells us when anything changes (no permission needed).
final class PowerMonitor {
    var onChange: ((IslandBattery?) -> Void)?
    private(set) var battery: IslandBattery?
    private var source: CFRunLoopSource?

    func start() {
        battery = Self.read()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let s = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue()
            let b = PowerMonitor.read()
            guard b != me.battery else { return }
            me.battery = b
            me.onChange?(b)
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .defaultMode)
        source = s
        // Low Power Mode doesn't come through IOKit
        lowPowerToken = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let b = PowerMonitor.read()
            guard b != self.battery else { return }
            self.battery = b
            self.onChange?(b)
        }
    }
    private var lowPowerToken: NSObjectProtocol?

    func stop() {
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .defaultMode) }
        source = nil
        if let t = lowPowerToken { NotificationCenter.default.removeObserver(t) }
        lowPowerToken = nil
    }

    deinit { stop() }

    /// The internal battery, or nil on Macs without one.
    static func read() -> IslandBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let level = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let plugged = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let percent = max > 0 ? Int((Double(level) / Double(max) * 100).rounded()) : level
            return IslandBattery(percent: Swift.min(100, Swift.max(0, percent)), pluggedIn: plugged, charging: charging,
                                 lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        return nil
    }
}
