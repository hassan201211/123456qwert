import UIKit

final class RoomAPI {
    static let shared = RoomAPI()
    let baseURL = "https://dr-doom.co.uk"

    struct AppUpdateResponse: Decodable {
        let hasUpdate: Bool
        let version: String
        let mandatory: Bool
        let notes: String
        let installUrl: String
    }

    struct NotificationItem: Decodable {
        let id: String
        let title: String
        let body: String
        let link: String?
        let sent_at: String
    }

    struct NotificationsResponse: Decodable {
        let count: Int
        let notifications: [NotificationItem]
    }

    // 1) فحص تحديث تطبيق المتجر وإظهار نافذة التحديث تلقائياً
    func checkForUpdate(in vc: UIViewController) {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard let url = URL(string: "\(baseURL)/api/app-update/?version=\(current)") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let res = try? JSONDecoder().decode(AppUpdateResponse.self, from: data),
                  res.hasUpdate else { return }
            DispatchQueue.main.async {
                let alert = UIAlertController(
                    title: "🚀 تحديث جديد متوفر (v\(res.version))",
                    message: res.notes.isEmpty ? "يتوفر إصدار جديد من التطبيق." : res.notes,
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "تحديث الآن", style: .default) { _ in
                    if let u = URL(string: res.installUrl) { UIApplication.shared.open(u) }
                })
                if !res.mandatory {
                    alert.addAction(UIAlertAction(title: "لاحقاً", style: .cancel))
                }
                vc.present(alert, animated: true)
            }
        }.resume()
    }

    // 2) جلب الإشعارات العامة والخاصة بهذا الجهاز (UDID)
    func fetchNotifications(udid: String, completion: @escaping ([NotificationItem]) -> Void) {
        guard let url = URL(string: "\(baseURL)/api/notifications/?udid=\(udid)") else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let res = try? JSONDecoder().decode(NotificationsResponse.self, from: data) else { return }
            DispatchQueue.main.async { completion(res.notifications) }
        }.resume()
    }

    // 3) ربط جهاز الآيفون بـ OneSignal Push ID لإشعارات شاشة القفل
    func registerPush(udid: String, oneSignalId: String) {
        guard let url = URL(string: "\(baseURL)/api/register-push/") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "udid": udid,
            "onesignal_id": oneSignalId
        ])
        URLSession.shared.dataTask(with: req).resume()
    }
}
