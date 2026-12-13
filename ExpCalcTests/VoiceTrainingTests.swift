import Foundation
import Synchronization
import Testing
@testable import ExpCalc

struct VoiceTrainingTests {
    @Test func onlyMicrophoneFinalCarriesIDAndConfirmationContainsOnlyIDs() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VoiceProtocol.self]
        let session = HTTPSession(baseURL: URL(string: "https://fixture.invalid")!, session: URLSession(configuration: config))
        let remote = VoiceMealRemote(http: HTTPClient(transport: RoutedHTTPTransport(session: session), connection: nil, replaying: false))
        let id = UUID()
        _ = try await remote.parseVoiceMeal(transcript: "рис 100 г", partial: true, requestID: id)
        _ = try await remote.parseVoiceMeal(transcript: "рис 100 г", partial: false)
        _ = try await remote.parseVoiceMeal(audio: Data([1]))
        let result = try await remote.parseVoiceMeal(transcript: "рис 100 г", partial: false, requestID: id)
        let sample = try #require(result.sampleId.flatMap(UUID.init(uuidString:)))
        await remote.confirm(sampleID: sample, entryIDs: ["offline:1"])
        await remote.confirm(sampleID: sample, entryIDs: ["entry1", "entry2"])
        let requests = VoiceProtocol.requests.withLock { $0 }
        #expect(requests.map { $0.value(forHTTPHeaderField: "X-Voice-Request-Id") } == [nil, nil, nil, id.uuidString.lowercased(), nil])
        let last = try #require(requests.last)
        #expect(last.httpMethod == "POST")
        #expect(last.url?.path == "/api/voice-training")
        let data = try #require(last.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body.count == 2)
        #expect(body["sampleId"] as? String == sample.uuidString.lowercased())
        #expect(body["entryIds"] as? [String] == ["entry1", "entry2"])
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
        let json = #"{"transcript":"рис 100 г","items":[],"sampleId":"a6bb9b8e-254a-4db4-b00c-92783e973802","confirmed":true}"#
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
