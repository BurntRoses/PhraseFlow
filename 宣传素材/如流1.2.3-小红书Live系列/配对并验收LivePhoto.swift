import AppKit
import AVFoundation
import CoreMedia
import ImageIO
import Photos
import UniformTypeIdentifiers
import Foundation

func writePairedPhoto(from sourceURL: URL, to destinationURL: URL, identifier: String) throws {
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
          let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw NSError(domain: "PhraseFlowLivePhoto", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法读取或写入 Live Photo 静态画面"])
    }
    var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    properties[kCGImagePropertyMakerAppleDictionary] = ["17": identifier]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "PhraseFlowLivePhoto", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法保存 Live Photo 配对信息"])
    }
}

func writePairedMovie(from sourceURL: URL, to destinationURL: URL, identifier: String) async throws {
    let asset = AVURLAsset(url: sourceURL)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    guard let sourceTrack = tracks.first else {
        throw NSError(domain: "PhraseFlowLivePhoto", code: 3, userInfo: [NSLocalizedDescriptionKey: "动态画面没有视频轨道"])
    }

    let reader = try AVAssetReader(asset: asset)
    let videoOutput = AVAssetReaderTrackOutput(track: sourceTrack, outputSettings: nil)
    let writer = try AVAssetWriter(outputURL: destinationURL, fileType: .mov)
    let format = try await sourceTrack.load(.formatDescriptions).first
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
    writer.add(videoInput)
    reader.add(videoOutput)

    let contentIdentifier = AVMutableMetadataItem()
    contentIdentifier.identifier = .quickTimeMetadataContentIdentifier
    contentIdentifier.dataType = "com.apple.metadata.datatype.UTF-8"
    contentIdentifier.value = identifier as NSString
    writer.metadata = [contentIdentifier]

    let stillTimeIdentifier = "mdta/com.apple.quicktime.still-image-time"
    let specification: NSDictionary = [
        kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as NSString: stillTimeIdentifier,
        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as NSString: kCMMetadataBaseDataType_SInt8,
    ]
    var metadataFormat: CMFormatDescription?
    let formatStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
        allocator: kCFAllocatorDefault,
        metadataType: kCMMetadataFormatType_Boxed,
        metadataSpecifications: [specification] as CFArray,
        formatDescriptionOut: &metadataFormat
    )
    guard formatStatus == noErr, let metadataFormat else {
        throw NSError(domain: "PhraseFlowLivePhoto", code: 4, userInfo: [NSLocalizedDescriptionKey: "无法创建 Live Photo 动态标记"])
    }

    let metadataInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: metadataFormat)
    let metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)
    writer.add(metadataInput)
    guard reader.startReading(), writer.startWriting() else {
        throw writer.error ?? reader.error ?? NSError(domain: "PhraseFlowLivePhoto", code: 5)
    }
    writer.startSession(atSourceTime: .zero)

    let stillImageTime = AVMutableMetadataItem()
    stillImageTime.identifier = AVMetadataIdentifier(rawValue: stillTimeIdentifier)
    stillImageTime.dataType = kCMMetadataBaseDataType_SInt8 as String
    stillImageTime.value = NSNumber(value: -1)
    let midpoint = AVTimedMetadataGroup(
        items: [stillImageTime],
        timeRange: CMTimeRange(start: CMTime(seconds: 1.5, preferredTimescale: 600), duration: CMTime(value: 1, timescale: 30))
    )

    let writerQueue = DispatchQueue(label: "com.phraseflow.live-photo.writer")
    let writes = DispatchGroup()
    writes.enter()
    videoInput.requestMediaDataWhenReady(on: writerQueue) {
        while videoInput.isReadyForMoreMediaData {
            if let sample = videoOutput.copyNextSampleBuffer() {
                if !videoInput.append(sample) {
                    reader.cancelReading()
                    videoInput.markAsFinished()
                    writes.leave()
                    return
                }
            } else {
                videoInput.markAsFinished()
                writes.leave()
                return
            }
        }
    }
    writes.enter()
    metadataInput.requestMediaDataWhenReady(on: writerQueue) {
        guard metadataInput.isReadyForMoreMediaData else { return }
        let appended = metadataAdaptor.append(midpoint)
        metadataInput.markAsFinished()
        if !appended { reader.cancelReading() }
        writes.leave()
    }
    writes.wait()
    await withCheckedContinuation { continuation in
        writer.finishWriting { continuation.resume() }
    }
    guard writer.status == .completed else {
        throw writer.error ?? NSError(domain: "PhraseFlowLivePhoto", code: 6, userInfo: [NSLocalizedDescriptionKey: "无法保存 Live Photo 动态画面"])
    }
}

func verifyLivePhoto(photoURL: URL, movieURL: URL) async throws {
    let targetSize = CGSize(width: 1080, height: 1440)
    let result: Bool = await withCheckedContinuation { continuation in
        var completed = false
        _ = PHLivePhoto.request(
            withResourceFileURLs: [photoURL, movieURL],
            placeholderImage: NSImage(contentsOf: photoURL),
            targetSize: targetSize,
            contentMode: .aspectFit
        ) { livePhoto, info in
            guard !completed else { return }
            if let error = info[PHLivePhotoInfoErrorKey] as? Error {
                completed = true
                print("Live Photo 读取失败：\(error.localizedDescription)")
                continuation.resume(returning: false)
            } else if let livePhoto, !(info[PHLivePhotoInfoIsDegradedKey] as? Bool ?? false) {
                completed = true
                print("Live Photo 配对通过：\(Int(livePhoto.size.width)) × \(Int(livePhoto.size.height))")
                continuation.resume(returning: true)
            }
        }
    }
    guard result else {
        throw NSError(domain: "PhraseFlowLivePhoto", code: 7, userInfo: [NSLocalizedDescriptionKey: "Apple 照片框架未能将静态画面和动态画面识别为 Live Photo"])
    }
}

@main
struct LivePhotoPairer {
    static func main() async throws {
        guard CommandLine.arguments.count == 5 else {
            throw NSError(domain: "PhraseFlowLivePhoto", code: 8, userInfo: [NSLocalizedDescriptionKey: "用法：脚本 视频静帧.jpg 临时视频.mp4 输出照片.jpg 输出动态.mov"])
        }
        let stillSource = URL(fileURLWithPath: CommandLine.arguments[1])
        let sourceMovie = URL(fileURLWithPath: CommandLine.arguments[2])
        let photoURL = URL(fileURLWithPath: CommandLine.arguments[3])
        let movieURL = URL(fileURLWithPath: CommandLine.arguments[4])
        let identifier = UUID().uuidString
        try writePairedPhoto(from: stillSource, to: photoURL, identifier: identifier)
        try await writePairedMovie(from: sourceMovie, to: movieURL, identifier: identifier)
        try await verifyLivePhoto(photoURL: photoURL, movieURL: movieURL)
    }
}
