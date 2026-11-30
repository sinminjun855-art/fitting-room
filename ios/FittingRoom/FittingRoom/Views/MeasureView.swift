import SwiftUI

struct MeasureView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()
  @State private var estimate: BodyMeasurement.Estimate?
  @State private var note: String?

  var body: some View {
    ZStack {
      BodyARView(session: session).ignoresSafeArea()
      VStack {
        Text(estimate?.guide ?? "전신이 나오게 서면 어깨·팔·다리를 추정합니다. 둘레는 추정하지 않습니다.")
          .padding()
          .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
          .padding()
        Spacer()
        VStack(spacing: 10) {
          if let estimate {
            Text("어깨 \(fmt(estimate.shoulderCm)) · 팔 \(fmt(estimate.armLengthCm)) · 다리 \(fmt(estimate.inseamCm))")
              .font(.subheadline.monospaced())
          }
          HStack {
            Button("지금 추정") { captureEstimate() }
              .buttonStyle(.borderedProminent)
            Button("추정 저장") { saveEstimate() }
              .buttonStyle(.bordered)
              .disabled(estimate?.shoulderCm == nil)
          }
          if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
      }
    }
    .navigationTitle("길이 추정")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { session.start(); session.showSkeleton = true }
    .onDisappear { session.stop() }
  }

  private func fmt(_ value: Int?) -> String {
    value.map { "\($0)cm" } ?? "-"
  }

  private func captureEstimate() {
    guard let height = store.body.height.manualCm else {
      note = "키가 없습니다."
      return
    }
    guard let joints = session.latestJoints else {
      note = "몸이 아직 안 잡혔습니다."
      return
    }
    estimate = BodyMeasurement.estimate(joints: joints, heightCm: height)
    note = estimate?.confidence == nil ? "다시 서 주세요." : "추정 \(estimate?.confidence?.rawValue ?? "")"
  }

  private func saveEstimate() {
    guard let estimate, let shoulder = estimate.shoulderCm else { return }
    var body = store.body
    if body.shoulder.manualCm == nil {
      body.shoulder.estimatedCm = shoulder
      body.shoulder.confidence = estimate.confidence
    }
    if body.armLength.manualCm == nil, let arm = estimate.armLengthCm {
      body.armLength.estimatedCm = arm
      body.armLength.confidence = estimate.confidence
    }
    if body.inseam.manualCm == nil, let inseam = estimate.inseamCm {
      body.inseam.estimatedCm = inseam
      body.inseam.confidence = estimate.confidence
    }
    store.saveBody(body)
    note = "직접 입력이 없는 항목만 추정으로 저장했습니다."
  }
}
