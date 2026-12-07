import AVFoundation
import SwiftUI

/// "Duyệt cảnh": the selected video as a grid of its scenes, in place of the preview.
/// Hover a tile to skim through it; click to take it.
struct SceneBrowser: View {
    @EnvironmentObject var state: AppState
    let clip: Clip
    @StateObject private var thumbs = SceneThumbs()

    /// One tile: a scene, or a 3–5 s part of a long one.
    struct Scene: Identifiable {
        let index: Int
        let start: Double
        let end: Double
        let scene: Int          // which scene it belongs to
        let part: Int           // 1-based; parts > 1 continue the same shot
        let parts: Int
        var id: Int { index }
        var length: Double { end - start }
    }

    /// Tiles don't depend on scene detection alone, so the grid stays useful when it misses
    /// cuts (one long shot, slow dissolves, handheld) or finds too many (flashes, fast motion):
    /// - scenes under `minTile` are merged into the next one;
    /// - scenes over `longScene` are split evenly into parts of at most `maxPart` (3–5 s each).
    /// Without any cuts (or before detection finishes) the grid is just even 3–5 s parts.
    static let minTile = 1.5
    static let maxPart = 5.0

    static func tiles(cuts: [Double], duration: Double) -> [Scene] {
        var bounds: [Double] = [0]
        for c in cuts where c > 0.01 && c < duration - 0.01 && c - bounds.last! >= minTile { bounds.append(c) }
        if duration - bounds.last! < minTile, bounds.count > 1 { bounds.removeLast() }
        bounds.append(duration)
        var out: [Scene] = []
        for i in 0..<(bounds.count - 1) {
            let a = bounds[i], b = bounds[i + 1], len = b - a
            let n = len > longScene ? Int((len / maxPart).rounded(.up)) : 1
            for k in 0..<n {
                out.append(Scene(index: out.count, start: a + len * Double(k) / Double(n),
                                 end: k == n - 1 ? b : a + len * Double(k + 1) / Double(n),
                                 scene: i, part: k + 1, parts: n))
            }
        }
        return out
    }

    private var scenes: [Scene] { Self.tiles(cuts: clip.cuts, duration: clip.duration) }
    private var sceneCount: Int { (scenes.last?.scene ?? -1) + 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 10)], spacing: 12) {
                        ForEach(scenes) { s in
                            SceneTile(scene: s, clip: clip, thumbs: thumbs,
                                      selected: s.start < clip.outPoint - 0.001 && s.end > clip.inPoint + 0.001)
                                .id(s.id)
                        }
                    }
                    .padding(12)
                }
                .onAppear {
                    if let s = scenes.first(where: { $0.end > clip.inPoint + 0.001 }) { proxy.scrollTo(s.id, anchor: .center) }
                }
            }
        }
        .background(Color(white: 0.07))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .onAppear { thumbs.attach(clip.asset) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Duyệt cảnh").font(.headline)
            if let p = clip.sceneProgress {
                ProgressView(value: p).frame(width: 80).controlSize(.small)
                Text("Đang tìm cảnh \(Int(p * 100))% · phần chưa quét tạm chia đều").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("\(sceneCount) cảnh, chia thành \(scenes.count) ô · rê chuột để xem nhanh, nhấp để lấy").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Xong") { state.browsingScenes = false }
                .keyboardShortcut(.cancelAction)
                .help("Quay lại khung xem trước (Esc hoặc G)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

private struct SceneTile: View {
    @EnvironmentObject var state: AppState
    let scene: SceneBrowser.Scene
    let clip: Clip
    @ObservedObject var thumbs: SceneThumbs
    let selected: Bool
    @StateObject private var hv = TileHover()
    private var hover: Double? { hv.at }

    private var poster: Double { scene.start + min(scene.length / 2, 1.5) }
    private var hoverTime: Double? { hover.map { scene.start + $0 * scene.length } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    Color.black
                    if scene.parts > 1 {
                        Text("\(scene.part)/\(scene.parts)")
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.black.opacity(0.6), in: Capsule())
                            .padding(5)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .zIndex(1)
                            .help("Phần \(scene.part)/\(scene.parts) của một cảnh dài")
                    }
                    if let img = (hover != nil ? hv.skim : nil) ?? thumbs.images[poster] {
                        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                    }
                    if let h = hover {
                        Rectangle().fill(Brand.bright)
                            .frame(width: 2, height: geo.size.height)
                            .offset(x: h * (geo.size.width - 2))
                        Rectangle().fill(Brand.bright).frame(width: geo.size.width, height: 5)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        hv.at = min(max(p.x / max(geo.size.width, 1), 0), 1)
                        requestSkim()
                    case .ended:
                        hv.at = nil
                        hv.task?.cancel()
                    }
                }
                .onTapGesture { state.pickScene(scene.start, scene.end) }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(selected ? Brand.bright : Color.white.opacity(0.12),
                                                              lineWidth: selected ? 3 : 1))
            HStack {
                Text(Num.time(hoverTime ?? scene.start)).monospacedDigit()
                Spacer()
                Text("\(Num.fmt(scene.length, 1)) s").monospacedDigit()
                    .foregroundStyle(scene.length >= 3 && scene.length <= 6 ? Color.green.opacity(0.9) : Color.secondary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .environment(\.colorScheme, .dark)
        .help("Nhấp để lấy đoạn này")
        .onAppear { thumbs.request(poster) }
    }

    private func requestSkim() {
        guard let t = hoverTime else { return }
        hv.task?.cancel()
        hv.task = Task {
            try? await Task.sleep(for: .milliseconds(25))
            guard !Task.isCancelled, let img = await thumbs.frame(at: t) else { return }
            if !Task.isCancelled { hv.skim = img }
        }
    }
}

/// A tile's hover state (a class: @State needs macros this toolchain lacks).
@MainActor
final class TileHover: ObservableObject {
    @Published var at: Double?          // 0…1 across the tile while the pointer is over it
    @Published var skim: CGImage?
    var task: Task<Void, Never>?
}

extension SceneBrowser {
    /// Scenes longer than this are split into parts.
    static let longScene = 6.0
}

/// Poster frames for the scene grid, plus quick frames for skimming.
@MainActor
final class SceneThumbs: ObservableObject {
    @Published private(set) var images: [Double: CGImage] = [:]
    private var asset: AVAsset?
    private var posterGen: AVAssetImageGenerator?
    private var skimGen: AVAssetImageGenerator?
    private var requested = Set<Double>()

    func attach(_ asset: AVAsset) {
        guard asset !== self.asset else { return }
        self.asset = asset
        images = [:]
        requested = []
        posterGen = Self.generator(asset, tolerance: 0.25)
        skimGen = Self.generator(asset, tolerance: 0.12)
    }

    private static func generator(_ asset: AVAsset, tolerance: Double) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: asset)
        g.maximumSize = CGSize(width: 400, height: 400)
        g.appliesPreferredTrackTransform = true
        let tol = CMTime(seconds: tolerance, preferredTimescale: 600)
        g.requestedTimeToleranceBefore = tol
        g.requestedTimeToleranceAfter = tol
        return g
    }

    func request(_ t: Double) {
        guard let gen = posterGen, !requested.contains(t) else { return }
        requested.insert(t)
        Task {
            if let img = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image {
                images[t] = img
            } else {
                requested.remove(t)
            }
        }
    }

    func frame(at t: Double) async -> CGImage? {
        guard let gen = skimGen else { return nil }
        return try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
    }
}
