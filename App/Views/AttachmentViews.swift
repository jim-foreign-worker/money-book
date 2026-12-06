import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 입력 화면에서 다루는 사진 한 장. 이미 저장된 첨부이거나, 이번에 새로 고른 사진이다.
struct EditorPhoto: Identifiable {
    let id = UUID()
    var existing: Attachment?
    var prepared: PhotoTools.Prepared?
    var isReceipt = false

    var thumbnail: Data? { prepared?.thumbnail ?? existing?.thumbnailData }
    var full: Data? { prepared?.full ?? existing?.imageData ?? existing?.thumbnailData }
}

/// 사진 첨부 구역: 영수증뿐 아니라 음식·물건 사진 등 아무 사진이나 여러 장.
struct PhotoAttachmentsSection: View {
    @Binding var photos: [EditorPhoto]

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var viewing: EditorPhoto?
    @State private var isLoading = false

    static let maxPhotos = 10

    var body: some View {
        Section {
            if !photos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(photos) { photo in
                            thumbnail(photo)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            HStack(spacing: 16) {
                #if os(iOS)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("촬영", systemImage: "camera") }
                }
                #endif
                PhotosPicker(selection: $pickerItems, maxSelectionCount: max(1, Self.maxPhotos - photos.count),
                             matching: .images) {
                    Label("사진 추가", systemImage: "photo.on.rectangle")
                }
                Button { showFiles = true } label: { Label("파일", systemImage: "folder") }
                if isLoading { ProgressView() }
            }
            .buttonStyle(.borderless)
            .disabled(photos.count >= Self.maxPhotos)
        } header: {
            Text("사진")
        } footer: {
            Text("영수증, 음식 사진 등 최대 \(Self.maxPhotos)장. 사진은 줄여서 저장하고 iCloud로 동기화합니다.")
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            Task { await load(items) }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls.prefix(Self.maxPhotos - photos.count) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { add(data) }
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { data in add(data) }.ignoresSafeArea()
        }
        #endif
        .sheet(item: $viewing) { photo in PhotoViewer(photo: photo) }
    }

    private func thumbnail(_ photo: EditorPhoto) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let data = photo.thumbnail, let image = Image(data: data) {
                    image.resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.2)
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onTapGesture { viewing = photo }

            Button {
                photos.removeAll { $0.id == photo.id }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
            }
            .buttonStyle(.borderless)
            .padding(3)
            .accessibilityLabel("사진 삭제")

            if photo.isReceipt {
                Text("영수증").font(.caption2.bold()).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(4)
            }
        }
        .frame(width: 84, height: 84)
    }

    private func load(_ items: [PhotosPickerItem]) async {
        isLoading = true
        defer { isLoading = false }
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { add(data) }
        }
    }

    private func add(_ data: Data) {
        guard photos.count < Self.maxPhotos, let prepared = PhotoTools.prepare(data) else { return }
        photos.append(EditorPhoto(prepared: prepared))
    }
}

/// 사진 크게 보기.
struct PhotoViewer: View {
    let photo: EditorPhoto
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                if let data = photo.full, let image = Image(data: data) {
                    image.resizable().scaledToFit().frame(minWidth: 300)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 600, minHeight: 600)
        #endif
    }
}
