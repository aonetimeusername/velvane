import SwiftUI

struct GalleryView: View {
    @State private var open: PhoneWallpaper?
    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Velvane").font(Look.title(44))
                    Text("Live wallpapers that move on the Lock Screen when your iPhone wakes.").font(.subheadline).foregroundStyle(Look.dim)
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(PhoneCatalog.all) { w in
                            Button { open = w } label: {
                                ZStack(alignment: .bottomLeading) {
                                    LoopingVideo(url: w.previewURL).aspectRatio(1320.0 / 2868.0, contentMode: .fit)
                                    Text(w.title).font(.system(size: 13, weight: .semibold)).padding(10)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .background(Color.black)
            .sheet(item: $open) { WallpaperDetail(wallpaper: $0) }
        }
    }
}

struct WallpaperDetail: View {
    let wallpaper: PhoneWallpaper
    @State private var status: String?
    @State private var busy = false

    var body: some View {
        ZStack(alignment: .bottom) {
            LoopingVideo(url: wallpaper.previewURL).ignoresSafeArea()
            VStack(spacing: 10) {
                if let status { Text(status).font(.footnote).padding(10).background(.ultraThinMaterial, in: Capsule()) }
                Button {
                    guard let p = wallpaper.photoURL, let m = wallpaper.movieURL else { return }
                    busy = true
                    Task {
                        do { try await Saver.saveLivePhoto(photo: p, movie: m); status = "Saved. Open the Set up tab for the last two taps." }
                        catch { status = error.localizedDescription }
                        busy = false
                    }
                } label: {
                    HStack { if busy { ProgressView().tint(.black) }; Text("Save as Live Photo").font(.system(size: 16, weight: .bold)) }
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .foregroundStyle(.black).background(Capsule().fill(.white))
            }
            .padding(24)
        }
        .presentationDragIndicator(.visible)
    }
}
