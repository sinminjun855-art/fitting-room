import SwiftUI

struct TryOnView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()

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
                applySelection()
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
                      applySelection()
                    }
                    .buttonStyle(.bordered)
                    .tint(store.selectedSizeId == size.id ? .white : .secondary)
                  }
                }
              }
            }
          }

          HStack {
            Button("옷 사진으로 입히기") { applySelection() }
              .buttonStyle(.borderedProminent)
            Button(session.showSkeleton ? "뼈대 숨김" : "뼈대") {
              session.showSkeleton.toggle()
            }
            .buttonStyle(.bordered)
          }

          Text("폰을 세워 두고 후면 카메라 앞에 서세요. 사이즈를 바꾸면 너비 배율이 달라집니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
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
      applySelection()
    }
    .onDisappear { session.stop() }
  }

  private func applySelection() {
    guard let garment = store.selectedGarment else { return }
    let image = store.frontImage(for: garment)
    let widthScale = fit?.widthScale ?? 1
    session.applyGarment(
      image: image,
      category: garment.category,
      widthScale: widthScale
    )
  }
}
