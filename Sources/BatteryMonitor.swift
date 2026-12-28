import Foundation
import IOKit.ps

extension Battery {
    /// The internal battery's state, or nil on Macs without one.
    static func current() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let charge = details[kIOPSCurrentCapacityKey] as? Int,
                  let capacity = details[kIOPSMaxCapacityKey] as? Int, capacity > 0
            else { continue }
            return Battery(
                percent: charge * 100 / capacity,
                isDischarging: details[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue)
        }
        return nil
    }
}

/// Reports charge and power source changes on the main run loop.
final class BatteryMonitor {
    private let onChange: (Battery) -> Void
    private var source: CFRunLoopSource?

    /// Fails when macOS can't deliver notifications, as a limit would go unenforced.
    init?(onChange: @escaping (Battery) -> Void) {
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            // Read right away: the state may change again before a deferred read.
            guard let context, let reading = Battery.current() else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue().onChange(reading)
        }, context)?.takeRetainedValue()
        guard let source else { return nil }
        // Common run-loop modes keep the limit enforced while the menu is open.
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}
