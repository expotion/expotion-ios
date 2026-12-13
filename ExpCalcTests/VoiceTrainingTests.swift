import Foundation
import Synchronization
import Testing
@testable import ExpCalc

struct VoiceTrainingTests {
    @MainActor
    @Test func onlyMicrophoneFinalCarriesIDAndConfirmationContainsOnlyIDs() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VoiceProtocol.self]
        let session = HTTPSession(baseURL: URL(string: "https://fixture.invalid")!, session: URLSession(configuration: config))
        let remote = VoiceMealRemote(http: HTTPClient(transport: RoutedHTTPTransport(session: session), connection: nil, replaying: false))
        let id = UUID()
        _ = try await remote.parseVoiceMeal(transcript: "рис 100 г")
        _ = try await remote.parseVoiceMeal(audio: Data([1]))
        let result = try await remote.parseVoiceMeal(transcript: "рис 100 г", requestID: id)
        let sample = try #require(result.sampleId.flatMap(UUID.init(uuidString:)))
        await remote.confirm(sampleID: sample, entryIDs: ["offline:1"])
        await remote.confirm(sampleID: sample, entryIDs: ["entry1", "entry2"])
        let requests = VoiceProtocol.requests.withLock { $0 }
        #expect(requests.map { $0.value(forHTTPHeaderField: "X-Voice-Request-Id") } == [nil, nil, id.uuidString.lowercased(), nil])
        let finalData = try #require(requests[2].httpBody)
        let final = try #require(JSONSerialization.jsonObject(with: finalData) as? [String: Any])
        #expect(final["partial"] as? Bool == false)
        #expect(final["transcript"] as? String == "рис 100 г")
        let last = try #require(requests.last)
        #expect(last.httpMethod == "POST")
        #expect(last.url?.path == "/api/voice-training")
        let data = try #require(last.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body.count == 2)
        #expect(body["sampleId"] as? String == sample.uuidString.lowercased())
        #expect(body["entryIds"] as? [String] == ["entry1", "entry2"])

        let api = APIClient(context: RepositoryContext(session: session, connection: nil))
        let product = Product(id: "rice", name: "Рис")
        let day = "2026-12-12"
        _ = try await api.diaryRepository.addEntry(productID: product.id, grams: 100, date: day, meal: .lunch)
        _ = try await VoiceMealRepository(api: api).record(product: product, grams: 100, day: day, meal: .lunch, sampleID: sample)
        let basket = MealBasket()
        basket.add(product, grams: 100, sampleID: sample)
        basket.add(product, grams: 100)
        try await basket.save(api: api, day: day, meal: .lunch)
        let posts = VoiceProtocol.requests.withLock { $0.filter { $0.url?.path == "/api/entries" && $0.httpMethod == "POST" } }
        let keys: [String?] = try posts.map { request in
            let data = try #require(request.httpBody)
            let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(request.value(forHTTPHeaderField: "X-Voice-Request-Id") == nil)
            if let value = fields["voiceSampleId"] { return try #require(value as? String) }
            return nil
        }
        let expected = sample.uuidString.lowercased()
        #expect(keys == [nil, expected, expected, nil])
    }
}

private final class VoiceProtocol: URLProtocol, @unchecked Sendable {
    static let requests = Mutex<[URLRequest]>([])
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var captured = request
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var body = Data()
            var bytes = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&bytes, maxLength: 1024)
                guard count > 0 else { break }
                body.append(contentsOf: bytes.prefix(count))
            }
            captured.httpBody = body
        }
        Self.requests.withLock { $0.append(captured) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let json = request.url?.path == "/api/entries"
            ? #"{"entry":{"id":"entry1","product":{"id":"rice","name":"Рис"},"grams":100,"date":"2026-12-12"}}"#
            : #"{"transcript":"рис 100 г","items":[],"sampleId":"a6bb9b8e-254a-4db4-b00c-92783e973802","confirmed":true}"#
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
