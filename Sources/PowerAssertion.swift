import Foundation
import IOKit.pwr_mgt

final class PowerAssertion: SleepAssertion {
    private var id = IOPMAssertionID(0)

    struct Failure: LocalizedError {
        let code: IOReturn
        var errorDescription: String? {
            String(format: "macOS couldn’t enable sleep prevention (0x%08x).", code)
        }
    }

    init(display: Bool, timeout: TimeInterval) throws {
        // Keeping the display on also prevents idle system sleep.
        let type =
            display
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep
        // macOS turns the assertion off at the deadline even if our UI is suspended.
        let result = IOPMAssertionCreateWithDescription(
            type as CFString, "Vyvanse — Keep awake" as CFString,
            nil, nil, nil, timeout, nil, &id
        )
        guard result == kIOReturnSuccess else { throw Failure(code: result) }
    }

    deinit {
        if id != 0 { IOPMAssertionRelease(id) }
    }
}
