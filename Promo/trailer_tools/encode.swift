// PNG sequence + WAV -> MP4 (H.264 High, AAC), with AVFoundation (no ffmpeg needed).
//   swift encode.swift <frames dir> <prefix> <fps> <audio.wav> <out.mp4> [bitrate Mbps]
// Frames are <dir>/<prefix>00000000.png, <prefix>00000001.png, ...
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import VideoToolbox

let args = CommandLine.arguments
guard args.count >= 6 else { print("usage: encode.swift dir prefix fps audio.wav out.mp4 [mbps]"); exit(1) }
let dir = args[1], prefix = args[2]
let fps = Int32(args[3])!
let audioURL = URL(fileURLWithPath: args[4])
let outURL = URL(fileURLWithPath: args[5])
let mbps = args.count > 6 ? Double(args[6])! : 20.0
try? FileManager.default.removeItem(at: outURL)

func framePath(_ i: Int) -> String { String(format: "%@/%@%08d.png", dir, prefix, i) }
var count = 0
while FileManager.default.fileExists(atPath: framePath(count)) { count += 1 }
guard count > 0 else { print("no frames"); exit(1) }
func loadImage(_ i: Int) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: framePath(i)) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}
let first = loadImage(0)!
let width = first.width, height = first.height
print("frames: \(count)  \(width)x\(height) @ \(fps) fps")

let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
let videoSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ],
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: Int(mbps * 1_000_000),
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoExpectedSourceFrameRateKey: fps,
        AVVideoMaxKeyFrameIntervalKey: fps,
        AVVideoAllowFrameReorderingKey: true,
    ],
]
let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
videoIn.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
])
writer.add(videoIn)

let asset = AVURLAsset(url: audioURL)
let reader = try AVAssetReader(asset: asset)
let track = asset.tracks(withMediaType: .audio)[0]
let readerOut = AVAssetReaderTrackOutput(track: track, outputSettings: [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVLinearPCMBitDepthKey: 16,
    AVLinearPCMIsFloatKey: false,
    AVLinearPCMIsBigEndianKey: false,
    AVLinearPCMIsNonInterleaved: false,
])
reader.add(readerOut)
let audioIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
    AVFormatIDKey: kAudioFormatMPEG4AAC,
    AVSampleRateKey: 48000,
    AVNumberOfChannelsKey: 2,
    AVEncoderBitRateKey: 320_000,
])
audioIn.expectsMediaDataInRealTime = false
writer.add(audioIn)

guard writer.startWriting() else { print("writer: \(String(describing: writer.error))"); exit(1) }
writer.startSession(atSourceTime: .zero)
reader.startReading()

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let group = DispatchGroup()
group.enter()
var index = 0
videoIn.requestMediaDataWhenReady(on: DispatchQueue(label: "video")) {
    while videoIn.isReadyForMoreMediaData {
        if index >= count {
            videoIn.markAsFinished()
            group.leave()
            return
        }
        autoreleasepool {
            guard let image = loadImage(index), let pool = adaptor.pixelBufferPool else { print("frame \(index) failed"); exit(1) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            let pb = buffer!
            CVPixelBufferLockBaseAddress(pb, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            CVPixelBufferUnlockBaseAddress(pb, [])
            if !adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps)) {
                print("append failed at \(index): \(String(describing: writer.error))"); exit(1)
            }
            index += 1
            if index % 300 == 0 { print("  video \(index)/\(count)") }
        }
    }
}
group.enter()
audioIn.requestMediaDataWhenReady(on: DispatchQueue(label: "audio")) {
    while audioIn.isReadyForMoreMediaData {
        if let sample = readerOut.copyNextSampleBuffer() {
            audioIn.append(sample)
        } else {
            audioIn.markAsFinished()
            group.leave()
            return
        }
    }
}
group.wait()
writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: fps))
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
print(writer.status == .completed ? "written: \(outURL.path)" : "failed: \(String(describing: writer.error))")
