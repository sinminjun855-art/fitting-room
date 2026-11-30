import SwiftUI

struct TryOnView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()
  @AppStorage("decartServer") private var wearServer = "https://192.168.0.102:5173"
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

          TextField("착용 서버", text: $wearServer)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.caption)
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))

          HStack {
            Button(wearing ? "입히는 중…" : "사이즈대로 입히기") { Task { await wearWithIkawn() } }
              .buttonStyle(.borderedProminent)
              .disabled(wearing)
            Button("옷 위치 확인") { confirmPlacement() }
              .buttonStyle(.bordered)
            Button("치수만 다시 적용") { applySelection(replaceImage: false) }
              .buttonStyle(.bordered)
          }

          Text("폰 후면이 거울을 보게 두세요. 거울에 비친 정면을 사용자로 따라갑니다. 얼굴·손·맨살은 실시간 카메라이고, 옷 구간만 고정됩니다.")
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
        let status = await IkawnWearClient.keyStatus(serverBase: wearServer)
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

  private func wearWithIkawn() async {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return }
    guard let garmentImage = store.frontImage(for: garment),
          let garmentJPEG = garmentImage.jpegData(compressionQuality: 0.85)
    else {
      note = "옷 사진이 없습니다."
      return
    }
    let summary = FitCalculator.fitSummary(body: store.body, category: garment.category, size: size)
    guard session.framingNote.hasPrefix("정면 전신") else {
      note = session.framingNote + " 정면이 아니면 한 장도 보내지 않습니다."
      return
    }
    wearing = true
    note = "\(summary). 정면 한 장만 보냅니다."
    guard let shot = session.capturePlacementFrame(),
          let personJPEG = shot.image.jpegData(compressionQuality: 0.85)
    else {
      note = "전신이 보이게 선 뒤 다시 눌러 주세요. 관절을 읽지 못했습니다."
      wearing = false
      return
    }
    note = "\(summary). iKawn에 이 결론만 보내는 중입니다."
    do {
      let worn = try await IkawnWearClient.wear(
        serverBase: wearServer,
        personJPEG: personJPEG,
        garmentJPEG: garmentJPEG,
        prompt: FitCalculator.ikawnInstruction(body: store.body, category: garment.category, size: size)
      )
      let result = FitCalculator.fit(body: store.body, category: garment.category, size: size)
      let length = FitCalculator.lengthWearScale(body: store.body, category: garment.category, size: size)
      let placed = session.applyWornFrame(
        image: worn,
        map: shot.map,
        category: garment.category,
        widthScale: result.widthScale,
        lengthScale: length
      )
      note = placed
        ? "\(summary). 입은 사진의 옷 구간을 몸에 붙였습니다. 얼굴·손·맨살은 실시간 카메라입니다."
        : "\(summary). 사진은 받았지만 아직 몸에 붙지 않았습니다. 전신이 나오게 선 상태를 유지해 주세요."
    } catch {
      note = error.localizedDescription
    }
    wearing = false
  }
}
