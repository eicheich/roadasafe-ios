import CoreImage
import CoreLocation
import CoreVideo
import Foundation
import ImageIO

final class RoadSafeReporter: NSObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private let stateLock = NSLock()
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let rgbColorSpace = CGColorSpaceCreateDeviceRGB()

    private var latestLocation: CLLocation?
    private var lastSentLocation: CLLocation?
    private var lastSentTime: TimeInterval = 0
    private var isUploading = false
    private var sentCount = 0
    private var lastApiNote = "ready"
    private var _autoUploadEnabled = true

    private let minUploadConfidence: Float = 0.60
    private let maxGpsAccuracyMeters: Double = 30.0
    private let minCooldownSeconds: TimeInterval = 5.0
    private let stationaryCooldownSeconds: TimeInterval = 15.0
    private let minMoveMeters: Double = 8.0

    var isAutoUploadEnabled: Bool {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _autoUploadEnabled
        }
        set {
            stateLock.lock()
            _autoUploadEnabled = newValue
            stateLock.unlock()
        }
    }

    var statusLine: String {
        stateLock.lock()
        let loc = latestLocation
        let autoOn = _autoUploadEnabled
        let count = sentCount
        let note = lastApiNote
        stateLock.unlock()

        let gpsText: String
        if let loc = loc, loc.horizontalAccuracy >= 0 {
            gpsText = String(format: "GPS ±%.0fm", loc.horizontalAccuracy)
        } else {
            gpsText = "GPS wait"
        }
        let stateText = autoOn ? "Sent:\(count) (\(note))" : "PAUSED"
        return "\(gpsText) | \(stateText)"
    }

    func start() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 2
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
    }

    func stop() {
        locationManager.stopUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        stateLock.lock()
        latestLocation = loc
        stateLock.unlock()
    }

    /**
     * Non-blocking vehicle-mode upload gate: encodes JPEG immediately (at most once per 5s)
     * so CVPixelBuffer is never retained across async URLSession I/O.
     */
    func tryReport(pixelBuffer: CVPixelBuffer, topDetection: Detection) {
        let now = Date().timeIntervalSince1970
        let loc: CLLocation

        stateLock.lock()
        guard _autoUploadEnabled,
              !isUploading,
              topDetection.score >= minUploadConfidence,
              let currentLoc = latestLocation,
              currentLoc.horizontalAccuracy >= 0,
              currentLoc.horizontalAccuracy <= maxGpsAccuracyMeters else {
            stateLock.unlock()
            return
        }
        let elapsed = now - lastSentTime
        guard elapsed >= minCooldownSeconds else {
            stateLock.unlock()
            return
        }
        if let prevLoc = lastSentLocation,
           currentLoc.distance(from: prevLoc) < minMoveMeters,
           elapsed < stationaryCooldownSeconds {
            stateLock.unlock()
            return
        }
        isUploading = true
        lastSentTime = now
        lastSentLocation = currentLoc
        lastApiNote = "sending"
        loc = currentLoc
        stateLock.unlock()

        let ciImg = CIImage(cvPixelBuffer: pixelBuffer)
        let opts: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.7
        ]
        guard let jpegData = ciContext.jpegRepresentation(of: ciImg, colorSpace: rgbColorSpace, options: opts) else {
            finishUpload(success: false, note: "jpg err")
            return
        }

        uploadReport(jpegData: jpegData, location: loc, detection: topDetection)
    }

    private func uploadReport(jpegData: Data, location: CLLocation, detection: Detection) {
        guard let url = URL(string: "\(AuthStore.baseURL)/api/v1/reports/") else {
            finishUpload(success: false, note: "url err")
            return
        }

        let boxArea = Double((detection.x2 - detection.x1) * (detection.y2 - detection.y1))
        let nilaiL = min(100.0, max(5.0, boxArea * 600.0))
        let cx = Double((detection.x1 + detection.x2) * 0.5)
        let nilaiP = max(20.0, 100.0 - abs(cx - 0.5) * 160.0)
        // shortcut: 2D camera cannot measure depth/traffic density directly; upgrade if LiDAR/road-lookup added
        let nilaiK = 50.0
        let nilaiT = 50.0

        var fields: [(String, String)] = [
            ("device_id", AuthStore.deviceId),
            ("latitude", String(format: "%.7f", location.coordinate.latitude)),
            ("longitude", String(format: "%.7f", location.coordinate.longitude)),
            ("akurasi_gps", String(format: "%.1f", location.horizontalAccuracy)),
            ("confidence", String(format: "%.4f", detection.score)),
            ("nilai_L", String(format: "%.1f", nilaiL)),
            ("nilai_K", String(format: "%.1f", nilaiK)),
            ("nilai_P", String(format: "%.1f", nilaiP)),
            ("nilai_T", String(format: "%.1f", nilaiT)),
            ("versi_model", "yolo11s-seg-pothole-v1.0")
        ]
        if location.speed >= 0 {
            fields.append(("kecepatan", String(format: "%.1f", location.speed * 3.6)))
        }
        if location.course >= 0 {
            fields.append(("arah", String(format: "%.1f", location.course)))
        }

        let boundary = "RoadSafe-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"gambar\"; filename=\"pothole.jpg\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(jpegData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token = AuthStore.loadToken() {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        URLSession.shared.uploadTask(with: req, from: body) { [weak self] _, response, error in
            if error != nil {
                self?.finishUpload(success: false, note: "net err")
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(status) {
                self?.finishUpload(success: true, note: "\(status)")
            } else {
                self?.finishUpload(success: false, note: "HTTP \(status)")
            }
        }.resume()
    }

    private func finishUpload(success: Bool, note: String) {
        stateLock.lock()
        isUploading = false
        if success { sentCount += 1 }
        lastApiNote = note
        stateLock.unlock()
    }
}
