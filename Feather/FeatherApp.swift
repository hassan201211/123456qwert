//
//  FeatherApp.swift
//  feather
//
//  Created by samara on 23.03.2025.
//

import SwiftUI
import UIKit
import AVKit
import AVFoundation
import UserNotifications

@main
struct FeatherApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
	@State private var showSplash = true

	var body: some Scene {
		WindowGroup {
			ZStack {
				TabbarView()
					.environment(\.managedObjectContext, Storage.shared.context)

				if showSplash {
					RoomVideoSplashView(resourceName: "intro", fileExtension: "mp4") {
						withAnimation(.easeOut(duration: 0.35)) {
							showSplash = false
						}
					}
					.ignoresSafeArea()
					.transition(.opacity)
					.zIndex(1000)
				}
			}
			.preferredColorScheme(.dark)
		}
	}
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
	func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		UNUserNotificationCenter.current().delegate = self
		return true
	}

	nonisolated func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification,
		withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
	) {
		completionHandler([.banner, .sound, .badge])
	}
}

final class RoomSplashPlayerViewController: UIViewController {
	var playerLayer: AVPlayerLayer?

	override func viewDidLayoutSubviews() {
		super.viewDidLayoutSubviews()
		playerLayer?.frame = view.bounds
	}
}

struct RoomVideoSplashView: UIViewControllerRepresentable {
	let resourceName: String
	let fileExtension: String
	var onFinished: () -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(onFinished: onFinished)
	}

	func makeUIViewController(context: Context) -> RoomSplashPlayerViewController {
		let controller = RoomSplashPlayerViewController()
		controller.view.backgroundColor = .black

		guard let videoURL = Bundle.main.url(forResource: resourceName, withExtension: fileExtension) else {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
				onFinished()
			}
			return controller
		}

		try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
		try? AVAudioSession.sharedInstance().setActive(true)

		let player = AVPlayer(url: videoURL)
		let playerLayer = AVPlayerLayer(player: player)
		playerLayer.videoGravity = .resizeAspectFill
		playerLayer.frame = controller.view.bounds
		controller.view.layer.addSublayer(playerLayer)
		controller.playerLayer = playerLayer

		context.coordinator.player = player

		NotificationCenter.default.addObserver(
			context.coordinator,
			selector: #selector(Coordinator.playerDidFinish),
			name: .AVPlayerItemDidPlayToEndTime,
			object: player.currentItem
		)

		DispatchQueue.main.asyncAfter(deadline: .now() + 7.0) {
			context.coordinator.completeOnce()
		}

		player.play()
		return controller
	}

	func updateUIViewController(_ uiViewController: RoomSplashPlayerViewController, context: Context) {
		uiViewController.playerLayer?.frame = uiViewController.view.bounds
	}

	final class Coordinator: NSObject {
		var player: AVPlayer?
		private var didComplete = false
		private let onFinished: () -> Void

		init(onFinished: @escaping () -> Void) {
			self.onFinished = onFinished
		}

		@objc func playerDidFinish() {
			completeOnce()
		}

		func completeOnce() {
			guard !didComplete else { return }
			didComplete = true
			DispatchQueue.main.async {
				self.player?.pause()
				self.player = nil
				self.onFinished()
			}
		}

		deinit {
			NotificationCenter.default.removeObserver(self)
		}
	}
}
