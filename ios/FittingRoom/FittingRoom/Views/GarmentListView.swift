import SwiftUI

struct GarmentListView: View {
  @EnvironmentObject private var store: AppDataStore

  var body: some View {
    List {
      ForEach(store.garments) { garment in
        NavigationLink {
          GarmentEditView(existing: garment)
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(garment.name).font(.headline)
            Text("\(garment.category.label) · 사이즈 \(garment.sizes.count)개")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      .onDelete { indexSet in
        for index in indexSet {
          store.deleteGarment(id: store.garments[index].id)
        }
      }
    }
    .navigationTitle("등록한 옷")
    .toolbar {
      NavigationLink {
        GarmentEditView(existing: nil)
      } label: {
        Image(systemName: "plus")
      }
    }
  }
}
