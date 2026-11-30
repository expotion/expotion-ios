import Testing
@testable import ExpCalc

struct BarcodeQueryTests {
    @Test
    func acceptsSupportedLengthsAndKeepsLeadingZeroes() {
        #expect(BarcodeQuery.exactCode("0000 0123") == "00000123")
        #expect(BarcodeQuery.exactCode("000123456") == "000123456")
        #expect(BarcodeQuery.exactCode("00 012345678901") == "00012345678901")
    }

    @Test
    func rejectsIncompleteOrMixedQueries() {
        #expect(BarcodeQuery.exactCode("0012345") == nil)
        #expect(BarcodeQuery.exactCode("000123456789012") == nil)
        #expect(BarcodeQuery.exactCode("молоко 00123456") == nil)
        #expect(BarcodeQuery.exactCode("0012-3456") == nil)
    }
}
