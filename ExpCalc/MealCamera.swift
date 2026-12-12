import AVFoundation
import SwiftUI
import UIKit
import Vision

/// The photo stays in memory. Only the text confirmed by the user reaches search.
struct MealCamera: View {
    let onSearch: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: Status = .checking
    @State private var photo: UIImage?
    @State private var suggestions: [String] = []
    @State private var query = ""

    private enum Status { case checking, ready, denied, unavailable, analyzing, review }

    var body: some View {
        Group {
            if status == .ready {
                MealPhotoPicker { image in
                    guard let image else { dismiss(); return }
                    photo = image
                    status = .analyzing
                }
                .ignoresSafeArea()
            } else {
                VStack(spacing: 16) {
                    HStack {
                        Text("Камера").expFont(.title2, weight: .semibold)
                        Spacer()
                        ExpIconButton(title: "Закрыть", icon: "xmark") { dismiss() }
                            .accessibilityIdentifier("food.camera.close")
                    }
                    if status == .review {
                        review
                    } else {
                        Spacer()
                        if status == .denied || status == .unavailable {
                            Image(systemName: "camera.fill").font(.largeTitle).foregroundStyle(.secondary)
                            Text(status == .denied ? "Разреши доступ к камере в настройках." : "Камера недоступна на этом устройстве.")
                                .multilineTextAlignment(.center)
                            if status == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                                Button("Открыть настройки") { openURL(url) }.buttonStyle(.glass)
                            }
                            Button("Ввести название") { status = .review }.buttonStyle(.glass)
                        } else {
                            ProgressView().accessibilityLabel("Подготовка камеры или распознавание")
                        }
                        Spacer()
                    }
                }
                .padding(18)
                .background(ExpCalcStyle.canvas.ignoresSafeArea())
            }
        }
        .task { await checkCamera() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, status == .denied,
               AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                status = .ready
            }
        }
        .task(id: status) {
            guard status == .analyzing, let photo else { return }
            let thumbnail = await photo.byPreparingThumbnail(ofSize: CGSize(width: 1600, height: 1600)) ?? photo
            guard !Task.isCancelled else { return }
            self.photo = thumbnail
            let names = await MealPhotoReader().suggestions(from: thumbnail)
            guard !Task.isCancelled else { return }
            suggestions = names
            query = names.first ?? ""
            status = .review
        }
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let photo {
                    Image(uiImage: photo)
                        .resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 210)
                        .clipShape(.rect(cornerRadius: ExpCalcStyle.mediumCardRadius))
                        .accessibilityLabel("Снимок продукта")
                    Text(suggestions.isEmpty ? "Не удалось распознать продукт. Введи название." : "Проверь название продукта")
                        .expFont(.subheadline).foregroundStyle(.secondary)
                }
                TextField("Название продукта", text: $query)
                    .expInputSurface()
                    .submitLabel(.search)
                    .onSubmit(search)
                    .accessibilityIdentifier("food.camera.query")
                ExpPrimaryButton(title: "Найти продукт", icon: "magnifyingglass", action: search)
                    .disabled(trimmedQuery.isEmpty)
                if suggestions.count > 1 {
                    ForEach(suggestions, id: \.self) { name in
                        Button { query = name } label: {
                            HStack {
                                Text(name).multilineTextAlignment(.leading)
                                Spacer()
                                if query == name { Image(systemName: "checkmark").foregroundStyle(ExpCalcStyle.green) }
                            }
                            .expCard(padding: 12, radius: ExpCalcStyle.smallCardRadius)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if photo != nil {
                    Button("Переснять", systemImage: "camera") {
                        photo = nil
                        status = .checking
                        Task { await checkCamera() }
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func search() {
        guard !trimmedQuery.isEmpty else { return }
        onSearch(trimmedQuery)
    }

    private func checkCamera() async {
        guard status == .checking else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            status = .unavailable
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: status = .ready
        case .notDetermined:
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            if !Task.isCancelled { status = allowed ? .ready : .denied }
        case .denied: status = .denied
        default: status = .unavailable
        }
    }
}

private struct MealPhotoPicker: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let completion: (UIImage?) -> Void

        init(_ completion: @escaping (UIImage?) -> Void) { self.completion = completion }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            completion(info[.originalImage] as? UIImage)
        }
    }
}

private actor MealPhotoReader {
    func suggestions(from photo: UIImage) -> [String] {
        guard let image = photo.cgImage else { return [] }
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation(photo.imageOrientation))
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["ru-RU", "en-US"]
        text.usesLanguageCorrection = true
        text.minimumTextHeight = 0.02
        try? handler.perform([text])
        guard !Task.isCancelled else { return [] }
        // Large lettering on the package is generally more useful than the ingredients list.
        let lines = (text.results ?? []).sorted { $0.boundingBox.height > $1.boundingBox.height }
        var names: [String] = []
        for line in lines {
            guard let match = line.topCandidates(1).first, match.confidence >= 0.4 else { continue }
            let name = match.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.count <= 64, name.filter(\.isLetter).count >= 2, !names.contains(name) else { continue }
            names.append(name)
            if names.count == 5 { break }
        }
        if !names.isEmpty { return names }

        let classifier = VNClassifyImageRequest()
        try? handler.perform([classifier])
        for observation in classifier.results ?? [] where observation.confidence >= 0.35 {
            guard let name = Self.foodNames[observation.identifier.lowercased()], !names.contains(name) else { continue }
            names.append(name)
            if names.count == 3 { break }
        }
        return names
    }

    private static let foodNames = [
        "apple": "Яблоко", "banana": "Банан", "orange": "Апельсин", "pear": "Груша",
        "grape": "Виноград", "strawberry": "Клубника", "watermelon": "Арбуз",
        "pineapple": "Ананас", "avocado": "Авокадо", "tomato": "Помидор",
        "potato": "Картофель", "cucumber": "Огурец", "carrot": "Морковь", "broccoli": "Брокколи",
        "salad": "Салат", "bread": "Хлеб", "sandwich": "Сэндвич", "hamburger": "Гамбургер",
        "pizza": "Пицца", "sushi": "Суши", "rice": "Рис", "pasta": "Макароны",
        "spaghetti": "Спагетти", "noodle": "Лапша", "soup": "Суп", "steak": "Стейк",
        "egg": "Яйцо", "cheese": "Сыр", "cake": "Торт", "cookie": "Печенье", "ice_cream": "Мороженое",
        "pancake": "Блины", "waffle": "Вафли", "croissant": "Круассан", "coffee": "Кофе"
    ]

    private func orientation(_ value: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch value {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
