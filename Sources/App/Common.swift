import SwiftUI
import UIKit

struct WaitCard: View {
    let text: String
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text).font(Theme.font(13)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16, padding: 14)
    }
}
