import AVFoundation
import CoreVideo
import Foundation
import UIKit

enum DecartWearClient {
  struct WearError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 180
    config.timeoutIntervalForResource = 180
    return URLSession(configuration: config, delegate: TrustingDelegate(), delegateQueue: nil)
  }()

  static func keyStatus(serverBase: String) async -> String {
    let base = serverBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: base + "/api/decart/status") else {
      return "서버 주소가 올바르지 않습니다."
    }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.timeoutInterval = 8
    do {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse, http.statusCode < 400,
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
      else {
        return "Decart 서버에 연결하지 못했습니다. PC에서 npm run dev가 켜져 있는지 확인하세요."
      }
      if object["configured"] as? Bool == true {
        return "Decart 키가 연결되어 있습니다. 입히기를 실행할 수 있습니다."
      }
      return object["message"] as? String ?? "DECART_API_KEY가 없습니다."
    } catch {
      return "Decart 서버에 연결하지 못했습니다. PC와 폰이 같은 Wi-Fi인지, npm run dev가 켜져 있는지 확인하세요."
    }
  }

  /// 서버는 Lucy VTON에 사람 영상(data)과 옷 사진(reference_image)을 보내고, 입은 영상에서 한 프레임을 돌려준다.
  static func wear(
    serverBase: String,
    personVideo: Data,
    garmentJPEG: Data,
    category: GarmentCategory,
    fitNote: String
  ) async throws -> UIImage {
    let base = serverBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: base + "/api/decart/wear") else {
      throw WearError(message: "서버 주소가 올바르지 않습니다.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 180
    let body: [String: String] = [
      "personVideoBase64": personVideo.base64EncodedString(),
      "garmentBase64": garmentJPEG.base64EncodedString(),
      "category": category.rawValue,
      "fitNote": fitNote,
    ]
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let (data, response) = try await session.data(for: request)
    if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
      throw WearError(message: errorMessage(from: data))
    }
    let type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
    if type.contains("video") || data.starts(with: Data([0x00, 0x00, 0x00])) {
      return try await frame(from: data)
    }
    if let image = UIImage(data: data) {
      return image
    }
    return try await frame(from: data)
  }

  private static func errorMessage(from data: Data) -> String {
    if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let error = object["error"] as? String {
      return error
    }
    return String(data: data, encoding: .utf8) ?? "Decart 오류"
  }

  private static func frame(from video: Data) async throws -> UIImage {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("worn-\(UUID().uuidString).mp4")
    try video.write(to: url)
    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 30)
    let duration = try await asset.load(.duration)
    let seconds = min(0.4, max(0, duration.seconds * 0.5))
    let time = CMTime(seconds: seconds, preferredTimescale: 30)
    let result = try await generator.image(at: time)
    try? FileManager.default.removeItem(at: url)
    return UIImage(cgImage: result.image)
  }
}

@MainActor
enum PersonClipEncoder {
  static func mp4(from images: [UIImage]) async throws -> Data {
    let width = 1280
    let height = 720
    let fps: Int32 = 8
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("person-\(UUID().uuidString).mp4")
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ]
    )
    guard writer.canAdd(input) else {
      throw DecartWearClient.WearError(message: "사람 영상을 만들지 못했습니다.")
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw writer.error ?? DecartWearClient.WearError(message: "사람 영상을 시작하지 못했습니다.")
    }
    writer.startSession(atSourceTime: .zero)
    for (index, image) in images.enumerated() {
      var spins = 0
      while !input.isReadyForMoreMediaData && spins < 40 {
        try await Task.sleep(nanoseconds: 15_000_000)
        spins += 1
      }
      guard let buffer = pixelBuffer(from: image, width: width, height: height) else { continue }
      let time = CMTime(value: CMTimeValue(index), timescale: fps)
      if !adaptor.append(buffer, withPresentationTime: time) {
        throw writer.error ?? DecartWearClient.WearError(message: "사람 영상 프레임을 쓰지 못했습니다.")
      }
    }
    input.markAsFinished()
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      writer.finishWriting { continuation.resume() }
    }
    guard writer.status == .completed else {
      throw writer.error ?? DecartWearClient.WearError(message: "사람 영상을 끝내지 못했습니다.")
    }
    let data = try Data(contentsOf: url)
    try? FileManager.default.removeItem(at: url)
    return data
  }

  private static func pixelBuffer(from image: UIImage, width: Int, height: Int) -> CVPixelBuffer? {
    guard let cgImage = image.cgImage else { return nil }
    var buffer: CVPixelBuffer?
    let attrs = [
      kCVPixelBufferCGImageCompatibilityKey: true,
      kCVPixelBufferCGBitmapContextCompatibilityKey: true,
    ] as CFDictionary
    let created = CVPixelBufferCreate(
      kCFAllocatorDefault,
      width,
      height,
      kCVPixelFormatType_32BGRA,
      attrs,
      &buffer
    )
    guard created == kCVReturnSuccess, let buffer else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let context = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer),
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return nil }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}

private final class TrustingDelegate: NSObject, URLSessionDelegate {
  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    if let trust = challenge.protectionSpace.serverTrust {
      completionHandler(.useCredential, URLCredential(trust: trust))
      return
    }
    completionHandler(.performDefaultHandling, nil)
  }
}
