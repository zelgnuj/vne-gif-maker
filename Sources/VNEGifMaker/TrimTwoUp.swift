import AVFoundation
import SwiftUI

/// While trimming or moving the selection: its first and last frame side by side, so you see
/// where both ends land (the live preview can only show one of them).
struct TrimTwoUp: View {
    let clip: Clip
    let aspect: Double
    let edge: AppState.TrimEdge
    @StateObject private var frames = EdgeFrames()

    private var firstTime: Double { clip.inPoint }
    private var lastTime: Double { clip.outPoint - clip.frameDur }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                pane("Khung đầu", firstTime, frames.first, active: edge != .outPoint)
                pane("Khung cuối", lastTime, frames.last, active: edge != .inPoint)
            }
            Text("Thời lượng \(Num.fmt(clip.length, 2, fixed: true)) s")
                .font(.callout.weight(.semibold)).monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.07))
        .allowsHitTesting(false)
        .onAppear { request() }
        .onChange(of: clip.inPoint) { request() }
        .onChange(of: clip.outPoint) { request() }
    }

    private func request() {
        frames.attach(clip.asset, frameDur: clip.frameDur)
        frames.want(first: firstTime + clip.frameDur / 2, last: lastTime + clip.frameDur / 2)
    }

    private func pane(_ title: String, _ t: Double, _ img: CGImage?, active: Bool) -> some View {
        VStack(spacing: 6) {
            Color.black
                .aspectRatio(aspect, contentMode: .fit)
                .overlay {
                    if let img {
                        Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    }
                }
                .clipped()
            .overlay(Rectangle().stroke(active ? Brand.bright : Color.white.opacity(0.2), lineWidth: active ? 2 : 1))
            HStack(spacing: 6) {
                Text(title).foregroundStyle(active ? .white : .secondary)
                Text(Num.time(t)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

/// Exact frames for the two ends. Only the newest request per end is decoded, so dragging
/// fast never queues up a backlog.
@MainActor
final class EdgeFrames: ObservableObject {
    @Published private(set) var first: CGImage?
    @Published private(set) var last: CGImage?
    private var asset: AVAsset?
    private var gen: AVAssetImageGenerator?
    private var shown: [Double?] = [nil, nil]
    private var pending: [Double?] = [nil, nil]
    private var busy = [false, false]

    func attach(_ asset: AVAsset, frameDur: Double) {
        guard asset !== self.asset else { return }
        self.asset = asset
        let g = AVAssetImageGenerator(asset: asset)
        g.maximumSize = CGSize(width: 960, height: 960)
        g.appliesPreferredTrackTransform = true
        let tol = CMTime(seconds: frameDur / 2 * 0.9, preferredTimescale: 90_000)
        g.requestedTimeToleranceBefore = tol
        g.requestedTimeToleranceAfter = tol
        gen = g
        first = nil; last = nil
        shown = [nil, nil]
    }

    func want(first a: Double, last b: Double) {
        pending[0] = a
        pending[1] = b
        run(0); run(1)
    }

    private func run(_ i: Int) {
        guard !busy[i], let t = pending[i], let gen else { return }
        pending[i] = nil
        if let s = shown[i], abs(s - t) < 1e-6 { return }
        busy[i] = true
        Task {
            let img = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 90_000)).image
            busy[i] = false
            if let img {
                shown[i] = t
                if i == 0 { first = img } else { last = img }
            }
            run(i)
        }
    }
}
