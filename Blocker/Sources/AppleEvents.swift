import AppKit
import Carbon.HIToolbox

/// Low-level Apple Event helpers. Every event is addressed to a process ID, never to a
/// bundle ID or app name, so a browser that has quit is reported as gone instead of
/// being relaunched.
enum AE {
    static func code(_ s: StaticString) -> FourCharCode {
        precondition(s.utf8CodeUnitCount == 4)
        return s.withUTF8Buffer { $0.reduce(0) { $0 << 8 | FourCharCode($1) } }
    }

    struct Failure: Error, CustomStringConvertible {
        let code: Int
        var description: String { "Apple Event error \(code)" }
        var browserGone: Bool { [-600, -609, -903].contains(code) } // procNotFound, connectionInvalid, noPortErr
    }

    // MARK: Object specifiers

    static func property(_ prop: FourCharCode, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(want: code("prop"), from: container, form: code("prop"), data: NSAppleEventDescriptor(typeCode: prop))
    }

    static func every(_ cls: FourCharCode, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        var all = code("all ")
        let ordinal = NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &all, length: MemoryLayout<FourCharCode>.size)!
        return specifier(want: cls, from: container, form: code("indx"), data: ordinal)
    }

    static func element(_ cls: FourCharCode, id: NSAppleEventDescriptor, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        specifier(want: cls, from: container, form: code("ID  "), data: id)
    }

    static func element(_ cls: FourCharCode, index: Int32, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        specifier(want: cls, from: container, form: code("indx"), data: NSAppleEventDescriptor(int32: index))
    }

    private static func specifier(want: FourCharCode, from: NSAppleEventDescriptor, form: FourCharCode, data: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: want), forKeyword: code("want"))
        record.setDescriptor(from, forKeyword: code("from"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: form), forKeyword: code("form"))
        record.setDescriptor(data, forKeyword: code("seld"))
        return record.coerce(toDescriptorType: code("obj "))!
    }

    // MARK: Sending

    static func get(_ specifier: NSAppleEventDescriptor, pid: pid_t, timeout: TimeInterval) throws -> NSAppleEventDescriptor {
        let event = makeEvent(code("core"), code("getd"), pid: pid)
        event.setParam(specifier, forKeyword: keyDirectObject)
        return try send(event, timeout: timeout)
    }

    static func set(_ specifier: NSAppleEventDescriptor, to value: NSAppleEventDescriptor, pid: pid_t, timeout: TimeInterval) throws {
        let event = makeEvent(code("core"), code("setd"), pid: pid)
        event.setParam(specifier, forKeyword: keyDirectObject)
        event.setParam(value, forKeyword: code("data"))
        _ = try send(event, timeout: timeout)
    }

    private static func makeEvent(_ cls: AEEventClass, _ id: AEEventID, pid: pid_t) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(
            eventClass: cls, eventID: id,
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
    }

    private static func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval) throws -> NSAppleEventDescriptor {
        let reply: NSAppleEventDescriptor
        do {
            reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
        } catch {
            throw Failure(code: (error as NSError).code)
        }
        if let err = reply.paramDescriptor(forKeyword: keyErrorNumber), err.int32Value != 0 {
            throw Failure(code: Int(err.int32Value))
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }

    // MARK: Permission

    enum Permission: Equatable {
        case granted, denied, notAsked, notRunning, unknown(Int)
    }

    /// Asks TCC whether we may control `pid`. With `prompt`, this blocks until the user
    /// answers the system dialog, so only call it off the main thread.
    static func permission(pid: pid_t, prompt: Bool) -> Permission {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        guard let desc = target.aeDesc else { return .unknown(-1) }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, prompt)
        switch Int(status) {
        case Int(noErr): return .granted
        case -1743: return .denied      // errAEEventNotPermitted
        case -1744: return .notAsked    // errAEEventWouldRequireUserConsent
        case -600: return .notRunning   // procNotFound
        default: return .unknown(Int(status))
        }
    }
}

extension NSAppleEventDescriptor {
    /// Items of a list descriptor, or the descriptor itself if it isn't a list.
    var items: [NSAppleEventDescriptor] {
        guard descriptorType == typeAEList else { return descriptorType == typeNull ? [] : [self] }
        return numberOfItems == 0 ? [] : (1...numberOfItems).compactMap { atIndex($0) }
    }
}
