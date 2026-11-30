import SwiftUI

struct TryOnView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()
  @AppStorage("decartServer") private var decartServer = "https://192.168.0.102:5173"
  @State private var wearing = false
  @State private var note: String?

  private var fit: FitResult? {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return nil }
    return FitCalculator.fit(body: store.body, category: garment.category, size: size)
  }

  var body: some View {
    ZStack {
      BodyARView(session: session).ignoresSafeArea()

      VStack {
        HStack {
          Label(
            session.bodyDetected ? "바디 추적 중" : "전신이 나오게 서 주세요",
            systemImage: session.bodyDetected ? "figure.stand" : "person.slash"
          )
          .font(.subheadline.weight(.semibold))
          .padding(8)
          .background(.ultraThinMaterial, in: Capsule())
          Spacer()
          Text(String(format: "%.0f fps", session.fps))
            .font(.caption.monospaced())
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .padding()

        if let garment = store.selectedGarment, let size = store.selectedSize, let fit {
          Text("\(garment.name) · \(size.label) · 너비 ×\(String(format: "%.2f", fit.widthScale))")
            .font(.footnote)
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
        }

        Spacer()

        VStack(spacing: 12) {
          if !store.garments.isEmpty {
            Picker("옷", selection: Binding(
              get: { store.selectedGarmentId ?? "" },
                set: { id in
                  store.selectedGarmentId = id
                  store.selectedSizeId = store.garments.first(where: { $0.id == id })?.sizes.first?.id
                  applySelection(replaceImage: true)
                }
            )) {
              ForEach(store.garments) { item in
                Text(item.name).tag(item.id)
              }
            }
            .pickerStyle(.menu)

            if let garment = store.selectedGarment {
              ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                  ForEach(garment.sizes) { size in
                    Button(size.label) {
                      store.selectedSizeId = size.id
                      applySelection(replaceImage: false)
                    }
                    .buttonStyle(.bordered)
                    .tint(store.selectedSizeId == size.id ? .white : .secondary)
                  }
                }
              }
            }
          }

          TextField("Decart 서버", text: $decartServer)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.caption)
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))

          HStack {
            Button(wearing ? "입히는 중…" : "Decart로 입히기") { Task { await wearWithDecart() } }
              .buttonStyle(.borderedProminent)
              .disabled(wearing)
            Button("치수만 다시 적용") { applySelection(replaceImage: false) }
              .buttonStyle(.bordered)
          }

          Text("ARKit은 움직임만 읽습니다. Decart가 만든 입은 장면을 뼈 위에 붙이고, 사이즈 비율로 폭·기장을 바꿉니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
          if let note {
            Text(note).font(.caption2).foregroundStyle(.secondary)
          }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
      }
    }
    .navigationTitle("입어보기")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      session.start()
      applySelection(replaceImage: true)
    }
    .onDisappear { session.stop() }
  }

  private func applySelection(replaceImage: Bool) {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return }
    let result = FitCalculator.fit(body: store.body, category: garment.category, size: size)
    let length = FitCalculator.lengthWearScale(body: store.body, category: garment.category, size: size)
    if replaceImage {
      session.applyGarment(
        image: store.frontImage(for: garment),
        category: garment.category,
        widthScale: result.widthScale,
        lengthScale: length
      )
    } else {
      session.updateFit(category: garment.category, widthScale: result.widthScale, lengthScale: length)
    }
  }

  private func wearWithDecart() async {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return }
    guard let garmentImage = store.frontImage(for: garment),
          let garmentJPEG = garmentImage.jpegData(compressionQuality: 0.85)
    else {
      note = "옷 사진이 없습니다."
      return
    }
    guard let personJPEG = session.capturePersonJPEG() else {
      note = "카메라 프레임을 못 읽었습니다. 전신이 보이게 서 주세요."
      return
    }
    wearing = true
    note = "가만히 서 주세요. Decart가 입은 장면을 만드는 중입니다."
    do {
      let worn = try await DecartWearClient.wear(
        serverBase: decartServer,
        personJPEG: personJPEG,
        garmentJPEG: garmentJPEG,
        category: garment.category
      )
      let result = FitCalculator.fit(body: store.body, category: garment.category, size: size)
      let length = FitCalculator.lengthWearScale(body: store.body, category: garment.category, size: size)
      session.applyGarment(
        image: worn,
        category: garment.category,
        widthScale: result.widthScale,
        lengthScale: length
      )
      note = "입은 장면을 뼈에 붙였습니다. 움직이면 메시가 따라가고, 사이즈는 폭·기장 비율로 반영됩니다."
    } catch {
      note = error.localizedDescription
    }
    wearing = false
  }
}
