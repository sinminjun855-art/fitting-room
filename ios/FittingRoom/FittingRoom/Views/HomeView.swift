import SwiftUI

struct HomeView: View {
  @EnvironmentObject private var store: AppDataStore

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text("피팅룸")
            .font(.system(.largeTitle, design: .rounded).weight(.bold))
          Text("치수를 등록하고, ARKit으로 사이즈 맞는 입체 피팅을 봅니다.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        Section("준비") {
          NavigationLink {
            BodyProfileView()
          } label: {
            Label("내 신체 정보", systemImage: "person.crop.circle")
          }
          NavigationLink {
            MeasureView()
          } label: {
            Label("길이 추정", systemImage: "ruler")
          }
          .disabled(store.body.height.manualCm == nil)
          NavigationLink {
            GarmentListView()
          } label: {
            Label("옷 등록", systemImage: "tshirt")
          }
        }

        Section("피팅") {
          NavigationLink {
            TryOnView()
          } label: {
            Label("입어보기", systemImage: "camera.viewfinder")
          }
          .disabled(store.body.height.manualCm == nil || store.garments.isEmpty)
        }

        if store.body.height.manualCm == nil {
          Text("키를 먼저 저장해야 추정·입어보기를 쓸 수 있습니다.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else if store.garments.isEmpty {
          Text("옷을 한 벌 등록하면 입어보기로 들어갑니다.")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .navigationTitle("홈")
    }
  }
}
