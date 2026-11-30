import SwiftUI

/// 프로토타입용 관절 손잡이. 화면을 기준으로 어깨·발을 몸에 직접 붙인다.
struct JointGuideOverlay: View {
  @ObservedObject var session: BodySessionController

  var body: some View {
    GeometryReader { geo in
      let points = session.guideEditing ? session.guideNorm : session.liveNorm
      ForEach(BodyJoint.guideOrder, id: \.self) { joint in
        if let point = points[joint] {
          handle(joint, at: CGPoint(x: point.x * geo.size.width, y: point.y * geo.size.height), in: geo.size)
        }
      }
    }
    .coordinateSpace(name: "guide")
    .ignoresSafeArea()
    .allowsHitTesting(session.guideEditing)
  }

  private func handle(_ joint: BodyJoint, at point: CGPoint, in size: CGSize) -> some View {
    let emphasized = joint == .leftShoulder || joint == .rightShoulder || joint == .leftFoot || joint == .rightFoot
    return ZStack {
      Circle()
        .fill(emphasized ? Color.orange : Color.green)
        .frame(width: emphasized ? 28 : 18, height: emphasized ? 28 : 18)
        .overlay(Circle().stroke(.white, lineWidth: 2))
      Text(joint.guideTitle)
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(.black.opacity(0.55), in: Capsule())
        .offset(y: -22)
    }
    .position(point)
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { value in
          session.dragGuide(joint, translation: value.translation, in: size)
        }
        .onEnded { _ in session.endGuideDrag() }
    )
  }
}
