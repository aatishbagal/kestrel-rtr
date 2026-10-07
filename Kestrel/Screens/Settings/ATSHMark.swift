import SwiftUI

// The developer's ATSH monogram, from ATSH_Symbol-Logo.svg. Each letter is its own shape so
// the outlines can be traced at the same time, the way aatish.io draws it before the page loads.
nonisolated struct ATSHMark: Shape {
    enum Letter: CaseIterable {
        case a, t, s, h
    }

    static let bounds = CGRect(x: 3.5, y: 5.5, width: 54.8, height: 48)

    var letter: Letter?

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / Self.bounds.width, rect.height / Self.bounds.height)
        let origin = CGPoint(
            x: rect.midX - Self.bounds.width * scale / 2,
            y: rect.midY - Self.bounds.height * scale / 2
        )
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + (x - Self.bounds.minX) * scale, y: origin.y + (y - Self.bounds.minY) * scale)
        }

        var path = Path()
        for letter in letter.map({ [$0] }) ?? Letter.allCases {
            add(letter, to: &path, point: point)
        }
        return path
    }

    private func add(_ letter: Letter, to path: inout Path, point: (CGFloat, CGFloat) -> CGPoint) {
        switch letter {
        case .a:
            path.move(to: point(18.752, 7.268))
            path.addLine(to: point(6.432, 28.1))
            path.addLine(to: point(4.288, 28.1))
            path.addLine(to: point(17.632, 5.7))
            path.addLine(to: point(19.904, 5.7))
            path.addLine(to: point(33.216, 28.1))
            path.addLine(to: point(31.104, 28.1))
            path.addLine(to: point(18.752, 7.268))
            path.closeSubpath()
        case .t:
            path.move(to: point(32.3965, 7.296))
            path.addLine(to: point(32.3965, 5.6))
            path.addLine(to: point(58.1885, 5.6))
            path.addLine(to: point(58.1885, 7.296))
            path.addLine(to: point(46.2205, 7.296))
            path.addLine(to: point(46.2205, 28))
            path.addLine(to: point(44.3645, 28))
            path.addLine(to: point(44.3645, 7.296))
            path.addLine(to: point(32.3965, 7.296))
            path.closeSubpath()
        case .s:
            path.move(to: point(3.56, 45.212))
            path.addLine(to: point(5.512, 45.212))
            path.addCurve(to: point(8.36, 50.204), control1: point(5.512, 47.5587), control2: point(6.4613, 49.2227))
            path.addCurve(to: point(17.896, 51.644), control1: point(10.28, 51.164), control2: point(13.4587, 51.644))
            path.addCurve(to: point(25.768, 50.524), control1: point(21.4373, 51.644), control2: point(24.0613, 51.2707))
            path.addCurve(to: point(28.328, 46.716), control1: point(27.4747, 49.756), control2: point(28.328, 48.4867))
            path.addCurve(to: point(27.944, 44.924), control1: point(28.328, 45.9907), control2: point(28.2, 45.3933))
            path.addCurve(to: point(26.888, 43.74), control1: point(27.688, 44.4333), control2: point(27.336, 44.0387))
            path.addCurve(to: point(24.68, 42.972), control1: point(26.44, 43.42), control2: point(25.704, 43.164))
            path.addCurve(to: point(21.544, 42.524), control1: point(23.6773, 42.78), control2: point(22.632, 42.6307))
            path.addCurve(to: point(16.936, 42.204), control1: point(20.456, 42.4173), control2: point(18.92, 42.3107))
            path.addCurve(to: point(7.144, 40.444), control1: point(12.1787, 41.9267), control2: point(8.9147, 41.34))
            path.addCurve(to: point(4.52, 35.676), control1: point(5.3947, 39.5267), control2: point(4.52, 37.9373))
            path.addCurve(to: point(7.496, 31.036), control1: point(4.52, 33.4787), control2: point(5.512, 31.932))
            path.addCurve(to: point(16.776, 29.66), control1: point(9.5013, 30.1187), control2: point(12.5947, 29.66))
            path.addCurve(to: point(29.32, 37.404), control1: point(25.1387, 29.66), control2: point(29.32, 32.2413))
            path.addLine(to: point(27.368, 37.404))
            path.addCurve(to: point(24.648, 32.732), control1: point(27.368, 35.1853), control2: point(26.4613, 33.628))
            path.addCurve(to: point(16.136, 31.356), control1: point(22.8347, 31.8147), control2: point(19.9973, 31.356))
            path.addCurve(to: point(8.68, 32.38), control1: point(12.6587, 31.356), control2: point(10.1733, 31.6973))
            path.addCurve(to: point(6.472, 35.74), control1: point(7.208, 33.0413), control2: point(6.472, 34.1613))
            path.addCurve(to: point(8.616, 39.196), control1: point(6.472, 37.468), control2: point(7.1867, 38.62))
            path.addCurve(to: point(16.936, 40.476), control1: point(10.0453, 39.772), control2: point(12.8187, 40.1987))
            path.addCurve(to: point(19.72, 40.668), control1: point(18.1307, 40.5613), control2: point(19.0587, 40.6253))
            path.addCurve(to: point(22.152, 40.892), control1: point(20.4027, 40.7107), control2: point(21.2133, 40.7853))
            path.addCurve(to: point(24.328, 41.18), control1: point(23.112, 40.9773), control2: point(23.8373, 41.0733))
            path.addCurve(to: point(26.088, 41.596), control1: point(24.84, 41.2867), control2: point(25.4267, 41.4253))
            path.addCurve(to: point(27.624, 42.14), control1: point(26.7707, 41.7453), control2: point(27.2827, 41.9267))
            path.addCurve(to: point(28.744, 42.876), control1: point(27.9867, 42.332), control2: point(28.36, 42.5773))
            path.addCurve(to: point(29.608, 43.836), control1: point(29.1493, 43.1533), control2: point(29.4373, 43.4733))
            path.addCurve(to: point(30.088, 45.084), control1: point(29.8, 44.1987), control2: point(29.96, 44.6147))
            path.addCurve(to: point(30.28, 46.652), control1: point(30.216, 45.5533), control2: point(30.28, 46.076))
            path.addCurve(to: point(29.384, 49.948), control1: point(30.28, 47.9533), control2: point(29.9813, 49.052))
            path.addCurve(to: point(26.728, 51.996), control1: point(28.7867, 50.8227), control2: point(27.9013, 51.5053))
            path.addCurve(to: point(22.824, 53.02), control1: point(25.576, 52.4867), control2: point(24.2747, 52.828))
            path.addCurve(to: point(17.672, 53.34), control1: point(21.3733, 53.2333), control2: point(19.656, 53.34))
            path.addCurve(to: point(7.048, 51.548), control1: point(12.872, 53.34), control2: point(9.3307, 52.7427))
            path.addCurve(to: point(3.56, 45.212), control1: point(4.7653, 50.332), control2: point(3.6027, 48.22))
            path.closeSubpath()
        case .h:
            path.move(to: point(34.46, 40.936))
            path.addLine(to: point(56.22, 40.936))
            path.addLine(to: point(56.22, 30.6))
            path.addLine(to: point(58.076, 30.6))
            path.addLine(to: point(58.076, 53))
            path.addLine(to: point(56.22, 53))
            path.addLine(to: point(56.22, 42.664))
            path.addLine(to: point(34.46, 42.664))
            path.addLine(to: point(34.46, 53))
            path.addLine(to: point(32.604, 53))
            path.addLine(to: point(32.604, 30.6))
            path.addLine(to: point(34.46, 30.6))
            path.addLine(to: point(34.46, 40.936))
            path.closeSubpath()
        }
    }
}

// Draws the outline of each letter up to `trace`, then swaps the outline for the solid mark once filled.
struct ATSHMarkView: View {
    let trace: Double
    let isFilled: Bool

    var body: some View {
        ZStack {
            ATSHMark()
                .fill(Color.bone)
                .opacity(isFilled ? 1 : 0)
            ForEach(ATSHMark.Letter.allCases, id: \.self) { letter in
                ATSHMark(letter: letter)
                    .trim(from: 0, to: trace)
                    .stroke(Color.bone, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
            .opacity(isFilled ? 0 : 1)
        }
        .aspectRatio(ATSHMark.bounds.width / ATSHMark.bounds.height, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("ATSH")
    }
}

#Preview {
    HStack(spacing: 24) {
        ForEach([0.2, 0.5, 0.8, 1], id: \.self) { trace in
            ATSHMarkView(trace: trace, isFilled: false)
        }
        ATSHMarkView(trace: 1, isFilled: true)
    }
    .frame(height: 48)
    .padding(24)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
