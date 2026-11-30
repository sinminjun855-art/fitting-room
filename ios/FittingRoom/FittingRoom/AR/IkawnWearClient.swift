import Foundation
import UIKit

enum IkawnWearClient {
  struct WearError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 150
    config.timeoutIntervalForResource = 150
    return URLSession(configuration: config, delegate: TrustingDelegate(), delegateQueue: nil)
  }()

  static func keyStatus(serverBase: String) async -> String {
    let base = trimmedBase(serverBase)
    guard let url = URL(string: base + "/api/ikawn/status") else {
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
        return "착용 서버에 연결하지 못했습니다. PC에서 npm run dev가 켜져 있는지 확인하세요."
      }
      if object["configured"] as? Bool == true {
        return "iKawn 키가 연결되어 있습니다. 사이즈대로 입히기를 실행할 수 있습니다."
      }
      return object["message"] as? String ?? "IKAWN_API_KEY가 없습니다."
    } catch {
      return "착용 서버에 연결하지 못했습니다. PC와 폰이 같은 Wi-Fi인지, npm run dev가 켜져 있는지 확인하세요."
    }
  }

  /// 서버가 iKawn에 서 있는 사진, 옷 사진, 품·기장 문장을 보내고 JPEG 한 장을 받는다.
  static func wear(
    serverBase: String,
    personJPEG: Data,
    garmentJPEG: Data,
    prompt: String
  ) async throws -> UIImage {
    let base = trimmedBase(serverBase)
    guard let url = URL(string: base + "/api/ikawn/wear") else {
      throw WearError(message: "서버 주소가 올바르지 않습니다.")
    }
    guard let person = jpegUnderLimit(personJPEG), let garment = jpegUnderLimit(garmentJPEG) else {
      throw WearError(message: "사진을 1.4MB 이하로 줄이지 못했습니다.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 150
    let body: [String: String] = [
      "personJpegBase64": person.base64EncodedString(),
      "garmentJpegBase64": garment.base64EncodedString(),
      "prompt": prompt,
    ]
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (data, response) = try await session.data(for: request)
    if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
      throw WearError(message: errorMessage(from: data))
    }
    guard let image = UIImage(data: data) else {
      throw WearError(message: "입은 사진을 읽지 못했습니다.")
    }
    return image
  }

  private static func trimmedBase(_ serverBase: String) -> String {
    serverBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
  }

  private static func jpegUnderLimit(_ data: Data) -> Data? {
    let limit = 1_400_000
    guard var image = UIImage(data: data) else { return nil }
    var quality: CGFloat = 0.85
    for _ in 0..<8 {
      if let encoded = image.jpegData(compressionQuality: quality), encoded.count <= limit {
        return encoded
      }
      if quality > 0.45 {
        quality -= 0.15
        continue
      }
      let next = CGSize(width: image.size.width * 0.72, height: image.size.height * 0.72)
      let renderer = UIGraphicsImageRenderer(size: next)
      image = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: next))
      }
      quality = 0.8
    }
    return image.jpegData(compressionQuality: 0.45)
  }

  private static func errorMessage(from data: Data) -> String {
    if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let error = object["error"] as? String {
      return error
    }
    return String(data: data, encoding: .utf8) ?? "iKawn 오류"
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
