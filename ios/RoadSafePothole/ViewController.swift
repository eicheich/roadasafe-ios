import AVFoundation
import UIKit

final class ViewController: UIViewController, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let inferenceQueue = DispatchQueue(label: "com.roadsafe.pothole.inference", qos: .userInitiated)
    private let overlayView = OverlayView()
    private let reporter = RoadSafeReporter()
    private let autoButton = UIButton(type: .system)

    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var detector: PotholeDetector?
    private var smoothedFps: Float = 0
    private var isCameraConfigured = false

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        view.backgroundColor = .black

        overlayView.frame = view.bounds
        overlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(overlayView)

        setupControls()

        inferenceQueue.async { [weak self] in
            self?.detector = try? PotholeDetector()
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureCamera()
                    } else {
                        self?.showCameraDeniedMessage()
                    }
                }
            }
        default:
            showCameraDeniedMessage()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        reporter.start()
        if isCameraConfigured {
            let captureSession = session
            inferenceQueue.async {
                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        reporter.stop()
        let captureSession = session
        inferenceQueue.async {
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func showCameraDeniedMessage() {
        let label = UILabel()
        label.text = "Akses kamera ditolak.\nAktifkan di Settings -> Pothole Test."
        label.textColor = .white
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])
    }

    private func setupControls() {
        stylePill(autoButton, title: "Auto: ON", bg: .systemBlue)
        autoButton.addTarget(self, action: #selector(toggleAuto), for: .touchUpInside)
        autoButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(autoButton)

        NSLayoutConstraint.activate([
            autoButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            autoButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12)
        ])
    }

    private func stylePill(_ button: UIButton, title: String, bg: UIColor) {
        var cfg = UIButton.Configuration.filled()
        cfg.baseBackgroundColor = bg
        cfg.baseForegroundColor = .white
        cfg.cornerStyle = .capsule
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12)
        cfg.attributedTitle = AttributedString(
            title,
            attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 12, weight: .semibold)])
        )
        button.configuration = cfg
    }

    @objc private func toggleAuto() {
        let next = !reporter.isAutoUploadEnabled
        reporter.isAutoUploadEnabled = next
        stylePill(
            autoButton,
            title: next ? "Auto: ON" : "Auto: OFF",
            bg: next ? .systemBlue : .systemGray
        )
    }

    private func configureCamera() {
        guard !isCameraConfigured else { return }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: inferenceQueue)

        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(output)

        if let conn = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
        }
        session.commitConfiguration()
        isCameraConfigured = true

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        previewLayer = layer

        let captureSession = session
        inferenceQueue.async {
            captureSession.startRunning()
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let detector = detector,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        let t0 = CACurrentMediaTime()
        let detections = detector.detect(pixelBuffer: pixelBuffer)
        let dtMs = max(1, Int((CACurrentMediaTime() - t0) * 1000.0))
        let instantFps = 1000.0 / Float(dtMs)
        smoothedFps = smoothedFps == 0 ? instantFps : smoothedFps * 0.8 + instantFps * 0.2

        if let topDet = detections.max(by: { $0.score < $1.score }) {
            reporter.tryReport(pixelBuffer: pixelBuffer, topDetection: topDet)
        }

        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let fpsNow = smoothedFps
        let apiStatus = reporter.statusLine

        DispatchQueue.main.async { [weak self] in
            self?.overlayView.update(
                detections: detections,
                frameWidth: w,
                frameHeight: h,
                latencyMs: dtMs,
                fps: fpsNow,
                apiStatus: apiStatus
            )
        }
    }

    deinit {
        reporter.stop()
        session.stopRunning()
    }
}
