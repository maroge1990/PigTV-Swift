import Foundation
import AVFoundation
import CoreMedia
import PigBase
import PigState
import PlayerCore

extension PlaybackModel {
    /// The current values for the Labs stream info line. Async because the
    /// video track's format descriptions and frame rate are loaded properties.
    func streamStats() async -> StreamStats {
        var stats = StreamStats()
        stats.stalls = stallCount
        stats.strategy = routeStrategy
        stats.videoMode = routeVideoMode
        stats.server = serverIdentity
        stats.provider = provider
        guard let item = player.currentItem else { return stats }
        let size = item.presentationSize
        if size.width > 0, size.height > 0 { stats.width = Int(size.width); stats.height = Int(size.height) }
        let log = item.accessLog()?.events ?? []
        if let last = log.last {
            stats.indicatedBitrate = last.indicatedBitrate
            stats.observedBitrate = last.observedBitrate
        }
        stats.droppedFrames = StreamInfoFormat.droppedFrames(log.map(\.numberOfDroppedVideoFrames))
        guard let track = item.tracks.first(where: { $0.assetTrack?.mediaType == .video }) else { return stats }
        let current = Double(track.currentVideoFrameRate)
        if let asset = track.assetTrack {
            if let descriptions = try? await asset.load(.formatDescriptions), let format = descriptions.first {
                let subtype = StreamInfoFormat.fourCC(CMFormatDescriptionGetMediaSubType(format))
                stats.codec = StreamInfoFormat.codecName(subtype)
                let transfer = CMFormatDescriptionGetExtension(format,
                    extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
                let atoms = CMFormatDescriptionGetExtension(format,
                    extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
                let dolby = atoms.map { $0.keys.contains("dvcC") || $0.keys.contains("dvvC") } ?? false
                stats.dynamicRange = StreamInfoFormat.dynamicRange(subtype: subtype, transferFunction: transfer,
                                                                   hasDolbyVisionConfig: dolby)
            }
            if let nominal = try? await asset.load(.nominalFrameRate), nominal > 0 { stats.frameRate = Double(nominal) }
        }
        if stats.frameRate == nil, current > 0 { stats.frameRate = current }
        return stats
    }
}
