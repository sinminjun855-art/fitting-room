import Foundation
import UIKit

enum DecartWearClient {
  struct WearError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 90
    return URLSession(configuration: config, delegate: TrustingDelegate(), delegateQueue: nil)
  }()

  static func wear(
    serverBase: String,
    personJPEG: Data,
    garmentJPEG: Data,
    category: GarmentCategory
  ) async throws -> UIImage {
    let base = serverBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: base + "/api/decart/wear") else {
      throw WearError(message: "서버 주소가 올바르지 않습니다.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let body: [String: String] = [
      "personBase64": personJPEG.base64EncodedString(),
      "garmentBase64": garmentJPEG.base64EncodedString(),
      "category": category.rawValue,
    ]
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let (data, response) = try await session.data(for: request)
    if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
      let text = String(data: data, encoding: .utf8) ?? "Decart 오류"
      throw WearError(message: text)
    }
    guard let image = UIImage(data: data) else {
      throw WearError(message: "Decart 결과 이미지를 읽지 못했습니다.")
    }
    return image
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
