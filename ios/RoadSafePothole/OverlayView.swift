import UIKit

final class OverlayView: UIView {
    private var detections: [Detection] = []
    private var frameW: CGFloat = 1
    private var frameH: CGFloat = 1
    private var latencyMs: Int = 0
    private var fps: Float = 0
    private var apiStatus: String = "GPS wait"

    private let boxColor = UIColor.systemBlue
    private let labelAttrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
        .foregroundColor: UIColor.white
    ]
    private let hudAttrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
        .foregroundColor: UIColor.label
    ]
    private let subHudAttrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
        .foregroundColor: UIColor.secondaryLabel
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        detections: [Detection],
        frameWidth: Int,
        frameHeight: Int,
        latencyMs: Int,
        fps: Float,
        apiStatus: String
    ) {
        self.detections = detections
        self.frameW = max(1, CGFloat(frameWidth))
        self.frameH = max(1, CGFloat(frameHeight))
        self.latencyMs = latencyMs
        self.fps = fps
        self.apiStatus = apiStatus
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        let viewW = bounds.width
        let viewH = bounds.height
        // Match AVCaptureVideoPreviewLayer .resizeAspectFill scaling
        let scale = max(viewW / frameW, viewH / frameH)
        let dx = (viewW - frameW * scale) * 0.5
        let dy = (viewH - frameH * scale) * 0.5

        ctx.setLineWidth(3.0)
        for det in detections {
            let l = det.x1 * frameW * scale + dx
            let t = det.y1 * frameH * scale + dy
            let r = det.x2 * frameW * scale + dx
            let b = det.y2 * frameH * scale + dy
            let boxRect = CGRect(x: l, y: t, width: r - l, height: b - t)

            boxColor.setStroke()
            ctx.stroke(boxRect)

            let text = "Lubang \(Int(det.score * 100))%" as NSString
            let textSize = text.size(withAttributes: labelAttrs)
            let pillH = textSize.height + 6
            let pillY = max(0, t - pillH)
            let pillRect = CGRect(x: l, y: pillY, width: textSize.width + 12, height: pillH)
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: 5)
            boxColor.setFill()
            pillPath.fill()
            text.draw(at: CGPoint(x: l + 6, y: pillY + 3), withAttributes: labelAttrs)
        }

        let line1 = String(format: "%d ms | %.1f FPS | det:%d", latencyMs, fps, detections.count) as NSString
        let line2 = apiStatus as NSString
        let s1 = line1.size(withAttributes: hudAttrs)
        let s2 = line2.size(withAttributes: subHudAttrs)
        let hudW = max(s1.width, s2.width) + 20
        let hudH = s1.height + s2.height + 16
        let topY = safeAreaInsets.top + 8
        let hudRect = CGRect(x: 12, y: topY, width: hudW, height: hudH)

        let path = UIBezierPath(roundedRect: hudRect, cornerRadius: 12)
        UIColor.white.withAlphaComponent(0.90).setFill()
        path.fill()
        line1.draw(at: CGPoint(x: hudRect.minX + 10, y: hudRect.minY + 6), withAttributes: hudAttrs)
        line2.draw(at: CGPoint(x: hudRect.minX + 10, y: hudRect.minY + 9 + s1.height), withAttributes: subHudAttrs)
    }
}
