import PhotosUI
import SwiftUI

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
        Text("사이즈는 한국 호수 XS–XXL 프리셋으로 자동 채웁니다. 브랜드 세부 cm OCR은 쓰지 않습니다.")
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
    do {
      try store.upsertGarment(record, frontImage: frontImage)
      message = "저장했습니다."
      dismiss()
    } catch {
      message = "저장에 실패했습니다."
    }
  }
}
