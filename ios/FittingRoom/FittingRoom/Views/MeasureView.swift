import SwiftUI

struct MeasureView: View {
  @EnvironmentObject private var store: AppDataStore
  @StateObject private var session = BodySessionController()
  @State private var estimate: BodyMeasurement.Estimate?
  @State private var note: String?

  var body: some View {
    ZStack {
      BodyARView(session: session).ignoresSafeArea()
      if session.guideEditing || session.guideLocked {
        JointGuideOverlay(session: session)
      }
      VStack {
        Text(session.framingNote)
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
            Button(session.guideEditing ? "점 다시 제안" : "점 맞추기") { session.beginGuideEdit() }
              .buttonStyle(.bordered)
            Button("이 위치로 고정") { note = session.lockGuides() }
              .buttonStyle(.borderedProminent)
              .disabled(!session.guideEditing)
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
    if session.guideLocked {
      let guides = session.liveNorm.isEmpty ? session.guideNorm : session.liveNorm
      estimate = BodyMeasurement.estimate(guides: guides, heightCm: height, viewport: session.arView.bounds.size)
    } else if let joints = session.latestJoints {
      estimate = BodyMeasurement.estimate(joints: joints, heightCm: height)
    } else {
      note = "점이 없습니다. 점 맞추기로 어깨와 발을 지정해 주세요."
      return
    }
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
