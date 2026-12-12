import SwiftUI

/// The book and waveform share a spine. Draw at the display scale so the
/// illustration stays sharp in both the phone header and the Mac window.
struct ListeningBook: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 200, y: size.height / 120)
            let blue = Color(red: 0.14, green: 0.35, blue: 0.89)
            let sky = Color(red: 0.29, green: 0.79, blue: 1)
            let ink = Color(red: 0.08, green: 0.19, blue: 0.62)
            let paper = Color(red: 0.81, green: 0.91, blue: 1)

            for right in [false, true] {
                var side = context
                if right {
                    side.translateBy(x: 200, y: 0)
                    side.scaleBy(x: -1, y: 1)
                }

                // Layered pages with progressively steeper curves at the fold.
                func page(edge: CGPoint, fold: CGFloat, lift: CGFloat, depth: CGFloat, colors: [Color]) {
                    var path = Path()
                    path.move(to: CGPoint(x: 100, y: fold))
                    path.addQuadCurve(to: edge, control: CGPoint(x: 74, y: edge.y - lift))
                    path.addLine(to: CGPoint(x: edge.x - 8, y: edge.y + depth))
                    path.addQuadCurve(to: CGPoint(x: 100, y: fold + depth),
                                      control: CGPoint(x: 66, y: edge.y + depth - lift))
                    path.closeSubpath()
                    side.fill(path, with: .linearGradient(Gradient(colors: colors),
                              startPoint: edge, endPoint: CGPoint(x: 100, y: fold)))
                }

                page(edge: CGPoint(x: 36, y: 57), fold: 65, lift: 4, depth: 48, colors: [blue, ink])
                page(edge: CGPoint(x: 40, y: 52), fold: 65, lift: 8, depth: 44, colors: [sky, blue])
                page(edge: CGPoint(x: 45, y: 45), fold: 64, lift: 7, depth: 42, colors: [paper, sky, blue])
                page(edge: CGPoint(x: 52, y: 35), fold: 63, lift: 1, depth: 40,
                     colors: right ? [paper, .white, sky] : [sky, paper, .white])

                for y in [CGFloat(48), 56, 64] {
                    var line = Path()
                    line.move(to: CGPoint(x: 60, y: y))
                    line.addQuadCurve(to: CGPoint(x: 89, y: y + 13), control: CGPoint(x: 75, y: y + 2))
                    side.stroke(line, with: .color(blue.opacity(0.45)), style: .init(lineWidth: 2.5, lineCap: .round))
                }

                for (i, height) in [CGFloat(5), 13, 26, 11].enumerated() {
                    let rect = CGRect(x: CGFloat(i) * 8 + 3, y: 69 - height / 2, width: 4, height: height)
                    side.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(sky.opacity(0.85)))
                }
            }

            for (i, height) in [CGFloat(9), 21, 14, 37, 21, 29, 10].enumerated() {
                let rect = CGRect(x: CGFloat(i) * 9 + 70, y: 26 - height / 2, width: 6, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 3),
                             with: .linearGradient(Gradient(colors: [sky, blue]),
                             startPoint: CGPoint(x: 100, y: 10), endPoint: CGPoint(x: 100, y: 45)))
            }
        }
        .aspectRatio(5 / 3, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct ImportHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                #if os(macOS)
                Text("Listen to your reading list")
                    .font(.system(size: 34, weight: .bold, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Text("Add an article, a PDF or your own text.")
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.textSecondary)
                #else
                Text("Pagehum")
                    .font(.system(.largeTitle, design: .serif, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Text("Turn your reading list into audio.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                #endif
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            if !typeSize.isAccessibilitySize {
                ListeningBook()
                    #if os(macOS)
                    .frame(width: 168)
                    #else
                    .frame(minWidth: 84, maxWidth: typeSize > .large ? 100 : 140)
                    #endif
            }
        }
    }
}

struct ImportPicker: View {
    @Binding var selection: HomeView.InputTab
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var indicator

    var body: some View {
        if typeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else {
            HStack(spacing: 0) {
                ForEach(HomeView.InputTab.allCases, id: \.self) { tab in
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { selection = tab }
                    } label: {
                        HStack(spacing: 6) {
                            if typeSize <= .xLarge { Image(systemName: tab.symbol) }
                            Text(tab.title)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selection == tab ? AppTheme.accentText : AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if selection == tab {
                                Capsule().fill(AppTheme.accentPrimary)
                                    .frame(height: 3)
                                    .matchedGeometryEffect(id: "selection", in: indicator)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(alignment: .bottom) { Rectangle().fill(AppTheme.borderSubtle).frame(height: 1) }
            .accessibilityRepresentation { picker.pickerStyle(.segmented) }
        }
    }

    private var picker: some View {
        Picker("Input type", selection: $selection) {
            ForEach(HomeView.InputTab.allCases, id: \.self) { tab in
                Label(tab.title, systemImage: tab.symbol).tag(tab)
            }
        }
    }
}

private extension HomeView.InputTab {
    var title: LocalizedStringKey {
        switch self {
        case .url: "Link"
        case .file: "PDF"
        case .text: "Text"
        }
    }

    var symbol: String {
        switch self {
        case .url: "link"
        case .file: "doc.richtext"
        case .text: "text.alignleft"
        }
    }
}
