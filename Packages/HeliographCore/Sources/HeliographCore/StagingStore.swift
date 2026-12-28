/**
 * The staging area ("暂留区"): what has been received and can still be
 * forwarded. It is the relay point of a hop, for example from an online
 * computer to a phone and on to the controlled machine.
 *
 * Everything is held in memory as bytes. Nothing is serialised, cached or
 * written anywhere, and removing an item zeroes its buffer.
 */

import Foundation
import Observation

public struct StagingLimits: Sendable {
    public var maxItems = 20
    public var maxBytes = 256 * 1024 * 1024
    public init() {}
    public init(maxItems: Int, maxBytes: Int) {
        self.maxItems = maxItems
        self.maxBytes = maxBytes
    }
}

public struct StagingFullError: Error {}

/// One received item. A reference type so that its bytes can be zeroed in place when it is removed,
/// and observable so that a card showing it redraws when it is verified or goes when it is zeroed.
@Observable
public final class StagedItem {
    public let id: String
    public let kind: ContentKind
    public let name: String
    public internal(set) var bytes: [UInt8]
    public let size: Int
    public let sha256: String
    /// What the check code is read from on the sending screen.
    public let fingerprint: String
    /// The sender was on protocol version 1 and showed the plain content hash.
    public let legacyCheck: Bool
    public internal(set) var verified: Bool
    /// Whether a passphrase protected what arrived: false means the frames were in the clear.
    public let encrypted: Bool
    public let addedAt: Date

    init(id: String, kind: ContentKind, name: String, bytes: [UInt8], sha256: String, fingerprint: String, legacyCheck: Bool, verified: Bool, encrypted: Bool, addedAt: Date) {
        self.id = id
        self.kind = kind
        self.name = name
        self.bytes = bytes
        size = bytes.count
        self.sha256 = sha256
        self.fingerprint = fingerprint
        self.legacyCheck = legacyCheck
        self.verified = verified
        self.encrypted = encrypted
        self.addedAt = addedAt
    }

    /// The text of a text item, or nil when the content is not valid UTF-8.
    public func text() -> String? {
        guard kind == .text else { return nil }
        return try? StrictUTF8.decode(bytes)
    }

    /// Called once the item is no longer staged; afterwards `bytes` is all zeros and `isReleased` is true.
    var isReleased = false
}

@MainActor
public final class StagingStore {
    public let limits: StagingLimits
    private let now: () -> Date
    private var items: [String: StagedItem] = [:]
    /// Insertion order of the ids, oldest first.
    private var order: [String] = []
    private var pins: [String: Int] = [:]
    /// Bytes of items removed while a sender was still reading them.
    private var detached: [String: StagedItem] = [:]
    private var listeners: [(id: UUID, listener: () -> Void)] = []

    public init(limits: StagingLimits = StagingLimits(), now: @escaping () -> Date = Date.init) {
        self.limits = limits
        self.now = now
    }

    /**
     * Takes ownership of `bytes`. The caller must not keep or wipe them.
     * `encrypted` says whether a passphrase protected what arrived: false means
     * the frames were in the clear, and anyone could have made them.
     */
    @discardableResult
    public func add(kind: ContentKind, name: String, bytes: [UInt8], sha256: String, fingerprint: String? = nil, legacyCheck: Bool = false, verified: Bool = false, encrypted: Bool = true) throws -> StagedItem {
        guard items.count < limits.maxItems, totalBytes() + bytes.count <= limits.maxBytes else {
            throw StagingFullError()
        }
        let entry = StagedItem(
            id: Hex.encode(randomBytes(8)),
            kind: kind,
            name: name,
            bytes: bytes,
            sha256: sha256,
            fingerprint: fingerprint ?? sha256,
            legacyCheck: legacyCheck,
            verified: verified,
            encrypted: encrypted,
            addedAt: now()
        )
        items[entry.id] = entry
        order.append(entry.id)
        notify()
        return entry
    }

    /// The item as it is stored now, or nil once it has been deleted or cleared (and zeroed).
    public func get(_ id: String) -> StagedItem? {
        items[id]
    }

    /// Newest first.
    public func list() -> [StagedItem] {
        order.reversed().compactMap { items[$0] }
    }

    public func count() -> Int {
        items.count
    }

    public func totalBytes() -> Int {
        items.values.reduce(0) { $0 + $1.size }
    }

    /// Records that the user compared the checksum with the sending side.
    @discardableResult
    public func markVerified(_ id: String) -> StagedItem? {
        guard let entry = items[id] else { return nil }
        guard !entry.verified else { return entry }
        entry.verified = true
        notify()
        return entry
    }

    /// Pins an item's bytes while a sender session is reading them, so that
    /// removing the item meanwhile does not zero the buffer under it.
    public func pin(_ id: String) {
        pins[id, default: 0] += 1
    }

    public func unpin(_ id: String) {
        guard let left = pins[id] else { return }
        if left > 1 {
            pins[id] = left - 1
            return
        }
        pins[id] = nil
        // An item removed while it was pinned is zeroed once nobody reads it.
        if let item = detached[id] {
            detached[id] = nil
            release(item)
        }
    }

    public func remove(_ id: String) {
        guard let entry = items[id] else { return }
        items[id] = nil
        order.removeAll { $0 == id }
        release(entry)
        notify()
    }

    public func clear() {
        for entry in order.compactMap({ items[$0] }) {
            release(entry)
        }
        items.removeAll()
        order.removeAll()
        notify()
    }

    /// Zeroes an item's bytes, unless a sender session is still reading them.
    private func release(_ entry: StagedItem) {
        if pins[entry.id] != nil {
            detached[entry.id] = entry
        } else {
            entry.isReleased = true
            wipe(&entry.bytes)
        }
    }

    /// Calls `listener` whenever an item is added, verified, removed or cleared. Returns what ends the subscription.
    @discardableResult
    public func subscribe(_ listener: @escaping () -> Void) -> () -> Void {
        let id = UUID()
        listeners.append((id, listener))
        return { [weak self] in self?.listeners.removeAll { $0.id == id } }
    }

    private func notify() {
        for entry in listeners { entry.listener() }
    }
}
