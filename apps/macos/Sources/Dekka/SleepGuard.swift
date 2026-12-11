import Foundation
import IOKit.pwr_mgt

/// Holds a "no idle sleep" power assertion while it is wanted. The display can
/// still sleep; only the system stays up, so the hub keeps serving the iPad.
/// Visible in `pmset -g assertions` as "Dekka: dashboard conectado".
final class SleepGuard {
    private var assertion: IOPMAssertionID = 0
    private(set) var isHeld = false

    func hold(_ wanted: Bool) {
        if wanted, !isHeld {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertPreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Dekka: dashboard conectado" as CFString,
                &assertion
            )
            isHeld = result == kIOReturnSuccess
        } else if !wanted, isHeld {
            IOPMAssertionRelease(assertion)
            isHeld = false
        }
    }

    deinit { hold(false) }
}
