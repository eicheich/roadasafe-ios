import Foundation
import Security
import UIKit

enum AuthStore {
    static let baseURL = "https://api-roadasafe.houselab.my.id"
    private static let service = "com.roadsafe.pothole"
    private static let account = "access_token"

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
