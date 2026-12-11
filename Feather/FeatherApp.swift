//
//  FeatherApp.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import AVKit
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
    
    @State private var showLaunchVideo: Bool = true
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
                
                // شاشة البداية بالفيديو من ملفات التطبيق
                if showLaunchVideo {
                    RoomVideoSplashView(resourceName: "intro", fileExtension: "mp4") {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            showLaunchVideo = false
                        }
                    }
                    .transition(.opacity)
                    .zIndex(9999)
                }
            }
            .tint(Color(hex: UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? defaultRoomColor))
            .animation(.smooth, value: downloadManager.manualDownloads.description)
            .animation(.easeInOut(duration: 0.3), value: showLaunchVideo)
            .onReceive(NotificationCenter.default.publisher(for: .heartbeatInvalidHost)) { _ in
                DispatchQueue.main.async {
                    UIAlertController.showAlertWithOk(
                        title: "InvalidHostID",
                        message: .localized("Your pairing file is invalid and is incompatible with your device, please import a valid pairing file.")
                    )
                }
            }
            .onAppear {
                // بدء تحميل التطبيقات وبطاقات «اليوم» والصور فوراً أثناء تشغيل فيديو البداية
                Task { @MainActor in
                    RoomStoreViewModel.shared.preloadOnAppLaunch()
                }
                
                if let style = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")) {
                    UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = style
                }
                
                let activeHex = UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? defaultRoomColor
                UIApplication.topViewController()?.view.window?.tintColor = UIColor(Color(hex: activeHex))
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

// MARK: - مشغل فيديو شاشة البداية من ملف داخل التطبيق
struct RoomVideoSplashView: View {
    let resourceName: String
    let fileExtension: String
    var onFinished: () -> Void

    @State private var player: AVPlayer? = nil
    @State private var didFinish = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                RoomRawVideoLayer(player: player)
                    .ignoresSafeArea()
            }
        }
        .onAppear {
            startPlayback()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    private func startPlayback() {
        guard let videoURL = Bundle.main.url(forResource: resourceName, withExtension: fileExtension) else {
            // إذا لم يُضمّن ملف الفيديو داخل حزمة التطبيق، يدخل للمتجر مباشرة بدون تعليق
            finishOnce()
            return
        }

        let avPlayer = AVPlayer(url: videoURL)
        avPlayer.isMuted = true
        self.player = avPlayer

        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: avPlayer.currentItem,
            queue: .main
        ) { _ in
            finishOnce()
        }

        // مؤقت أمان أقصى 6 ثوانٍ حتى لا يبقى عالقاً في حال حدوث أي خلل في الفيديو
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
            finishOnce()
        }

        avPlayer.play()
    }

    private func finishOnce() {
        guard !didFinish else { return }
        didFinish = true
        player?.pause()
        onFinished()
    }
}

private struct RoomRawVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> UIView {
        let view = PlayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let v = uiView as? PlayerContainerView {
            v.playerLayer.player = player
        }
    }

    private final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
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
