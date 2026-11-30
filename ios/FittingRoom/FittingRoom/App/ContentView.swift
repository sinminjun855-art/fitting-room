import SwiftUI

struct ContentView: View {
  @StateObject private var session = BodySessionController()

  var body: some View {
    ZStack {
      BodyARView(session: session)
        .ignoresSafeArea()

      VStack {
        HStack {
          Label(session.bodyDetected ? "바디 추적 중" : "전신이 나오게 서 주세요", systemImage: session.bodyDetected ? "figure.stand" : "person.slash")
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
          Spacer()
          Text(String(format: "%.0f fps", session.fps))
            .font(.system(.caption, design: .monospaced))
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .padding()

        Spacer()

        VStack(spacing: 12) {
          Text("아이폰 · ARKit Body Tracking")
            .font(.system(.headline, design: .rounded))
          Text("폰을 세워 두고 후면 카메라 앞에 서세요. 관절은 기기에서 60fps로 읽습니다.")
            .font(.system(.footnote, design: .rounded))
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)

          HStack(spacing: 12) {
            Button("움직임 테스트 고정") {
              session.captureBootstrapTexture()
            }
            .buttonStyle(PrimaryButtonStyle())

            Button(session.showSkeleton ? "뼈대 숨김" : "뼈대 표시") {
              session.showSkeleton.toggle()
            }
            .buttonStyle(SecondaryButtonStyle())
          }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
      }
    }
    .onAppear { session.start() }
    .onDisappear { session.stop() }
    .alert("이 기기에서는 Body Tracking을 쓸 수 없습니다", isPresented: $session.unsupported) {
      Button("확인", role: .cancel) {}
    } message: {
      Text("A12 이상 아이폰과 iOS 13+가 필요합니다. iPhone 16 Pro는 지원됩니다.")
    }
  }
}

private struct PrimaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(.subheadline, design: .rounded).weight(.semibold))
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(Color.white.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .foregroundStyle(.black)
  }
}

private struct SecondaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(.subheadline, design: .rounded).weight(.semibold))
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}
