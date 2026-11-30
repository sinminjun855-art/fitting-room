import SwiftUI

struct TryOnView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()
  @AppStorage("decartServer") private var wearServer = "https://192.168.0.102:5173"
  @State private var wearing = false
  @State private var note: String?
  @State private var controlsOpen = false

  private var fit: FitResult? {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return nil }
    return FitCalculator.fit(body: store.body, category: garment.category, size: size)
  }

  var body: some View {
    ZStack {
      BodyARView(session: session).ignoresSafeArea()
      if session.guideEditing || session.guideLocked {
        JointGuideOverlay(session: session)
      }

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

        VStack(spacing: 10) {
          if controlsOpen {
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
            Button(session.guideEditing ? "점 다시 제안" : "점 맞추기") { session.beginGuideEdit() }
              .buttonStyle(.bordered)
            Button("이 위치로 고정") { note = session.lockGuides() }
              .buttonStyle(.borderedProminent)
              .disabled(!session.guideEditing)
          }
          HStack {
            Button(wearing ? "입히는 중…" : "사이즈대로 입히기") { Task { await wearWithIkawn() } }
              .buttonStyle(.borderedProminent)
              .disabled(wearing || !session.guideLocked)
            Button("옷 위치 확인") { confirmPlacement() }
              .buttonStyle(.bordered)
            Button("치수만 다시 적용") { applySelection(replaceImage: false) }
              .buttonStyle(.bordered)
          }

          Text(session.photoPlaying
            ? "받은 사진 속 사람이 모션만큼 움직입니다. 촬영 때 맞춘 어깨와 발에서 출발합니다."
            : "점을 맞춘 뒤 고정하세요. 그 사진이 그대로 움직입니다. 고정 전에는 호출하지 않습니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
          if let note {
            Text(note).font(.caption2).foregroundStyle(.secondary)
          }
          if let detail = session.placeDetail, detail != note {
            Text(detail).font(.caption2).foregroundStyle(.secondary)
          }
          }
          HStack {
            Button {
              controlsOpen.toggle()
            } label: {
              Label(controlsOpen ? "설정 닫기" : "설정", systemImage: controlsOpen ? "chevron.down" : "chevron.up")
            }
            .buttonStyle(.bordered)
            if !controlsOpen {
              Button(session.guideEditing ? "다시" : "점 맞추기") { session.beginGuideEdit() }
                .buttonStyle(.bordered)
              Button("고정") { note = session.lockGuides() }
                .buttonStyle(.borderedProminent)
                .disabled(!session.guideEditing)
              Button(wearing ? "입히는 중" : "입히기") { Task { await wearWithIkawn() } }
                .buttonStyle(.borderedProminent)
                .disabled(wearing || !session.guideLocked)
            }
          }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
      }
    }
    .navigationTitle("입어보기")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: session.guideEditing) { editing in
      if editing { controlsOpen = false }
    }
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
    guard session.guideLocked else {
      session.beginGuideEdit()
      note = "먼저 점을 몸에 맞추고 고정하세요."
      return
    }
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
    let placed = session.applyWornFrame(
      image: shot.image,
      map: shot.map,
      category: garment.category,
      widthScale: result.widthScale,
      lengthScale: length
    )
    note = placed
      ? "고정한 점 위에 지금 장면을 옷 구간으로 붙였습니다. API는 쓰지 않습니다."
      : (session.placeDetail ?? "점을 화면에 둔 뒤 다시 눌러 주세요.")
  }

  private func opaqueJPEG(_ image: UIImage) -> Data? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
    let flat = renderer.image { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(origin: .zero, size: image.size))
      image.draw(in: CGRect(origin: .zero, size: image.size))
    }
    return flat.jpegData(compressionQuality: 0.85)
  }

  private func wearWithIkawn() async {
    guard let garment = store.selectedGarment, let size = store.selectedSize else { return }
    guard let garmentImage = store.frontImage(for: garment),
          let garmentJPEG = opaqueJPEG(garmentImage)
    else {
      note = "옷 사진이 없습니다."
      return
    }
    guard session.guideLocked else {
      session.beginGuideEdit()
      note = "점을 고정하기 전에는 보내지 않습니다. 어깨와 발을 맞춘 뒤 고정하세요."
      return
    }
    let summary = FitCalculator.fitSummary(body: store.body, category: garment.category, size: size)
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
        ? "\(summary). 받은 사진이 화면을 덮고, 고른 부위만 바뀐 채 모션을 따라 움직입니다."
        : "\(summary). \(session.placeDetail ?? "사진은 받았고, 점이 보이면 이어서 붙입니다.")"
    } catch {
      note = error.localizedDescription
    }
    wearing = false
  }
}
