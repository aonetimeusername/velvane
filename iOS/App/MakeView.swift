import AVFoundation
import LivePhotoKit
import Photos
import PhotosUI
import SwiftUI

/// Any video → a Live Photo the Lock Screen plays: 3 seconds around the moment you pick, cropped to the screen.
struct MakeView: View {
    @State private var item: PhotosPickerItem?
    @State private var video: URL?
    @State private var duration: Double = 0
    @State private var start: Double = 0
    @State private var focus: Double = 0.5
    @State private var result: LivePhoto?
    @State private var livePhoto: PHLivePhoto?
    @State private var report: String?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("From your video").font(Look.title(36))
                    Text("Pick a clip, choose the moment, and Velvane turns it into a live wallpaper your Lock Screen will play.")
                        .font(.subheadline).foregroundStyle(Look.dim)
                    PhotosPicker(selection: $item, matching: .videos) {
                        Label(video == nil ? "Choose a video" : "Choose another video", systemImage: "film")
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Look.card))
                    }
                    if let video {
                        LoopingVideo(url: video).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 14))
                        if duration > 3 {
                            Text(String(format: "Moment: %.1f–%.1f s of %.1f s", start, start + 3, duration)).font(.footnote).foregroundStyle(Look.dim)
                            Slider(value: $start, in: 0...max(0, duration - 3))
                        }
                        Text("Framing").font(.footnote).foregroundStyle(Look.dim)
                        Slider(value: $focus, in: 0...1)
                        Button { Task { await make() } } label: {
                            HStack { if busy { ProgressView().tint(.black) }; Text("Make Live Photo").font(.system(size: 16, weight: .bold)) }
                                .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .foregroundStyle(.black).background(Capsule().fill(.white)).disabled(busy)
                    }
                    if let livePhoto {
                        LivePhotoPreview(livePhoto: livePhoto).aspectRatio(1320.0 / 2868.0, contentMode: .fit).frame(maxHeight: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        if let report { Text(report).font(.footnote).foregroundStyle(Look.dim) }
                        Button { Task { await save() } } label: {
                            Text("Save to Photos").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .foregroundStyle(.black).background(Capsule().fill(.white))
                    }
                    if let message { Text(message).font(.footnote) }
                }
                .padding(20)
            }
            .background(Color.black)
        }
        .onChange(of: item) { _, new in Task { await load(new) } }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        message = nil; result = nil; livePhoto = nil
        guard let movie = try? await item.loadTransferable(type: PickedMovie.self) else { message = "Couldn't read that video."; return }
        video = movie.url
        duration = (try? await AVURLAsset(url: movie.url).load(.duration).seconds) ?? 0
        start = max(0, min(duration - 3, duration / 2 - 1.5))
    }

    private func make() async {
        guard let video else { return }
        busy = true; defer { busy = false }
        let screen = UIScreen.main.nativeBounds.size     // portrait pixels of this iPhone
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("velvane-\(UUID().uuidString)")
        do {
            let lp = try await LivePhotoMaker.fromVideo(video, start: start, aspect: screen.width / screen.height, focusX: focus,
                                                        stillLongSide: Int(max(screen.width, screen.height)), to: base)
            result = lp
            let r = await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL)
            report = r.ok ? "Lock Screen ready ✓" : "Check: " + r.problems.joined(separator: "; ")
            livePhoto = await withCheckedContinuation { c in
                var done = false
                PHLivePhoto.request(withResourceFileURLs: [lp.photoURL, lp.movieURL], placeholderImage: nil,
                                    targetSize: CGSize(width: 660, height: 1434), contentMode: .aspectFill) { photo, info in
                    if (info[PHLivePhotoInfoIsDegradedKey] as? Bool) == true || done { return }
                    done = true; c.resume(returning: photo)
                }
            }
        } catch { message = error.localizedDescription }
    }

    private func save() async {
        guard let lp = result else { return }
        do { try await Saver.saveLivePhoto(photo: lp.photoURL, movie: lp.movieURL); message = "Saved. Open the Set up tab for the last two taps." }
        catch { message = error.localizedDescription }
    }
}

/// A picked video copied into our temporary folder.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent("pick-\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: dst)
            return PickedMovie(url: dst)
        }
    }
}

struct LivePhotoPreview: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    func makeUIView(context: Context) -> PHLivePhotoView {
        let v = PHLivePhotoView(); v.contentMode = .scaleAspectFill; v.clipsToBounds = true; return v
    }
    func updateUIView(_ v: PHLivePhotoView, context: Context) {
        guard v.livePhoto !== livePhoto else { return }
        v.livePhoto = livePhoto
        v.startPlayback(with: .full)
    }
}
