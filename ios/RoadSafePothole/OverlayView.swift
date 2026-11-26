import UIKit

final class OverlayView: UIView {
    private var detections: [Detection] = []
    private var frameW: CGFloat = 1
    private var frameH: CGFloat = 1
    private var latencyMs: Int = 0
    private var fps: Float = 0

    private let boxColor = UIColor(red: 0.0, green: 0.902, blue: 0.463, alpha: 1.0)
    private let labelAttrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.boldSystemFont(ofSize: 14),
        .foregroundColor: UIColor.black
    ]
    private let hudAttrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold),
        .foregroundColor: UIColor.white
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
        fps: Float
    ) {
        self.detections = detections
        self.frameW = max(1, CGFloat(frameWidth))
        self.frameH = max(1, CGFloat(frameHeight))
        self.latencyMs = latencyMs
        self.fps = fps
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

            let text = "pothole \(Int(det.score * 100))%" as NSString
            let textSize = text.size(withAttributes: labelAttrs)
            let pillH = textSize.height + 6
            let pillY = max(0, t - pillH)
            let pillRect = CGRect(x: l, y: pillY, width: textSize.width + 10, height: pillH)
            boxColor.setFill()
            ctx.fill(pillRect)
            text.draw(at: CGPoint(x: l + 5, y: pillY + 3), withAttributes: labelAttrs)
        }

        let hud = String(format: "%d ms | %.1f FPS | CoreML | det: %d", latencyMs, fps, detections.count) as NSString
        let hudSize = hud.size(withAttributes: hudAttrs)
        let topY = safeAreaInsets.top + 8
        let hudRect = CGRect(x: 12, y: topY, width: hudSize.width + 20, height: hudSize.height + 12)
        let path = UIBezierPath(roundedRect: hudRect, cornerRadius: 8)
        UIColor(white: 0, alpha: 0.65).setFill()
        path.fill()
        hud.draw(at: CGPoint(x: hudRect.minX + 10, y: hudRect.minY + 6), withAttributes: hudAttrs)
    }
}
