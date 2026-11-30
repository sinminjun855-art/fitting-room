import SwiftUI

struct BodyProfileView: View {
  @EnvironmentObject private var store: AppDataStore
  @State private var draft: BodyProfile
  @State private var message: String?

  init() {
    _draft = State(initialValue: AppDataStore.shared.body)
  }

  var body: some View {
    Form {
      Section("필수") {
        intField("키 (cm)", value: $draft.height.manualCm, range: 120...220)
      }
      Section("선택 · 직접 입력") {
        intField("어깨너비", value: $draft.shoulder.manualCm, range: 30...60)
        intField("가슴둘레", value: $draft.chest.manualCm, range: 60...150)
        intField("허리둘레", value: $draft.waist.manualCm, range: 50...140)
        intField("엉덩이둘레", value: $draft.hip.manualCm, range: 60...160)
        intField("팔 길이", value: $draft.armLength.manualCm, range: 40...90)
        intField("다리 안쪽", value: $draft.inseam.manualCm, range: 50...100)
      }
      Section("추정값 (참고)") {
        LabeledContent("어깨") { Text(display(draft.shoulder)) }
        LabeledContent("팔") { Text(display(draft.armLength)) }
        LabeledContent("다리 안쪽") { Text(display(draft.inseam)) }
      }
      if let message {
        Text(message).foregroundStyle(.secondary)
      }
      Button("저장") { save() }
    }
    .navigationTitle("내 신체 정보")
    .onAppear { draft = store.body }
  }

  private func display(_ measure: StoredMeasure) -> String {
    if let manual = measure.manualCm { return "\(manual) cm (직접)" }
    if let estimated = measure.estimatedCm { return "\(estimated) cm (추정)" }
    return "없음"
  }

  private func intField(_ title: String, value: Binding<Int?>, range: ClosedRange<Int>) -> some View {
    HStack {
      Text(title)
      Spacer()
      TextField(
        "선택",
        text: Binding(
          get: { value.wrappedValue.map(String.init) ?? "" },
          set: { text in
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
              value.wrappedValue = nil
              return
            }
            guard let number = Int(trimmed), range.contains(number) else { return }
            value.wrappedValue = number
          }
        )
      )
      .keyboardType(.numberPad)
      .multilineTextAlignment(.trailing)
      .frame(maxWidth: 100)
    }
  }

  private func save() {
    guard let height = draft.height.manualCm, (120...220).contains(height) else {
      message = "키는 120–220cm 정수로 입력해 주세요."
      return
    }
    draft.height.estimatedCm = nil
    draft.height.confidence = nil
    store.saveBody(draft)
    message = "저장했습니다."
  }
}
