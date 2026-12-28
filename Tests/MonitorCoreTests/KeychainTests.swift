import Foundation
import Security
import Synchronization
import Testing
@testable import MonitorCore

/// Stands in for the macOS Keychain. A locked item is readable only once the user has been asked.
private final class FakeKeychain: Sendable {
    let log = Mutex<[Bool]>([])
    let isOpen: Mutex<Bool>
    let userAgrees: Bool
    init(open: Bool, userAgrees: Bool = true) { isOpen = Mutex(open); self.userAgrees = userAgrees }
    var asked: Int { log.withLock { $0.count { $0 } } }
    var silent: Int { log.withLock { $0.count { !$0 } } }
    var store: KeychainStore {
        KeychainStore(service: "test") { _, mayAsk in
            self.log.withLock { $0.append(mayAsk) }
            if mayAsk, self.userAgrees { self.isOpen.withLock { $0 = true } }
            guard self.isOpen.withLock({ $0 }) else { return (mayAsk ? errSecUserCanceled : errSecInteractionNotAllowed, nil) }
            return (errSecSuccess, Data("secret".utf8))
        }
    }
}

@Suite struct KeychainTests {
    @Test func readsEachKeyOnce() throws {
        let k = FakeKeychain(open: true), store = k.store
        for _ in 1...5 { #expect(try store.read(.elevenLabsKey) == "secret") }
        #expect(k.silent == 1 && k.asked == 0)
    }

    @Test func backgroundReadsNeverAsk() throws {
        let k = FakeKeychain(open: false), store = k.store
        for _ in 1...5 { #expect(throws: KeychainStore.needsAccess) { try store.read(.elevenLabsKey) } }
        #expect(k.asked == 0)
        #expect(ConnectionState.failed(KeychainStore.needsAccess.message).needsKeyAccess)
        #expect(!ConnectionState.failed("Key rejected").needsKeyAccess)
    }

    @Test func oneRequestIsEnough() throws {
        let k = FakeKeychain(open: false), store = k.store
        try store.requestAccess(to: .elevenLabsKey)
        for _ in 1...5 { #expect(try store.read(.elevenLabsKey) == "secret") }
        #expect(k.asked == 1 && k.silent == 0)
    }

    @Test func aRefusalCanBeTriedAgain() {
        let k = FakeKeychain(open: false, userAgrees: false), store = k.store
        for _ in 1...2 { #expect(throws: KeychainStore.needsAccess) { try store.requestAccess(to: .elevenLabsKey) } }
        #expect(k.asked == 2)
    }
}
