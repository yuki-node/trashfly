import AppKit
import Carbon

enum TrashReading: Equatable {
    case items(Int), needsPermission, unavailable
}

func population(for count: Int) -> Int {
    // Each doubling adds a fly. The first arrival is always visible.
    guard count > 0 else { return 0 }
    return min(8, Int.bitWidth - count.leadingZeroBitCount)
}

enum FinderTrash {
    // Finder.sdef: count each item of trash. The reply contains only an integer.
    static func count(requestPermission: Bool) -> TrashReading {
        let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        guard let address = finder.aeDesc else { return .unavailable }
        let access = AEDeterminePermissionToAutomateTarget(address, AEEventClass(kAECoreSuite),
                                                           AEEventID(kAECountElements), requestPermission)
        switch access {
        case noErr: break
        case OSStatus(errAEEventNotPermitted), OSStatus(errAEEventWouldRequireUserConsent):
            return .needsPermission
        default: return .unavailable
        }

        guard let event = countEvent(to: finder) else { return .unavailable }
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 3)
            let error = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0
            if error == errAEEventNotPermitted { return .needsPermission }
            guard error == 0, let value = reply.paramDescriptor(forKeyword: keyDirectObject)?
                .coerce(toDescriptorType: typeSInt32), value.int32Value >= 0 else { return .unavailable }
            return .items(Int(value.int32Value))
        } catch let error as NSError {
            return error.code == Int(errAEEventNotPermitted) ? .needsPermission : .unavailable
        }
    }

    static func countEvent(to finder: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let property = NSAppleEventDescriptor(recordDescriptor: ())
        property.setDescriptor(.init(typeCode: typeProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        property.setDescriptor(.init(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        property.setDescriptor(.init(typeCode: 0x74727368), forKeyword: AEKeyword(keyAEKeyData)) // 'trsh'
        property.setDescriptor(.null(), forKeyword: AEKeyword(keyAEContainer))
        guard let trash = property.coerce(toDescriptorType: typeObjectSpecifier) else { return nil }

        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite),
                                           eventID: AEEventID(kAECountElements), targetDescriptor: finder,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(trash, forKeyword: keyDirectObject)
        event.setParam(.init(typeCode: OSType(cObject)), forKeyword: keyAEObjectClass)
        return event
    }
}
