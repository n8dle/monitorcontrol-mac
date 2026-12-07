import CPrivateAPI
import Foundation
import IOKit

/// DDC/CI brightness control for an external display on Apple Silicon,
/// via the private IOAVService I2C API (the same mechanism MonitorControl / m1ddc use).
///
/// All I2C traffic runs on one serial queue. Brightness writes are coalesced:
/// if several values arrive while a write is in flight, only the newest is sent.
final class DDC {
    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51
    private static let vcpBrightness: UInt8 = 0x10

    private let queue = DispatchQueue(label: "MonitorControl.ddc", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: Int?
    private var draining = false

    /// Only touched on `queue`.
    private var service: IOAVService?

    /// Drop the cached service; it is looked up again before the next write.
    func invalidate() {
        queue.async { self.service = nil }
    }

    /// Queue a brightness value (0...100). Never blocks the caller.
    func setBrightness(_ value: Int) {
        lock.lock()
        pending = max(0, min(100, value))
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    /// Whether an external display service exists right now; calls back on the main queue.
    func checkAvailable(_ completion: @escaping (Bool) -> Void) {
        queue.async {
            let ok = self.currentService() != nil
            DispatchQueue.main.async { completion(ok) }
        }
    }

    // MARK: - Queue-only

    private func drain() {
        while true {
            lock.lock()
            guard let value = pending else {
                draining = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()
            write(vcp: Self.vcpBrightness, value: value)
        }
    }

    private func currentService() -> IOAVService? {
        if let service { return service }
        service = Self.findExternalService()
        return service
    }

    private static func findExternalService() -> IOAVService? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var found: IOAVService?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard found == nil else { continue }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            if location == "External", let av = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) {
                found = av
            }
        }
        return found
    }

    private func write(vcp: UInt8, value: Int) {
        guard let service = currentService() else { return }
        var packet: [UInt8] = [0x84, 0x03, vcp, UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF), 0]
        packet[5] = packet[0..<5].reduce(0x6E ^ 0x51, ^)
        var ok = false
        // Two write cycles, like MonitorControl: some displays drop the first one.
        for _ in 0..<2 {
            usleep(10_000)
            if IOAVServiceWriteI2C(service, Self.chipAddress, Self.dataAddress, &packet, UInt32(packet.count)) == kIOReturnSuccess {
                ok = true
            }
        }
        if !ok { self.service = nil } // display probably reconnected; look it up again next time
    }
}
