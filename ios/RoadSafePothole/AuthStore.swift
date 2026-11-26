import Foundation
import Security
import UIKit

struct UserProfile: Codable {
    let id: Int
    let nama: String
    let email: String
    let peran: String
    let created_at: String?
}

struct DeviceInfo: Codable {
    let id: String
    let model_perangkat: String?
    let versi_app: String?
    let is_active: Bool?
    let created_at: String?
}

struct ReportItem: Codable {
    let id: Int
    let kode_laporan: String?
    let lokasi_jalan: String?
    let tipe_kerusakan: String?
    let device_id: String?
    let waktu: String?
    let gambar_path: String?
    let confidence: Double?
    let skor: Double?
    let kategori: String?
    let status: String?
}

enum AuthStore {
    static let baseURL = "https://api-roadasafe.houselab.my.id"
    private static let service = "com.roadsafe.pothole"
    private static let account = "access_token"
    static var cachedProfile: UserProfile?

    static var deviceId: String {
        UIDevice.current.identifierForVendor?.uuidString ?? "ios-unknown"
    }

    static func saveToken(_ token: String) {
        let data = Data(token.utf8)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData] = data
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func loadToken() -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func clearToken() {
        cachedProfile = nil
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func login(
        email: String,
        password: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        postJSON(
            path: "/api/v1/auth/login",
            body: ["email": email, "password": password],
            token: nil
        ) { result in
            switch result {
            case .success(let json):
                if let token = json["access_token"] as? String, !token.isEmpty {
                    saveToken(token)
                    registerDevice(token: token)
                    DispatchQueue.main.async { completion(.success(token)) }
                } else {
                    let err = makeError("Token tidak ditemukan di respons server")
                    DispatchQueue.main.async { completion(.failure(err)) }
                }
            case .failure(let err):
                DispatchQueue.main.async { completion(.failure(err)) }
            }
        }
    }

    static func register(
        nama: String,
        email: String,
        password: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        postJSON(
            path: "/api/v1/auth/register",
            body: [
                "nama": nama,
                "email": email,
                "password": password,
                "peran": "pelapor"
            ],
            token: nil
        ) { result in
            switch result {
            case .success(let json):
                if let token = json["access_token"] as? String, !token.isEmpty {
                    saveToken(token)
                    registerDevice(token: token)
                    DispatchQueue.main.async { completion(.success(token)) }
                } else {
                    login(email: email, password: password, completion: completion)
                }
            case .failure(let err):
                DispatchQueue.main.async { completion(.failure(err)) }
            }
        }
    }

    static func registerDevice(token: String) {
        let modelName = UIDevice.current.model
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        postJSON(
            path: "/api/v1/devices/register",
            body: [
                "id": deviceId,
                "model_perangkat": modelName,
                "versi_app": appVersion
            ],
            token: token
        ) { _ in }
    }

    static func fetchMe(completion: @escaping (Result<UserProfile, Error>) -> Void) {
        getDecodable(path: "/api/v1/auth/me", token: loadToken()) { (res: Result<UserProfile, Error>) in
            if case .success(let profile) = res {
                cachedProfile = profile
            }
            DispatchQueue.main.async { completion(res) }
        }
    }

    static func fetchDevices(completion: @escaping (Result<[DeviceInfo], Error>) -> Void) {
        getDecodable(path: "/api/v1/devices/", token: loadToken()) { (res: Result<[DeviceInfo], Error>) in
            DispatchQueue.main.async { completion(res) }
        }
    }

    static func fetchReports(
        deviceId: String? = nil,
        limit: Int = 50,
        completion: @escaping (Result<[ReportItem], Error>) -> Void
    ) {
        var comps = URLComponents(string: baseURL + "/api/v1/reports/")
        var items = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let deviceId = deviceId, !deviceId.isEmpty {
            items.append(URLQueryItem(name: "device_id", value: deviceId))
        }
        comps?.queryItems = items
        guard let url = comps?.url else {
            DispatchQueue.main.async { completion(.failure(makeError("URL tidak valid"))) }
            return
        }
        getDecodable(url: url, token: loadToken()) { (res: Result<[ReportItem], Error>) in
            DispatchQueue.main.async { completion(res) }
        }
    }

    private static func getDecodable<T: Decodable>(
        path: String,
        token: String?,
        completion: @escaping (Result<T, Error>) -> Void
    ) {
        guard let url = URL(string: baseURL + path) else {
            completion(.failure(makeError("URL tidak valid")))
            return
        }
        getDecodable(url: url, token: token, completion: completion)
    }

    private static func getDecodable<T: Decodable>(
        url: URL,
        token: String?,
        completion: @escaping (Result<T, Error>) -> Void
    ) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        if let token = token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data, (200...299).contains(status) else {
                let json = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
                completion(.failure(makeError(extractErrorMessage(json: json, status: status))))
                return
            }
            do {
                let decoded = try JSONDecoder().decode(T.self, from: data)
                completion(.success(decoded))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    private static func postJSON(
        path: String,
        body: [String: Any],
        token: String?,
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        guard let url = URL(string: baseURL + path) else {
            completion(.failure(makeError("URL tidak valid")))
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            if (200...299).contains(status) {
                completion(.success(json))
            } else {
                let msg = extractErrorMessage(json: json, status: status)
                completion(.failure(makeError(msg)))
            }
        }.resume()
    }

    private static func extractErrorMessage(json: [String: Any], status: Int) -> String {
        if let detail = json["detail"] as? String { return detail }
        if let list = json["detail"] as? [[String: Any]],
           let first = list.first?["msg"] as? String {
            return first
        }
        return "Request gagal (HTTP \(status))"
    }

    private static func makeError(_ message: String) -> Error {
        NSError(domain: "AuthStore", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
