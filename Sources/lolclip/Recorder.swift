import AVFoundation
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Records the game (video + audio) to one file with ScreenCaptureKit.
final class Recorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate, SCStreamOutput {
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private let queue = DispatchQueue(label: "lolclip.samples")
    private let lock = NSLock()
    private var started: Date?
    private var finished = false
    private var failure: String?
    private(set) var describe = ""

    var failed: String? { lock.withLock { failure } }

    /// Seconds into the output file right now.
    var elapsed: Double {
        if let d = output?.recordedDuration.seconds, d.isFinite, d > 0 { return d }
        return lock.withLock { started.map { Date().timeIntervalSince($0) } ?? 0 }
    }

    func start(to url: URL, cfg: Config) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard !content.displays.isEmpty else {
            throw NSError(domain: "lolclip", code: 1, userInfo: [NSLocalizedDescriptionKey: "no display found"])
        }

        // The launcher, the client UI and the game are separate apps; all carry a League bundle ID.
        let lolApps = content.applications.filter {
            let id = $0.bundleIdentifier.lowercased()
            return id.contains("leagueoflegends") || id.contains("riotgames.league")
        }
        let lolPids = Set(lolApps.map { $0.processID })
        var display = content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays[0]
        let lolWindows = content.windows.filter { w in w.owningApplication.map { lolPids.contains($0.processID) } ?? false }
        if let big = lolWindows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }),
           let d = content.displays.first(where: { $0.frame.intersects(big.frame) }) {
            display = d
        }

        let appOnly = !cfg.wholeScreen && !lolApps.isEmpty
        let filter = appOnly
            ? SCContentFilter(display: display, including: lolApps, exceptingWindows: [])
            : SCContentFilter(display: display, excludingWindows: [])

        let scale = Double(filter.pointPixelScale)
        let pxW = Double(display.width) * scale, pxH = Double(display.height) * scale
        let outH = cfg.height > 0 ? min(Double(cfg.height), pxH) : pxH
        let outW = pxW * outH / pxH

        let sc = SCStreamConfiguration()
        sc.width = Int((outW / 2).rounded()) * 2
        sc.height = Int((outH / 2).rounded()) * 2
        sc.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, cfg.fps)))
        sc.capturesAudio = true
        sc.sampleRate = 48000
        sc.channelCount = 2
        sc.excludesCurrentProcessAudio = true
        sc.showsCursor = true
        sc.queueDepth = 6

        let stream = SCStream(filter: filter, configuration: sc, delegate: self)
        let rc = SCRecordingOutputConfiguration()
        rc.outputURL = url
        rc.videoCodecType = .hevc
        rc.outputFileType = .mp4
        let out = SCRecordingOutput(configuration: rc, delegate: self)
        try stream.addRecordingOutput(out)
        // No-op outputs: without them ScreenCaptureKit logs a dropped-frame warning for every sample.
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
        self.output = out
        lock.withLock { if started == nil { started = Date() } }
        describe = "\(sc.width)x\(sc.height)@\(cfg.fps) " + (appOnly ? "League only" : "whole screen")
    }

    func stop() async {
        if let s = stream { try? await s.stopCapture() }
        for _ in 0..<100 {
            if lock.withLock({ finished || failure != nil }) { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock { failure = error.localizedDescription }
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        lock.withLock { started = Date() }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        lock.withLock { finished = true }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        lock.withLock { failure = error.localizedDescription }
    }
}
