import ExpotionDesign
import SwiftUI
import TipKit

struct GuestDiaryTip: Tip {
    let id: String
    var title: Text { Text(L("Ваш дневник привязан только к этому устройству")) }
    var message: Text? {
        Text("\(Text(L("Войдите в аккаунт")).foregroundStyle(ExpCalcStyle.green).fontWeight(.semibold))\(L(", чтобы не потерять данные."))")
    }
    var image: Image? { Image(systemName: "icloud") }
}

struct GuestDiaryPrompt: View {
    let tip: GuestDiaryTip
    let login: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: login) {
                HStack(alignment: .top, spacing: 12) {
                    tip.image
                        .font(.system(size: 28))
                        .foregroundStyle(ExpCalcStyle.green)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        tip.title
                            .font(.headline)
                            .padding(.trailing, 28)
                        tip.message
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("diary.guestLogin")
            Button {
                tip.invalidate(reason: .tipClosed)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(.quaternary, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(5)
            .accessibilityLabel(L("Скрыть для этого дневника"))
            .accessibilityIdentifier("diary.dismissGuestTip")
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }
}
