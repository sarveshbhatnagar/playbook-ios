import PhotosUI
import PlaybookKit
import SwiftUI
import UIKit

/// In-memory cache of downloaded chart screenshots, keyed by image id.
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(id: String, client: APIClient) async -> UIImage? {
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let data = try? await client.imageData(id: id), let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: id as NSString)
        return img
    }
}

/// A chart screenshot fetched with the app's token.
struct AuthedImage: View {
    let id: String
    @Environment(AuthManager.self) private var auth
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Theme.bg
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if failed {
                Image(systemName: "photo").foregroundStyle(Theme.dim)
            } else {
                ProgressView()
            }
        }
        .task(id: id) {
            image = await ImageCache.shared.image(id: id, client: auth.client)
            failed = image == nil
        }
    }
}

/// The charts on a trade, with full-screen viewing and (premium) upload.
struct TradeAttachmentsCard: View {
    let tradeID: String
    @Environment(AuthManager.self) private var auth
    @Environment(LedgerStore.self) private var store
    @State private var pick: PhotosPickerItem?
    @State private var uploading = false
    @State private var error: String?
    @State private var viewing: String?

    var body: some View {
        let trade = store.ledger.trade(id: tradeID)
        let images = trade?.allImages ?? []
        if !images.isEmpty || store.premium {
            Card {
                HStack {
                    SectionLabel("Charts · \(images.count)")
                    Spacer()
                    if store.premium {
                        PhotosPicker(selection: $pick, matching: .images) {
                            if uploading { ProgressView().controlSize(.small) } else { Label("Add", systemImage: "plus") }
                        }
                        .font(Theme.mono(13))
                        .disabled(uploading)
                    }
                }
                if images.isEmpty {
                    Text("Attach a screenshot of the chart you traded from.")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(images) { img in
                        Button { viewing = img.id } label: {
                            AuthedImage(id: img.id)
                                .frame(height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(img.name.isEmpty ? "Chart" : img.name)
                    }
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.red) }
            }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                Task { await upload(item) }
            }
            .fullScreenCover(item: Binding(
                get: { viewing.map { ViewingImage(id: $0) } },
                set: { viewing = $0?.id }
            )) { v in
                ZoomableImage(id: v.id) { viewing = nil }
            }
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        uploading = true
        error = nil
        defer { uploading = false; pick = nil }
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let ui = UIImage(data: raw),
              let jpeg = Self.jpeg(ui)
        else {
            error = "Couldn't read that image."
            return
        }
        do {
            let meta = try await auth.client.uploadImage(jpeg, name: "chart-\(Dates.iso()).jpg", mime: "image/jpeg")
            guard meta["id"]?.stringValue != nil else { throw APIError.decoding }
            store.update { l in
                guard var t = l.trade(id: tradeID) else { return }
                t.images = t.images + [Attachment(raw: meta)]
                l.upsert(t)
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Upload failed."
        }
    }

    /// JPEG under the server's 5 MB cap, scaled down if needed.
    static func jpeg(_ image: UIImage) -> Data? {
        var img = image
        let maxSide: CGFloat = 2400
        let side = max(img.size.width, img.size.height)
        if side > maxSide {
            let s = maxSide / side
            let size = CGSize(width: img.size.width * s, height: img.size.height * s)
            img = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        for q in [0.85, 0.7, 0.5, 0.35] as [CGFloat] {
            if let d = img.jpegData(compressionQuality: q), d.count < 4_800_000 { return d }
        }
        return nil
    }
}

private struct ViewingImage: Identifiable { let id: String }

/// Full-screen chart with pinch to zoom.
struct ZoomableImage: View {
    let id: String
    var onClose: () -> Void
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AuthedImage(id: id)
                .scaleEffect(scale)
                .gesture(MagnificationGesture()
                    .onChanged { scale = max(1, min(5, last * $0)) }
                    .onEnded { _ in last = scale })
                .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5; last = scale } }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundStyle(.white.opacity(0.8))
            }
            .padding()
            .accessibilityLabel("Close")
        }
    }
}
