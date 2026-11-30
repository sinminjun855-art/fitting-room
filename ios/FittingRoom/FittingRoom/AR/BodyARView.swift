import SwiftUI

struct BodyARView: UIViewRepresentable {
  @ObservedObject var session: BodySessionController

  func makeUIView(context: Context) -> UIView {
    session.arView
  }

  func updateUIView(_ uiView: UIView, context: Context) {}
}
