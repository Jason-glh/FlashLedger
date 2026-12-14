import SwiftUI
import AppIntents

struct SnippetConfirmationView: View {
    let draft: PendingDraftBill
    let isCommitted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(draft.platformName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.14), in: Capsule())

                Spacer()

                if isCommitted {
                    Label("已入账", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text("核对无误请确认")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color(hex: draft.categoryColorHex).opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: draft.categoryIcon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color(hex: draft.categoryColorHex))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(draft.categoryName)
                        .font(.subheadline.weight(.semibold))
                    Text(draft.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Text("\(draft.type.signPrefix)\(CurrencyFormatter.format(cents: draft.amountCents, alwaysShowDecimals: true))")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(draft.type == .income ? Color.green : Color.primary)
            }

            if !isCommitted {
                HStack(spacing: 10) {
                    Link(destination: URL(string: "flashledger://open-draft")!) {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text("进 App 微调")
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(intent: ConfirmPendingDraftIntent()) {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                            Text("确认入账")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
    }
}
