import AVFoundation
import Foundation
import Testing
@testable import ExpCalc

struct CameraFlowTests {
    @MainActor private final class Permission: CameraAccessProviding {
        var available = true
        var authorization = AVAuthorizationStatus.notDetermined
        private(set) var requests = 0

        func requestVideoAccess() async -> Bool {
            requests += 1
            return false
        }
    }

    private struct Resolver: BarcodeResolving {
        let result: Result<Product?, APIError>

        func resolveBarcode(_ barcode: String) async throws -> Product? {
            try result.get()
        }
    }

    @MainActor @Test func deniedPermissionAndCameraFailureHaveSeparateRecoveryPaths() async {
        let permission = Permission()
        let access = CameraAccessModel(provider: permission)
        await access.request()
        #expect(permission.requests == 1)
        #expect(access.needsSettings)
        #expect(!access.canRetry)
        permission.authorization = .authorized
        access.refreshAfterSettings()
        #expect(access.isReady)
        #expect(access.message == nil)
        access.reportFailure("Ошибка")
        #expect(access.canRetry)
        #expect(!access.needsSettings)
        access.retry()
        #expect(access.isReady)
        #expect(permission.requests == 1)
    }

    @MainActor @Test func unavailableCameraDoesNotRequestAccess() async {
        let permission = Permission()
        permission.available = false
        let access = CameraAccessModel(provider: permission)
        await access.request()
        #expect(permission.requests == 0)
        #expect(access.message != nil)
        #expect(!access.needsSettings)
    }

    @MainActor @Test func lookupRetriesOnlyWhenNoRouteWasAvailable() async {
        let model = BarcodeLookupModel(initialCode: "00123456")
        let first = model.request
        await model.lookup(first, using: Resolver(result: .failure(.noReadyRoute)))
        model.connectionRestored()
        #expect(model.request != first)
        let retry = model.request
        let item = Product(id: "1", name: "Чай", barcode: "00123456")
        await model.lookup(retry, using: Resolver(result: .success(item)))
        model.connectionRestored()
        #expect(model.request == retry)
        guard case .found(let selected)? = model.response?.outcome else {
            Issue.record("Нет результата поиска")
            return
        }
        #expect(selected == item)
        model.query = "12345678"
        model.selectingRequest = retry
        let stale = await model.resolveSelection(retry, using: Resolver(result: .success(item)))
        #expect(stale == nil)
        #expect(model.selectingRequest == nil)
    }

    @Test func zoomStepsRespectHardwareAndDisplayedZoom() {
        let range = CameraPolicy.zoomBounds(deviceRange: 1...15, multiplier: 0.5)
        #expect(range == 1...8)
        #expect(CameraPolicy.zoomOptions(in: range, multiplier: 0.5) == [0.5, 1, 2, 3, 4])
        #expect(CameraPolicy.zoomOptions(in: 1...2.99, multiplier: 1) == [1, 2, 3])
    }

    @Test func labelCropMatchesRotatedAspectFill() {
        let frame = LabelFrame(preview: CGSize(width: 100, height: 100),
                               sensor: CGSize(width: 200, height: 100), rotation: -90)
        #expect(frame.orientation == .left)
        #expect(frame.crop == CGRect(x: 0, y: 0.25, width: 1, height: 0.5))
    }

    @Test func textCellsAreGroupedAndLowConfidenceNumbersSurvive() {
        let lines = LabelRows.assemble([
            .init(box: CGRect(x: 0.6, y: 0.3, width: 0.2, height: 0.1), text: "5 г", confidence: 0.3),
            .init(box: CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.1), text: " На 100 г ", confidence: 1),
            .init(box: CGRect(x: 0.1, y: 0.32, width: 0.3, height: 0.1), text: "Жиры", confidence: 1),
            .init(box: CGRect(x: 0.9, y: 0.32, width: 0.1, height: 0.1), text: "шум", confidence: 0.3)
        ])
        #expect(lines == ["На 100 г", "Жиры 5 г"])
        #expect(LabelNutrition.parse(lines).fat == 5)
    }
}
