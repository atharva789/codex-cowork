import SwiftUI

struct CodexMarkView: View {
    var size: CGFloat = 40

    private let arcColors = [
        Color(white: 0.97),
        Color(white: 0.88),
        Color(white: 0.76),
    ]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.04),
                            Color(white: 0.11),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: max(1, size * 0.016))
                )

            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: size * 0.74, height: size * 0.74)
                .blur(radius: size * 0.06)

            ForEach(Array(arcColors.enumerated()), id: \.offset) { index, color in
                OrbitArc(startAngle: .degrees(22 + Double(index) * 120), endAngle: .degrees(292 + Double(index) * 120))
                    .stroke(
                        color,
                        style: StrokeStyle(
                            lineWidth: size * 0.15,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                    .padding(size * 0.19)
                    .shadow(color: color.opacity(0.08), radius: size * 0.04, y: size * 0.012)

                OrbitArc(startAngle: .degrees(22 + Double(index) * 120), endAngle: .degrees(292 + Double(index) * 120))
                    .stroke(
                        Color.white.opacity(index == 1 ? 0.34 : 0.18),
                        style: StrokeStyle(
                            lineWidth: size * 0.052,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                    .padding(size * 0.19)
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.07),
                            Color(white: 0.14),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.17
                    )
                )
                .frame(width: size * 0.23, height: size * 0.23)
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.08), lineWidth: max(1, size * 0.012))
                )
        }
        .frame(width: size, height: size)
        .drawingGroup()
    }
}

private struct OrbitArc: Shape {
    let startAngle: Angle
    let endAngle: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        return path
    }
}
