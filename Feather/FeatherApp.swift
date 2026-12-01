//
//  FeatherApp.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import UserNotifications
import Nuke
import IDeviceSwift
import OSLog

@main
struct FeatherApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    let heartbeat = HeartbeatManager.shared
    @StateObject var downloadManager = DownloadManager.shared
    let storage = Storage.shared
    
    @State private var showLaunchSplash: Bool = true
    private let defaultRoomColor = "#00C896"
    
    var body: some Scene {
        WindowGroup {
            ZStack {
                VStack {
                    DownloadHeaderView(downloadManager: downloadManager)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    
                    TabbarView()
                        .environment(\.managedObjectContext, storage.context)
                        .onOpenURL(perform: _handleURL)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                // شاشة البداية بصورتك المتحركة عند فتح التطبيق
                if showLaunchSplash {
                    RoomCustomSplashView()
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                        .zIndex(9999)
                }
            }
            .tint(Color(hex: UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? defaultRoomColor))
            .animation(.smooth, value: downloadManager.manualDownloads.description)
            .animation(.easeInOut(duration: 0.35), value: showLaunchSplash)
            .onReceive(NotificationCenter.default.publisher(for: .heartbeatInvalidHost)) { _ in
                DispatchQueue.main.async {
                    UIAlertController.showAlertWithOk(
                        title: "InvalidHostID",
                        message: .localized("Your pairing file is invalid and is incompatible with your device, please import a valid pairing file.")
                    )
                }
            }
            .onAppear {
                if let style = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")) {
                    UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = style
                }
                
                let activeHex = UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? defaultRoomColor
                UIApplication.topViewController()?.view.window?.tintColor = UIColor(Color(hex: activeHex))
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        showLaunchSplash = false
                    }
                }
            }
        }
    }
    
    private func _handleURL(_ url: URL) {
        if url.scheme == "feather" {
            if url.host == "import-certificate" {
                guard
                    let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                    let queryItems = components.queryItems
                else { return }
                
                func queryValue(_ name: String) -> String? {
                    queryItems.first(where: { $0.name == name })?.value?.removingPercentEncoding
                }
                
                guard
                    let p12Base64 = queryValue("p12"),
                    let provisionBase64 = queryValue("mobileprovision"),
                    let passwordBase64 = queryValue("password"),
                    let passwordData = Data(base64Encoded: passwordBase64),
                    let password = String(data: passwordData, encoding: .utf8)
                else { return }
                
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                
                guard
                    let p12URL = FileManager.default.decodeAndWrite(base64: p12Base64, pathComponent: ".p12"),
                    let provisionURL = FileManager.default.decodeAndWrite(base64: provisionBase64, pathComponent: ".mobileprovision"),
                    FR.checkPasswordForCertificate(for: p12URL, with: password, using: provisionURL)
                else {
                    generator.notificationOccurred(.error)
                    return
                }
                
                FR.handleCertificateFiles(
                    p12URL: p12URL,
                    provisionURL: provisionURL,
                    p12Password: password
                ) { error in
                    if let error = error {
                        UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
                    } else {
                        generator.notificationOccurred(.success)
                    }
                }
                return
            }
            if url.host == "export-certificate" {
                guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
                let queryItems = components.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
                guard let callbackTemplate = queryItems["callback_template"]?.removingPercentEncoding else { return }
                FR.exportCertificateAndOpenUrl(using: callbackTemplate)
            }
            if let fullPath = url.validatedScheme(after: "/source/") {
                FR.handleSource(fullPath) { }
            }
            if let fullPath = url.validatedScheme(after: "/install/"), let downloadURL = URL(string: fullPath) {
                UIAlertController.showAlertWithCancel(
                    title: .localized("Install"),
                    message: .localized("Do you want to download and install this file?") + "\n\n\(downloadURL)",
                    actions: [
                        UIAlertAction(title: .localized("Install"), style: .default) { _ in
                            _ = DownloadManager.shared.startDownload(from: downloadURL)
                        }
                    ]
                )
            }
        } else {
            if url.pathExtension == "ipa" || url.pathExtension == "tipa" {
                if FileManager.default.isFileFromFileProvider(at: url) {
                    guard url.startAccessingSecurityScopedResource() else { return }
                    FR.handlePackageFile(url) { _ in }
                } else {
                    FR.handlePackageFile(url) { _ in }
                }
                return
            }
        }
    }
}

