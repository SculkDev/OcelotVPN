import CoreGraphics
import Foundation

/// Geometry for the throughput chart.
///
/// This lives apart from the view so it can be tested: the filled area is easy
/// to get subtly wrong in a way that only shows up with particular data. The
/// original version used `Path.addLines`, which begins with an implicit `move`
/// — that silently discarded the baseline corner and left `closeSubpath` to
/// join the last sample back to the *first sample* instead, painting a wedge
/// across the whole chart whenever the series started high.
public enum SparklineGeometry {
    /// Maps samples onto the drawing area, newest last, with the peak scaled to
    /// just under the full height so the line is never clipped.
    public static func points(samples: [Double], size: CGSize) -> [CGPoint] {
        guard samples.count > 1, size.width > 0, size.height > 0 else { return [] }
        let peak = max(samples.max() ?? 1, 1)
        let step = size.width / CGFloat(samples.count - 1)
        return samples.enumerated().map { index, value in
            let ratio = min(max(value, 0) / peak, 1)
            return CGPoint(x: CGFloat(index) * step,
                           y: size.height - CGFloat(ratio) * size.height * 0.92)
        }
    }

    /// The stroked line through the samples.
    public static func linePath(samples: [Double], size: CGSize) -> CGPath {
        let path = CGMutablePath()
        let points = points(samples: samples, size: size)
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }

    /// The same line, closed down to the baseline so it can be filled.
    public static func fillPath(samples: [Double], size: CGSize) -> CGPath {
        let path = CGMutablePath()
        let points = points(samples: samples, size: size)
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: CGPoint(x: first.x, y: size.height))
        for point in points { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: last.x, y: size.height))
        path.closeSubpath()
        return path
    }
}
