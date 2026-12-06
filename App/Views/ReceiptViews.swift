import MoneyBookCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 거래 목록 툴바의 '영수증' 메뉴: 카메라(iOS) · 사진 보관함 · 파일(Mac).
struct ReceiptMenu: View {
    @Binding var scan: ReceiptScan?

    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var isScanning = false
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            #if os(iOS)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { showCamera = true } label: { Label("영수증 촬영", systemImage: "camera") }
            }
            #endif
            Button { showPhotos = true } label: { Label("사진에서 선택", systemImage: "photo") }
            Button { showFiles = true } label: { Label("파일에서 선택", systemImage: "folder") }
        } label: {
            if isScanning {
                ProgressView()
            } else {
                Label("영수증", systemImage: "doc.text.viewfinder")
            }
        }
        .disabled(isScanning)
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { await run(data) }
                else { errorMessage = String(localized: "사진을 불러오지 못했습니다.") }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = String(localized: "사진을 불러오지 못했습니다.")
                return
            }
            Task { await run(data) }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { data in Task { await run(data) } }.ignoresSafeArea()
        }
        #endif
        .alert("영수증을 읽지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("확인") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func run(_ data: Data) async {
        isScanning = true
        defer { isScanning = false }
        do {
            scan = try await ReceiptScanner.scan(imageData: data)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 입력 화면 위쪽에 붙는 '영수증에서 읽은 내용' 구역.
struct ReceiptSection: View {
    let scan: ReceiptScan
    let accountWarning: String?

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                if let data = scan.thumbnail, let image = Image(data: data) {
                    image.resizable().scaledToFit().frame(width: 72, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("영수증에서 읽은 값을 채웠습니다. 저장 전에 확인하세요.").font(.footnote)
                    if scan.draft.amount == nil {
                        Label("금액을 찾지 못했습니다", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                    } else if scan.draft.amountSource == .largestAmount {
                        Label("합계 항목을 못 찾아 가장 큰 금액을 넣었습니다", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if scan.draft.day == nil {
                        Label("날짜를 찾지 못해 오늘로 넣었습니다", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if let accountWarning {
                        Label(accountWarning, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            DisclosureGroup("인식된 글자 (\(scan.lines.count)줄)") {
                Text(scan.lines.joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled)
            }
        } header: {
            Text("영수증")
        }
    }
}

extension Image {
    init?(data: Data) {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        self.init(uiImage: image)
        #else
        guard let image = NSImage(data: data) else { return nil }
        self.init(nsImage: image)
        #endif
    }
}

#if os(iOS)
/// 카메라 촬영(UIImagePickerController). 시뮬레이터에는 카메라가 없어 메뉴에서 숨긴다.
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                parent.onCapture(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
#endif
