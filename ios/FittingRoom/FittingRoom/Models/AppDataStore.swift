import Foundation
import UIKit

@MainActor
final class AppDataStore: ObservableObject {
  static let shared = AppDataStore()

  @Published var body: BodyProfile
  @Published var garments: [GarmentRecord]
  @Published var selectedGarmentId: String?
  @Published var selectedSizeId: String?

  private let fileManager = FileManager.default

  private var rootURL: URL {
    fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("FittingRoomData", isDirectory: true)
  }

  private var bodyURL: URL { rootURL.appendingPathComponent("body.json") }
  private var garmentsURL: URL { rootURL.appendingPathComponent("garments.json") }
  private var garmentsDir: URL { rootURL.appendingPathComponent("garments", isDirectory: true) }

  private init() {
    body = .empty()
    garments = []
    selectedGarmentId = nil
    selectedSizeId = nil
    let root = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("FittingRoomData", isDirectory: true)
    let gDir = root.appendingPathComponent("garments", isDirectory: true)
    try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    try? fileManager.createDirectory(at: gDir, withIntermediateDirectories: true)
    if let loaded = Self.load(BodyProfile.self, from: root.appendingPathComponent("body.json")) {
      body = loaded
    }
    if let loaded = Self.load([GarmentRecord].self, from: root.appendingPathComponent("garments.json")) {
      garments = loaded
    }
    selectedGarmentId = garments.first?.id
    selectedSizeId = garments.first?.sizes.first?.id
  }

  var selectedGarment: GarmentRecord? {
    garments.first { $0.id == selectedGarmentId }
  }

  var selectedSize: GarmentSize? {
    guard let garment = selectedGarment else { return nil }
    return garment.sizes.first { $0.id == selectedSizeId } ?? garment.sizes.first
  }

  func saveBody(_ profile: BodyProfile) {
    var next = profile
    next.updatedAt = ISO8601DateFormatter().string(from: Date())
    body = next
    Self.save(next, to: bodyURL)
  }

  func upsertGarment(_ record: GarmentRecord, frontImage: UIImage?, sideImage: UIImage? = nil, backImage: UIImage? = nil) throws {
    let dir = garmentsDir.appendingPathComponent(record.id, isDirectory: true)
    try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    var saved = record
    if let frontImage, let data = frontImage.jpegData(compressionQuality: 0.9) {
      let name = "front.jpg"
      try data.write(to: dir.appendingPathComponent(name), options: .atomic)
      saved.frontFileName = name
    }
    if let sideImage, let data = sideImage.jpegData(compressionQuality: 0.9) {
      let name = "side.jpg"
      try data.write(to: dir.appendingPathComponent(name), options: .atomic)
      saved.sideFileName = name
    }
    if let backImage, let data = backImage.jpegData(compressionQuality: 0.9) {
      let name = "back.jpg"
      try data.write(to: dir.appendingPathComponent(name), options: .atomic)
      saved.backFileName = name
    }
    saved.updatedAt = ISO8601DateFormatter().string(from: Date())
    if let index = garments.firstIndex(where: { $0.id == saved.id }) {
      garments[index] = saved
    } else {
      garments.insert(saved, at: 0)
    }
    selectedGarmentId = saved.id
    selectedSizeId = saved.sizes.first?.id
    Self.save(garments, to: garmentsURL)
  }

  func deleteGarment(id: String) {
    garments.removeAll { $0.id == id }
    let dir = garmentsDir.appendingPathComponent(id, isDirectory: true)
    try? fileManager.removeItem(at: dir)
    if selectedGarmentId == id {
      selectedGarmentId = garments.first?.id
      selectedSizeId = garments.first?.sizes.first?.id
    }
    Self.save(garments, to: garmentsURL)
  }

  func frontImage(for garment: GarmentRecord) -> UIImage? {
    let url = garmentsDir.appendingPathComponent(garment.id).appendingPathComponent(garment.frontFileName)
    guard let data = try? Data(contentsOf: url) else { return nil }
    return UIImage(data: data)
  }

  private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }

  private static func save<T: Encodable>(_ value: T, to url: URL) {
    guard let data = try? JSONEncoder().encode(value) else { return }
    try? data.write(to: url, options: .atomic)
  }
}
