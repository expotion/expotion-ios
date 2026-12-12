import Foundation
import Testing
@testable import ExpCalc

@MainActor
struct SessionVaultTests {
    @Test
    func persistsReplacesAndClearsSession() throws {
        let service = "SessionVaultTests.\(UUID().uuidString)"
        let vault = SessionVault(service: service)
        defer { try? vault.clear() }

        #expect(try vault.load() == nil)
        let first = Data([0, 1, 255])
        try vault.save(first)
        let reopened = SessionVault(service: service)
        #expect(try reopened.load() == first)

        let next = Data([7, 8])
        try reopened.save(next)
        #expect(try vault.load() == next)
        try vault.clear()
        try vault.clear()
        #expect(try reopened.load() == nil)
    }

    @Test
    func independentServicesDoNotShareSessionChanges() throws {
        let prefix = "SessionVaultTests.\(UUID().uuidString)"
        let first = SessionVault(service: prefix + ".first")
        let second = SessionVault(service: prefix + ".second")
        defer {
            try? first.clear()
            try? second.clear()
        }

        try first.save(Data([1]))
        #expect(try second.load() == nil)
        try second.save(Data([2]))
        try first.save(Data([3]))
        #expect(try second.load() == Data([2]))
        try first.clear()
        #expect(try second.load() == Data([2]))
    }
}
