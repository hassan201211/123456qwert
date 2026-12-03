//
//  FeatherApp.swift
//  feather
//
//  Created by samara on 23.03.2025.
//

import SwiftUI
import AVKit
import AVFoundation

@main
struct FeatherApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
	let persistenceController = PersistenceController.shared

	@State private var showSplash = true

	var body: some Scene {
		WindowGroup {
			ZStack {
				TabbarView()
					.environment(\.managedObjectContext, persistenceController.container.viewContext)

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

struct RoomVideoSplashView: UIViewControllerRepresentable {
	let resourceName: String
	let fileExtension: String
	var onFinished: () -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(onFinished: onFinished)
	}

	func makeUIViewController(context: Context) -> UIViewController {
		let controller = UIViewController()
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
		playerLayer.frame = UIScreen.main.bounds
		controller.view.layer.addSublayer(playerLayer)

		context.coordinator.player = player
		context.coordinator.playerLayer = playerLayer

		NotificationCenter.default.addObserver(
			context.coordinator,
			selector: #selector(Coordinator.playerDidFinish),
			name: .AVPlayerItemDidPlayToEndTime,
			object: player.currentItem
		)

		// مؤقت أمان في حال تعليق الفيديو لأي سبب حتى لا يبقى التطبيق عالقاً
		DispatchQueue.main.asyncAfter(deadline: .now() + 7.0) {
			context.coordinator.completeOnce()
		}

		player.play()
		return controller
	}

	func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
		context.coordinator.playerLayer?.frame = uiViewController.view.bounds
	}

	final class Coordinator: NSObject {
		var player: AVPlayer?
		var playerLayer: AVPlayerLayer?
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
