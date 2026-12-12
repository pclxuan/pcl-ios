import Foundation

/// 微软账号登录：设备码流程 → Xbox Live → XSTS → Minecraft Services
/// 全流程只依赖公开 OAuth 端点，与 Pojav / Amethyst 的做法一致
enum MSAuth {

    /// Minecraft 官方客户端 ID（公开）
    static let clientId = "00000000402b5328"
    /// PCL / HMCL 这一系启动器都用微软旧的 Live Connect 端点。
    /// 新版 microsoftonline.com/consumers 不认这个公开的旧 client id（会报 AADSTS700016），
    /// 所以这里必须走 login.live.com，和 PCL 完全一致。
    static let deviceCodeURL = "https://login.live.com/oauth20_connect.srf"
    static let tokenURL      = "https://login.live.com/oauth20_token.srf"

    /// Live Connect 只接受这一个 scope
    static let scope = "service::user.auth.xboxlive.com::MBI_SSL"

    struct DeviceCode {
        let deviceCode: String
        let userCode: String
        let verificationURI: String
        let expiresIn: Int
        let interval: Int
        let message: String
    }

    struct Account: Codable {
        let name: String
        let uuid: String
        let accessToken: String
        let refreshToken: String?
        var xuid: String?
    }

    enum AuthError: LocalizedError {
        case badResponse(String), pending, declined, timedOut, noProfile

        var errorDescription: String? {
            switch self {
            case .badResponse(let s): return "登录失败：\(s)"
            case .pending:            return "等待用户在浏览器中确认…"
            case .declined:           return "登录被拒绝"
            case .timedOut:           return "设备码已过期，请重新获取"
            case .noProfile:          return "该账号没有 Minecraft: Java 版的所有权"
            }
        }
    }

    // MARK: 第一步：设备码

    static func requestDeviceCode() async throws -> DeviceCode {
        let url = URL(string: deviceCodeURL)!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "client_id=\(clientId)"
            + "&scope=\(scope.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)"
            + "&response_type=device_code"
        req.httpBody = body.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        let raw = String(decoding: data, as: UTF8.self)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            if raw.contains("invalid_client") {
                throw AuthError.badResponse("微软拒绝了应用ID（invalid_client）。请改用「离线账号 / 本地账号」进入游戏。")
            }
            throw AuthError.badResponse("微软拒绝了登录请求（HTTP \(http.statusCode)）。可改用离线账号。")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AuthError.badResponse("设备码返回不是 JSON")
        }
        return DeviceCode(
            deviceCode: json["device_code"] as? String ?? "",
            userCode: json["user_code"] as? String ?? "",
            verificationURI: (json["verification_uri"] as? String)
                ?? (json["verification_url"] as? String)
                ?? "https://microsoft.com/link",
            expiresIn: json["expires_in"] as? Int ?? 900,
            interval: json["interval"] as? Int ?? 5,
            message: json["message"] as? String ?? ""
        )
    }

    // MARK: 第二步：轮询令牌

    static func pollToken(_ code: DeviceCode) async throws -> (access: String, refresh: String?) {
        let url = URL(string: tokenURL)!
        let deadline = Date().addingTimeInterval(TimeInterval(code.expiresIn))
        let interval = max(code.interval, 5)

        while Date() < deadline {
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let body = [
                "grant_type=urn:ietf:params:oauth:grant-type:device_code",
                "client_id=\(clientId)",
                "device_code=\(code.deviceCode)"
            ].joined(separator: "&")
            req.httpBody = body.data(using: .utf8)

            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            if let token = json["access_token"] as? String {
                return (token, json["refresh_token"] as? String)
            }
            if let err = json["error"] as? String {
                switch err {
                case "authorization_pending": continue
                case "expired_token":         throw AuthError.timedOut
                case "authorization_declined":throw AuthError.declined
                default:                      throw AuthError.badResponse(err)
                }
            }
        }
        throw AuthError.timedOut
    }

    // MARK: 第三步：XBL → XSTS → Minecraft

    static func loginMicrosoft(microsoftAccessToken: String, refreshToken: String?) async throws -> Account {
        let xbl = try await xboxLiveAuth(microsoftAccessToken)
        let xsts = try await xstsAuth(xbl.token)
        let mc = try await minecraftAuth(identityToken: "XBL3.0 x=\(xsts.uhs);\(xsts.token)")
        let profile = try await minecraftProfile(token: mc)
        return Account(name: profile.name,
                       uuid: profile.id,
                       accessToken: mc,
                       refreshToken: refreshToken,
                       xuid: xsts.xuid)
    }

    private static func xboxLiveAuth(_ msaToken: String) async throws -> (token: String, uhs: String) {
        let url = URL(string: "https://user.auth.xboxlive.com/user/authenticate")!
        let body: [String: Any] = [
            "Properties": [
                "AuthMethod": "RPS",
                "SiteName": "user.auth.xboxlive.com",
                "RpsTicket": "d=\(msaToken)"
            ],
            "RelyingParty": "http://auth.xboxlive.com",
            "TokenType": "JWT"
        ]
        let json = try await postJSON(url, body)
        guard let token = json["Token"] as? String,
              let claims = json["DisplayClaims"] as? [String: Any],
              let xui = claims["xui"] as? [[String: Any]],
              let uhs = xui.first?["uhs"] as? String else {
            throw AuthError.badResponse("Xbox Live 鉴权失败")
        }
        return (token, uhs)
    }

    private static func xstsAuth(_ xblToken: String) async throws -> (token: String, uhs: String, xuid: String?) {
        let url = URL(string: "https://xsts.auth.xboxlive.com/xsts/authorize")!
        let body: [String: Any] = [
            "Properties": ["SandboxId": "RETAIL", "UserTokens": [xblToken]],
            "RelyingParty": "rp://api.minecraftservices.com/",
            "TokenType": "JWT"
        ]
        let json = try await postJSON(url, body)
        guard let token = json["Token"] as? String,
              let claims = json["DisplayClaims"] as? [String: Any],
              let xui = claims["xui"] as? [[String: Any]],
              let uhs = xui.first?["uhs"] as? String else {
            throw AuthError.badResponse("XSTS 鉴权失败（可能是账号没有 Xbox 档案）")
        }
        return (token, uhs, xui.first?["xid"] as? String)
    }

    private static func minecraftAuth(identityToken: String) async throws -> String {
        let url = URL(string: "https://api.minecraftservices.com/authentication/login_with_xbox")!
        let json = try await postJSON(url, ["identityToken": identityToken])
        guard let token = json["access_token"] as? String else {
            throw AuthError.badResponse("Minecraft 服务未返回令牌")
        }
        return token
    }

    static func minecraftProfile(token: String) async throws -> (name: String, id: String) {
        var req = URLRequest(url: URL(string: "https://api.minecraftservices.com/minecraft/profile")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = json["name"] as? String,
              let id = json["id"] as? String else {
            throw AuthError.noProfile
        }
        return (name, id)
    }

    private static func postJSON(_ url: URL, _ body: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            let detail = String(decoding: data, as: UTF8.self)
            throw AuthError.badResponse("\(http.statusCode) \(detail.prefix(200))")
        }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}
