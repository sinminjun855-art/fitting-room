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
            Button("옷 위치 확인") { confirmPlacement() }
              .buttonStyle(.bordered)
            Button("치수만 다시 적용") { applySelection(replaceImage: false) }
              .buttonStyle(.bordered)
          }

          Text("얼굴·손·맨살은 실시간 카메라입니다. Decart 영상은 옷이 덮는 구간만 유지하고, 관절이 거울이나 바닥으로 튀면 그 프레임은 버립니다.")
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
      applySelection(replaceImage: false)
      Task {
        let status = await DecartWearClient.keyStatus(serverBase: decartServer)
        if note == nil { note = status }
      }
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

  private func confirmPlacement() {
    guard let garment = store.selectedGarment, let size = store.selectedSize else {
      note = "옷과 사이즈를 먼저 고르세요."
      return
    }
    guard let shot = session.capturePlacementFrame() else {
      note = "전신이 보이게 선 뒤 다시 눌러 주세요."
      return
    }
    let result = FitCalculator.fit(body: store.body, category: garment.category, size: size)
    let length = FitCalculator.lengthWearScale(body: store.body, category: garment.category, size: size)
    session.applyWornFrame(
      image: shot.image,
      map: shot.map,
      category: garment.category,
      widthScale: result.widthScale,
      lengthScale: length
    )
    note = "옷이 덮는 구간만 방금 장면으로 고정했습니다. 얼굴과 나머지 몸은 카메라 그대로입니다. API 키 없이 위치를 확인하는 단계입니다."
  }

  private func wearWithDecart() async {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return }
    guard let garmentImage = store.frontImage(for: garment),
          let garmentJPEG = garmentImage.jpegData(compressionQuality: 0.85)
    else {
      note = "옷 사진이 없습니다."
      return
    }
    wearing = true
    note = "1초 동안 가만히 서 주세요. 사람 영상을 찍는 중입니다."
    guard let clip = await session.captureWearClip() else {
      note = "전신이 보이게 선 뒤 다시 눌러 주세요. 관절을 읽지 못했습니다."
      wearing = false
      return
    }
    note = "Lucy VTON에 사람 영상과 옷 사진을 보내는 중입니다. 키가 없으면 여기서 멈춥니다."
    do {
      let worn = try await DecartWearClient.wear(
        serverBase: decartServer,
        personVideo: clip.video,
        garmentJPEG: garmentJPEG,
        category: garment.category,
        fitNote: FitCalculator.decartFitNote(body: store.body, category: garment.category, size: size)
      )
      let result = FitCalculator.fit(body: store.body, category: garment.category, size: size)
      let length = FitCalculator.lengthWearScale(body: store.body, category: garment.category, size: size)
      session.applyWornFrame(
        image: worn,
        map: clip.map,
        category: garment.category,
        widthScale: result.widthScale,
        lengthScale: length
      )
      note = "입은 영상을 붙였습니다. 가만히 있으면 그 장면이 유지되고, 움직이면 그 움직임만 이어집니다."
    } catch {
      note = error.localizedDescription
    }
    wearing = false
  }
}