// MARK: - شاشة البداية بصورتك الخاصة مع حركة انسيابية (Animated Splash Image)
struct RoomCustomSplashView: View {
    // ضع رابط صورتك المباشر هنا (مثلاً من GitHub raw) أو ارفعها باسم splash_logo داخل Assets
    private let customSplashImageURL = ""

    @State private var scaleEffectValue: CGFloat = 0.78
    @State private var opacityValue: Double = 0.0
    @State private var floatOffset: CGFloat = 10
    @State private var glowPulse: Bool = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // توهج متحرك خلف صورتك
            Circle()
                .fill(Color.accentColor.opacity(glowPulse ? 0.28 : 0.12))
                .frame(width: 260, height: 260)
                .blur(radius: 45)
                .scaleEffect(glowPulse ? 1.15 : 0.92)

            VStack(spacing: 24) {
                Spacer()

                // عرض صورتك مع حركة تكبير وطفو ناعمة
                Group {
                    if let uiImage = UIImage(named: "splash_logo") {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                    } else if !customSplashImageURL.isEmpty, let url = URL(string: customSplashImageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                            default:
                                fallbackIcon
                            }
                        }
                    } else {
                        fallbackIcon
                    }
                }
                .frame(width: 170, height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .shadow(color: Color.accentColor.opacity(0.35), radius: 24, y: 10)
                .scaleEffect(scaleEffectValue)
                .offset(y: floatOffset)
                .opacity(opacityValue)

                Spacer()

                // مؤشر تحميل سفلي
                VStack(spacing: 10) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Color.accentColor)
                        .scaleEffect(1.15)

                    Text("جاري فتح المتجر...")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                .padding(.bottom, 50)
                .opacity(opacityValue)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.72)) {
                scaleEffectValue = 1.0
                opacityValue = 1.0
                floatOffset = -4
            }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                glowPulse = true
                floatOffset = 4
            }
        }
    }

    private var fallbackIcon: some View {
        FRAppIconView(size: 140)
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        _createPipeline()
        _createDocumentsDirectories()
        ResetView.clearWorkCache()
        _addDefaultCertificates()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    private func _createPipeline() {
        DataLoader.sharedUrlCache.diskCapacity = 0
        let pipeline = ImagePipeline {
            let dataLoader: DataLoader = {
                let config = URLSessionConfiguration.default
                config.urlCache = nil
                return DataLoader(configuration: config)
            }()
            let dataCache = try? DataCache(name: "thewonderofyou.Feather.datacache")
            let imageCache = Nuke.ImageCache()
            dataCache?.sizeLimit = 500 * 1024 * 1024
            imageCache.costLimit = 100 * 1024 * 1024
            $0.dataCache = dataCache
            $0.imageCache = imageCache
            $0.dataLoader = dataLoader
            $0.dataCachePolicy = .automatic
            $0.isStoringPreviewsInMemoryCache = false
        }
        ImagePipeline.shared = pipeline
    }
    private func _createDocumentsDirectories() {
        let fileManager = FileManager.default
        let directories: [URL] = [fileManager.archives, fileManager.certificates, fileManager.signed, fileManager.unsigned]
        for url in directories { try? fileManager.createDirectoryIfNeeded(at: url) }
    }
    private func _addDefaultCertificates() {
        guard UserDefaults.standard.bool(forKey: "feather.didImportDefaultCertificates") == false,
              let signingAssetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil) else { return }
        do {
            let folderContents = try FileManager.default.contentsOfDirectory(at: signingAssetsURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for folderURL in folderContents {
                guard folderURL.hasDirectoryPath else { continue }
                let certName = folderURL.lastPathComponent
                let p12Url = folderURL.appendingPathComponent("cert.p12")
                let provisionUrl = folderURL.appendingPathComponent("cert.mobileprovision")
                let passwordUrl = folderURL.appendingPathComponent("cert.txt")
                guard FileManager.default.fileExists(atPath: p12Url.path),
                      FileManager.default.fileExists(atPath: provisionUrl.path),
                      FileManager.default.fileExists(atPath: passwordUrl.path) else { continue }
                let password = try String(contentsOf: passwordUrl, encoding: .utf8)
                FR.handleCertificateFiles(p12URL: p12Url, provisionURL: provisionUrl, p12Password: password, certificateName: certName, isDefault: true) { _ in }
            }
            UserDefaults.standard.set(true, forKey: "feather.didImportDefaultCertificates")
        } catch { Logger.misc.error("Failed to list signing-assets: \(error)") }
    }
}
