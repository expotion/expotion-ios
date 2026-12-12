import Foundation
import Testing
@testable import ExpCalc

struct ConnectionErrorMessageTests {
    @Test func networkFailuresDoNotShowInlineErrors() {
        #expect(ConnectionRegion.inlineMessage(for: APIError.noReadyRoute) == nil)
        #expect(ConnectionRegion.inlineMessage(for: URLError(.notConnectedToInternet)) == nil)
        #expect(ConnectionRegion.inlineMessage(for: APIError.failed(status: 503, message: "Unavailable")) == nil)
    }

    @Test func cancelledSearchDoesNotShowAnError() {
        #expect(ConnectionRegion.inlineMessage(for: CancellationError()) == nil)
        #expect(ConnectionRegion.inlineMessage(for: URLError(.cancelled)) == nil)
    }

    @Test func nonNetworkErrorsPreserveTheirDescriptions() {
        let errors = [APIError.invalidProductNutrition, .failed(status: 422, message: "Введите вес")]
        for error in errors {
            #expect(ConnectionRegion.inlineMessage(for: error) == error.localizedDescription)
        }
    }
}
