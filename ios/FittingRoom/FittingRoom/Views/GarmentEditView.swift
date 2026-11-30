import PhotosUI
import SwiftUI
import UIKit
import Vision

struct GarmentEditView: View {
  @EnvironmentObject private var store: AppDataStore
  @Environment(\.dismiss) private var dismiss

  let existing: GarmentRecord?

  @State private var name: String = ""
  @State private var category: GarmentCategory = .top
  @State private var pickerItem: PhotosPickerItem?
  @State private var frontImage: UIImage?
  @State private var message: String?

  var body: some View {
    Form {
      Section("기본") {
        TextField("옷 이름", text: $name)
        Picker("카테고리", selection: $category) {
          ForEach(GarmentCategory.allCases) { item in
            Text(item.label).tag(item)
          }
        }
      }
      Section("전면 사진 (필수)") {
        PhotosPicker(selection: $pickerItem, matching: .images) {
          Label(frontImage == nil ? "사진 선택" : "사진 다시 선택", systemImage: "photo")
        }
        if let frontImage {
          Image(uiImage: frontImage)
            .resizable()
            .scaledToFit()
            .frame(maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
      }
      Section {
        Text("저장하면 옷이 아닌 배경은 지웁니다. 사이즈는 한국 호수 XS–XXL 프리셋으로 채웁니다.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      if let message {
        Text(message).foregroundStyle(.secondary)
      }
      Button("저장") { save() }
    }
    .navigationTitle(existing == nil ? "옷 등록" : "옷 수정")
    .onAppear {
      if let existing {
        name = existing.name
        category = existing.category
        frontImage = store.frontImage(for: existing)
      }
    }
    .onChange(of: pickerItem) { item in
      Task {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data)
        else { return }
        await MainActor.run { frontImage = image }
      }
    }
  }

  private func save() {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      message = "이름을 입력해 주세요."
      return
    }
    guard frontImage != nil || existing != nil else {
      message = "전면 사진이 필요합니다."
      return
    }
    let id = existing?.id ?? UUID().uuidString
    let now = ISO8601DateFormatter().string(from: Date())
    let record = GarmentRecord(
      id: id,
      name: trimmed,
      category: category,
      frontFileName: existing?.frontFileName ?? "front.jpg",
      sideFileName: existing?.sideFileName,
      backFileName: existing?.backFileName,
      sizes: KoreanSizePresets.buildAll(category: category),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now
    )
    let source = frontImage
    Task {
      let cut = await Task.detached(priority: .userInitiated) {
        source.flatMap { GarmentCutout.keepSubject($0) }
      }.value
      await MainActor.run {
        do {
          try store.upsertGarment(record, frontImage: cut ?? source)
          message = "옷만 남기고 저장했습니다."
          dismiss()
        } catch {
          message = "저장에 실패했습니다."
        }
      }
    }
  }
}

enum GarmentCutout {
  static func keepSubject(_ image: UIImage) -> UIImage {
    guard let cgImage = image.cgImage else { return image }
    guard #available(iOS 17.0, *) else { return image }
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: cgOrientation(image.imageOrientation), options: [:])
    do {
      try handler.perform([request])
      guard let result = request.results?.first else { return image }
      let buffer = try result.generateMaskedImage(
        ofInstances: result.allInstances,
        from: handler,
        croppedToInstancesExtent: false
      )
      let ciImage = CIImage(cvPixelBuffer: buffer)
      let context = CIContext()
      guard let masked = context.createCGImage(ciImage, from: ciImage.extent) else { return image }
      return UIImage(cgImage: masked, scale: image.scale, orientation: .up)
    } catch {
      return image
    }
  }

  private static func cgOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch orientation {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}
