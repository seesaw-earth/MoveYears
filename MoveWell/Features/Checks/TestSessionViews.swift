// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The test sessions' small views (TestSessions.swift has the sessions themselves).

import SwiftUI

/// A few results as a small line: no axis and no colour judgement (the Progress tab has the full chart).
struct MiniTrend: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = hi - lo > 1e-9 ? hi - lo : 1
            let step = values.count > 1 ? geo.size.width / CGFloat(values.count - 1) : 0
            let point = { (i: Int) -> CGPoint in
                CGPoint(x: CGFloat(i) * step,
                        y: geo.size.height - 3 - CGFloat((values[i] - lo) / span) * (geo.size.height - 6))
            }
            Path { path in
                guard values.count > 1 else { return }
                path.move(to: point(0))
                for i in 1..<values.count { path.addLine(to: point(i)) }
            }
            .stroke(Color.uxChecks.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let lastIndex = values.indices.last {
                Circle().fill(Color.uxChecks).frame(width: 5, height: 5).position(point(lastIndex))
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

/// A small label on a picture: how many videos, or that a result is new.
struct PictureChip: View {
    let text: String
    var symbol: String?
    var strong = false

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(strong ? Color.mgPaper : Color.mgInk)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(strong ? Color.uxChecks : Color.mgPaper.opacity(0.92)))
    }
}
