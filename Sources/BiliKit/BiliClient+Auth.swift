import Foundation

// MARK: - 登录 / 会话

extension BiliClient {

    /// 启动时调用：从持久化存储恢复 cookie，并尝试拉取 nav 刷新用户信息。
    /// 恢复成功后 `currentUser` 非 nil。
    public func restoreSession() async {
        guard api.cookies.value("SESSDATA") != nil else {
            setCurrentUser(nil)
            return
        }
        await api.ensureBuvid()
        do {
            let nav = try await api.fetchNav()
            setCurrentUser(nav.user)
        } catch {
            setCurrentUser(nil)
        }
    }

    /// 退出登录：清 cookie 与用户信息。
    public func logout() async {
        api.cookies.clear()
        api.resetWBI()
        setCurrentUser(nil)
    }

    /// 获取扫码登录二维码内容。
    public func startQRLogin() async throws -> QRLoginSession {
        await api.ensureBuvid()
        let dto = try await api.getJSON(
            QRGenerateDTO.self,
            path: "/x/passport-login/web/qrcode/generate",
            base: BiliHTTP.passportBase
        )
        return QRLoginSession(url: dto.url, qrcodeKey: dto.qrcodeKey)
    }

    /// 轮询扫码登录状态。confirmed 时 cookie 已保存，随后自动拉取用户信息。
    public func pollQRLogin(_ qrcodeKey: String) async throws -> QRLoginState {
        let dto = try await api.getJSON(
            QRPollDTO.self,
            path: "/x/passport-login/web/qrcode/poll",
            params: ["qrcode_key": qrcodeKey],
            base: BiliHTTP.passportBase
        )
        switch dto.code {
        case 86101:
            return .waiting
        case 86090:
            return .scanned
        case 86038:
            return .expired
        case 0:
            // Set-Cookie 已在 HTTP 层回写；data.url 里也带 cookie 参数，两边都看，仅补缺
            applyCookies(fromLoginURL: dto.url)
            if let nav = try? await api.fetchNav() {
                setCurrentUser(nav.user)
            }
            return .confirmed
        default:
            throw BiliError.api(code: dto.code, message: dto.message)
        }
    }

    /// 从扫码成功返回的 crossDomain URL 提取 cookie 参数（Set-Cookie 缺失时兜底）。
    private func applyCookies(fromLoginURL text: String) {
        guard !text.isEmpty,
              let comps = URLComponents(string: text),
              let items = comps.queryItems
        else { return }
        let names: Set<String> = [
            "SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5",
            "sid", "buvid3", "buvid4", "bili_ticket", "bili_ticket_expires",
        ]
        var values: [String: String] = [:]
        for item in items where names.contains(item.name) {
            values[item.name] = item.value ?? ""
        }
        api.cookies.fillMissing(values)
    }
}
