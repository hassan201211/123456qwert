//
//  TabbarView.swift
//  feather
//
//  Created by samara on 23.03.2025.
//

import SwiftUI
import UIKit
import WebKit
import CoreData
import UserNotifications
import NimbleViews
import IDeviceSwift

// MARK: - RoomAPI (ربط مباشر مع لوحة تحكم dr-doom.co.uk)
final class RoomAPI {
	static let shared = RoomAPI()
	let baseURL = "https://dr-doom.co.uk"

	struct AppUpdateResponse: Decodable {
		let hasUpdate: Bool
		let version: String
		let mandatory: Bool
		let notes: String
		let installUrl: String

		enum CodingKeys: String, CodingKey {
			case hasUpdate, has_update, updateAvailable, update_available
			case version, newVersion, new_version
			case mandatory, forceUpdate, force_update, isMandatory
			case notes, message, changelog, body
			case installUrl, install_url, downloadURL, download_url, url, ipa_url
		}

		init(from decoder: Decoder) throws {
			let c = try decoder.container(keyedBy: CodingKeys.self)

			func decodeFlexBool(_ keys: [CodingKeys]) -> Bool? {
				for k in keys {
					if let b = try? c.decode(Bool.self, forKey: k) { return b }
					if let i = try? c.decode(Int.self, forKey: k) { return i != 0 }
					if let s = try? c.decode(String.self, forKey: k) {
						let low = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
						if ["true", "1", "yes"].contains(low) { return true }
						if ["false", "0", "no"].contains(low) { return false }
					}
				}
				return nil
			}

			func decodeFlexString(_ keys: [CodingKeys]) -> String {
				for k in keys {
					if let s = try? c.decode(String.self, forKey: k) {
						let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
						if !trimmed.isEmpty { return trimmed }
					}
					if let i = try? c.decode(Int.self, forKey: k) { return "\(i)" }
					if let d = try? c.decode(Double.self, forKey: k) { return "\(d)" }
				}
				return ""
			}

			self.hasUpdate = decodeFlexBool([.hasUpdate, .has_update, .updateAvailable, .update_available]) ?? false
			self.version = decodeFlexString([.version, .newVersion, .new_version])
			self.mandatory = decodeFlexBool([.mandatory, .forceUpdate, .force_update, .isMandatory]) ?? false
			self.notes = decodeFlexString([.notes, .message, .changelog, .body])
			self.installUrl = decodeFlexString([.installUrl, .install_url, .downloadURL, .download_url, .url, .ipa_url])
		}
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
		let encodedUDID = udid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? udid
		guard let url = URL(string: "\(baseURL)/api/notifications/?udid=\(encodedUDID)") else { return }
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

// MARK: - تنسيق الأرقام (50,000) وكاش الصور السريع والدائم (150MB Disk + 16 اتصال متوازي + Prefetch)
enum RoomNumberFormatter {
	private static let formatter: NumberFormatter = {
		let f = NumberFormatter()
		f.numberStyle = .decimal
		f.locale = Locale(identifier: "en_US")
		return f
	}()

	static func format(_ count: Int) -> String {
		formatter.string(from: NSNumber(value: count)) ?? "\(count)"
	}
}

final class RoomImageCache: @unchecked Sendable {
	static let shared = RoomImageCache()
	private let cache = NSCache<NSString, UIImage>()
	private let session: URLSession

	private init() {
		cache.countLimit = 400
		cache.totalCostLimit = 100 * 1024 * 1024

		let diskCache = URLCache(
			memoryCapacity: 50 * 1024 * 1024,
			diskCapacity: 150 * 1024 * 1024,
			diskPath: "RoomIconDiskCache"
		)
		let config = URLSessionConfiguration.default
		config.urlCache = diskCache
		config.requestCachePolicy = .returnCacheDataElseLoad
		config.httpMaximumConnectionsPerHost = 16
		config.timeoutIntervalForRequest = 15
		self.session = URLSession(configuration: config)
	}

	func cachedImage(for key: String) -> UIImage? {
		let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return nil }
		return cache.object(forKey: trimmed as NSString)
	}

	func loadImage(from urlString: String) async -> UIImage? {
		let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return nil }
		if let existing = cache.object(forKey: trimmed as NSString) {
			return existing
		}
		guard let url = URL(string: trimmed) else { return nil }

		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .returnCacheDataElseLoad
			let (data, _) = try await session.data(for: req)
			if Task.isCancelled { return nil }
			guard let img = UIImage(data: data) else { return nil }
			let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
			cache.setObject(img, forKey: trimmed as NSString, cost: cost)
			return img
		} catch {
			return nil
		}
	}

	// تحميل مسبق لأول التطبيقات بالخلفية حتى تفتح الصور فوراً بدون انتظار
	func prefetch(urls: [String]) {
		let unique = Array(Set(urls.filter { !$0.isEmpty && cachedImage(for: $0) == nil }).prefix(50))
		guard !unique.isEmpty else { return }
		Task.detached(priority: .utility) {
			await withTaskGroup(of: Void.self) { group in
				for urlStr in unique {
					group.addTask {
						_ = await RoomImageCache.shared.loadImage(from: urlStr)
					}
				}
			}
		}
	}
}

// MARK: - مستمع النقر على إشعار التحديث لفتح واجهة التحديث الزرقاء فوراً
final class RoomNotificationDelegateBridge: NSObject, UNUserNotificationCenterDelegate {
	static let shared = RoomNotificationDelegateBridge()
	var onUpdateNotificationTapped: (() -> Void)?

	func installIfNeeded() {
		let center = UNUserNotificationCenter.current()
		if center.delegate == nil {
			center.delegate = self
		}
	}

	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification,
		withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
	) {
		completionHandler([.banner, .sound, .badge])
	}

	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse,
		withCompletionHandler completionHandler: @escaping () -> Void
	) {
		let id = response.notification.request.identifier.lowercased()
		let title = response.notification.request.content.title.lowercased()
		if id.contains("store_update") || title.contains("room") || title.contains("تحديث جديد") {
			DispatchQueue.main.async {
				self.onUpdateNotificationTapped?()
			}
		}
		completionHandler()
	}
}

struct TabbarView: View {
	@State private var selectedTab: TabEnum = TabEnum.defaultTabs.first {
		let k = "\($0) \($0.title)".lowercased()
		return k.contains("اليوم") || k.contains("today") || k.contains("home")
	} ?? TabEnum.defaultTabs.first ?? .sources

	@ObservedObject private var roomStoreVM = RoomStoreViewModel.shared
	@State private var showInstallQueueSheet = false
	@AppStorage("Room.hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = true

	@Environment(\.managedObjectContext) private var viewContext
	@Environment(\.scenePhase) private var scenePhase

	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var signedApps: FetchedResults<Signed>

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>

	private var activeCertificate: CertificatePair? {
		let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		if certificates.indices.contains(storedCert) {
			return certificates[storedCert]
		}
		return certificates.first
	}

	init() {
		Self.applyOptimalInstallDefaults()
	}

	// ضبط السيرفر المحلي الصامت (0) لمنع فتح أي متصفح ويب
	static func applyOptimalInstallDefaults() {
		UserDefaults.standard.set(0, forKey: "Feather.installationMethod")
		UserDefaults.standard.set(0, forKey: "Feather.serverMethod")
		UserDefaults.standard.set(false, forKey: "Feather.ipFix")
	}

	var body: some View {
		ZStack(alignment: .bottom) {
			TabView(selection: $selectedTab) {
				ForEach(TabEnum.defaultTabs, id: \.hashValue) { tab in
					tabContent(for: tab)
						.tabItem {
							Label(tab.title, systemImage: tab.icon)
						}
						.tag(tab)
				}
			}

			if let endpointURL = roomStoreVM.silentWebEndpointURL {
				RoomHiddenWebInstallerView(
					url: endpointURL,
					triggerID: roomStoreVM.silentWebTriggerID
				)
				.frame(width: 1, height: 1)
				.opacity(0.01)
				.allowsHitTesting(false)
			}


			if roomStoreVM.installStage != .idle,
			   roomStoreVM.availableStoreUpdate == nil,
			   hasCompletedOnboarding,
			   let activeApp = roomStoreVM.activeApp {
				RoomFloatingInstallBar(
					app: activeApp,
					viewModel: roomStoreVM,
					onTap: {
						showInstallQueueSheet = true
					},
					onActionTap: {
						roomStoreVM.reopenNativeInstallPrompt()
					}
				)
				.padding(.horizontal, 14)
				.padding(.bottom, 74)
				.transition(.move(edge: .bottom).combined(with: .opacity))
			}

			if !hasCompletedOnboarding && roomStoreVM.availableStoreUpdate == nil {
				RoomWelcomeOnboardingView(viewModel: roomStoreVM) {
					withAnimation(.easeInOut(duration: 0.35)) {
						hasCompletedOnboarding = true
					}
				}
				.transition(.opacity)
				.zIndex(998)
			}

			if let storeUpdate = roomStoreVM.availableStoreUpdate {
				RoomSelfUpdateView(
					updateInfo: storeUpdate,
					viewModel: roomStoreVM,
					certificate: activeCertificate,
					context: viewContext
				)
				.transition(.opacity)
				.zIndex(999)
			}
		}
		.animation(.spring(response: 0.35, dampingFraction: 0.85), value: roomStoreVM.installStage)
		.animation(.easeInOut(duration: 0.25), value: roomStoreVM.availableStoreUpdate)
		.task {
			Self.applyOptimalInstallDefaults()
			RoomNotificationDelegateBridge.shared.installIfNeeded()
			RoomNotificationDelegateBridge.shared.onUpdateNotificationTapped = {
				Task { @MainActor in
					await roomStoreVM.checkForStoreSelfUpdate(forceOpenFallback: true)
				}
			}
			// استيراد الشهادة المحقونة من سيرفر dr-doom.co.uk تلقائياً عند أول تشغيل
			roomStoreVM.autoImportBundledCertificateIfNeeded(existingCertsCount: certificates.count)
			roomStoreVM.configureEnvironment(certificate: activeCertificate, context: viewContext)
			roomStoreVM.syncOwnedFromSigned(signedApps)
			roomStoreVM.requestNotificationPermissionIfNeeded()
			await roomStoreVM.refreshAllFromGitHub(includeSelfUpdate: true)
		}
		.onChange(of: scenePhase) { newPhase in
			if newPhase == .active {
				Task {
					roomStoreVM.rotateAppsAndGamesOrder(stepCount: 5)
					await roomStoreVM.refreshAllFromGitHub(includeSelfUpdate: true)
				}
			}
		}
		.onChange(of: signedApps.count) { _ in
			roomStoreVM.syncOwnedFromSigned(signedApps)
		}
		.onChange(of: certificates.count) { _ in
			roomStoreVM.configureEnvironment(certificate: activeCertificate, context: viewContext)
		}
		.sheet(isPresented: $showInstallQueueSheet) {
			RoomInstallQueueSheet(viewModel: roomStoreVM)
				.presentationDetents([.height(290), .medium])
				.presentationDragIndicator(.visible)
		}
		.alert("تنبيه التثبيت", isPresented: Binding(
			get: { roomStoreVM.errorMessage != nil },
			set: { if !$0 { roomStoreVM.errorMessage = nil } }
		)) {
			Button("حسناً", role: .cancel) {
				roomStoreVM.errorMessage = nil
			}
		} message: {
			Text(roomStoreVM.errorMessage ?? "")
		}
	}

	@ViewBuilder
	private func tabContent(for tab: TabEnum) -> some View {
		let key = "\(tab) \(tab.title)".lowercased()
		if key.contains("اليوم") || key.contains("today") || key.contains("home") {
			RoomTodayView(viewModel: roomStoreVM)
		} else if key.contains("الألعاب") || key.contains("العاب") || key.contains("game") {
			RoomGamesView(viewModel: roomStoreVM)
		} else if key.contains("التطبيقات") || key.contains("library") {
			RoomAppsView(viewModel: roomStoreVM)
		} else if key.contains("المصادر") || key.contains("source") {
			RoomSourcesAndLibraryView(sourcesTab: tab, viewModel: roomStoreVM)
		} else if key.contains("البحث") || key.contains("بحث") || key.contains("search") {
			RoomSearchView(viewModel: roomStoreVM)
		} else {
			TabEnum.view(for: tab)
		}
	}
}

struct RoomCountBadge: View {
	let count: Int
	let label: String

	var body: some View {
		HStack(spacing: 5) {
			Circle()
				.fill(Color.accentColor)
				.frame(width: 6, height: 6)
			Text("\(RoomNumberFormatter.format(count)) \(label)")
				.font(.system(size: 11, weight: .bold, design: .rounded))
				.foregroundStyle(Color.white.opacity(0.88))
		}
		.padding(.horizontal, 10)
		.padding(.vertical, 5)
		.background(Color(white: 0.14))
		.clipShape(Capsule())
		.overlay(
			Capsule()
				.stroke(Color.white.opacity(0.12), lineWidth: 0.7)
		)
	}
}

struct RoomTopHeaderActions: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	var onNotificationsTap: () -> Void
	var onSettingsTap: () -> Void

	var body: some View {
		HStack(spacing: 10) {
			Button(action: onNotificationsTap) {
				ZStack(alignment: .topTrailing) {
					Circle()
						.fill(Color(white: 0.14))
						.frame(width: 42, height: 42)
						.overlay(
							Circle()
								.stroke(Color.white.opacity(0.12), lineWidth: 0.9)
						)
						.overlay(
							Image(systemName: viewModel.unreadNotificationsCount > 0 ? "bell.badge.fill" : "bell.fill")
								.font(.system(size: 17, weight: .semibold))
								.foregroundStyle(viewModel.unreadNotificationsCount > 0 ? Color.accentColor : .white)
						)

					if viewModel.unreadNotificationsCount > 0 {
						Text("\(min(viewModel.unreadNotificationsCount, 99))")
							.font(.system(size: 10, weight: .bold))
							.foregroundStyle(.white)
							.padding(.horizontal, 5)
							.frame(minWidth: 18, minHeight: 18)
							.background(Color.red)
							.clipShape(Capsule())
							.overlay(
								Capsule().stroke(Color.black, lineWidth: 1.5)
							)
							.offset(x: 3, y: -3)
					}
				}
			}
			.buttonStyle(.plain)

			RoomAppIconSettingsButton(action: onSettingsTap)
		}
	}
}

struct RoomAppIconSettingsButton: View {
	var action: () -> Void

	var body: some View {
		Button(action: action) {
			ZStack {
				Circle()
					.fill(Color(white: 0.14))
					.frame(width: 42, height: 42)
					.overlay(
						Circle()
							.stroke(Color.accentColor.opacity(0.35), lineWidth: 1.2)
					)
					.shadow(color: Color.accentColor.opacity(0.18), radius: 8, y: 2)

				FRAppIconView(size: 32)
					.clipShape(Circle())
			}
		}
		.buttonStyle(.plain)
	}
}

struct RoomNotificationCenterView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@Environment(\.dismiss) private var dismiss
	@State private var selectedFilter: String = "all"
	@State private var selectedAppFromNotif: RoomStoreApp? = nil

	private struct FilterTab: Identifiable {
		let id: String
		let title: String
	}

	private let tabs: [FilterTab] = [
		FilterTab(id: "all", title: "الكل"),
		FilterTab(id: "update", title: "تحديثات"),
		FilterTab(id: "new_app", title: "تطبيقات جديدة"),
		FilterTab(id: "news", title: "أخبار وإعلانات")
	]

	private var filteredItems: [RoomStoredNotification] {
		if selectedFilter == "all" {
			return viewModel.notificationFeed
		}
		return viewModel.notificationFeed.filter { $0.category == selectedFilter }
	}

	var body: some View {
		NavigationStack {
			ZStack {
				Color.black.ignoresSafeArea()

				VStack(spacing: 14) {
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 8) {
							ForEach(tabs) { tab in
								let active = (selectedFilter == tab.id)
								Button {
									withAnimation(.easeInOut(duration: 0.2)) {
										selectedFilter = tab.id
									}
								} label: {
									Text(tab.title)
										.font(.caption.bold())
										.padding(.horizontal, 15)
										.padding(.vertical, 8)
										.background(active ? Color.accentColor : Color(white: 0.14))
										.foregroundStyle(active ? .black : .white)
										.clipShape(Capsule())
								}
								.buttonStyle(.plain)
							}
						}
						.padding(.horizontal, 16)
					}
					.padding(.top, 6)

					if filteredItems.isEmpty {
						Spacer()
						VStack(spacing: 12) {
							Circle()
								.fill(Color(white: 0.12))
								.frame(width: 68, height: 68)
								.overlay(
									Image(systemName: "bell.slash")
										.font(.title2)
										.foregroundStyle(.gray)
								)
							Text("لا توجد إشعارات في هذا القسم")
								.font(.headline)
								.foregroundStyle(.white)
							Text("ستظهر هنا تحديثات التطبيقات وأخبار متجر Room باستمرار.")
								.font(.caption)
								.foregroundStyle(.gray)
								.multilineTextAlignment(.center)
								.padding(.horizontal, 36)
						}
						Spacer()
					} else {
						ScrollView(showsIndicators: false) {
							LazyVStack(spacing: 12) {
								ForEach(filteredItems) { item in
									RoomNotificationCardRow(item: item) {
										viewModel.markNotificationRead(item.id)
										if item.id.hasPrefix("store_update_") || item.title.lowercased().contains("تحديث جديد لتطبيق room") {
											dismiss()
											Task {
												await viewModel.checkForStoreSelfUpdate(forceOpenFallback: true)
											}
										} else if let bID = item.relatedBundleId,
												  let matched = viewModel.allApps.first(where: { $0.safeBundleId == bID }) {
											selectedAppFromNotif = matched
										}
									}
								}
							}
							.padding(.horizontal, 16)
							.padding(.bottom, 30)
						}
						.refreshable {
							await viewModel.fetchAdminPanelNotifications()
							viewModel.syncContinuousAppUpdateNotifications()
						}
					}
				}
			}
			.navigationTitle("الإشعارات")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					Button {
						dismiss()
					} label: {
						Circle()
							.fill(Color(white: 0.16))
							.frame(width: 34, height: 34)
							.overlay(
								Image(systemName: "xmark")
									.font(.caption.bold())
									.foregroundStyle(.white)
							)
					}
				}

				ToolbarItem(placement: .topBarTrailing) {
					if !viewModel.notificationFeed.isEmpty {
						Button {
							withAnimation {
								viewModel.markAllNotificationsRead()
							}
						} label: {
							Text("قراءة الكل")
								.font(.caption.bold())
								.foregroundStyle(Color.accentColor)
						}
					}
				}
			}
		}
		.task {
			await viewModel.fetchAdminPanelNotifications()
			viewModel.syncContinuousAppUpdateNotifications()
			viewModel.markAllNotificationsRead()
		}
		.sheet(item: $selectedAppFromNotif) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.environment(\.layoutDirection, .rightToLeft)
		.preferredColorScheme(.dark)
	}
}

private struct RoomNotificationCardRow: View {
	let item: RoomStoredNotification
	var onTap: () -> Void

	private var badgeInfo: (title: String, icon: String, color: Color) {
		switch item.category {
		case "update":
			return ("تحديث تطبيق", "arrow.triangle.2.circlepath.circle.fill", Color.accentColor)
		case "new_app":
			return ("تطبيق جديد", "plus.app.fill", Color.green)
		default:
			return ("إعلان المتجر", "megaphone.fill", Color.orange)
		}
	}

	private var formattedDate: String {
		let f = RelativeDateTimeFormatter()
		f.locale = Locale(identifier: "ar")
		f.unitsStyle = .short
		return f.localizedString(for: item.date, relativeTo: Date())
	}

	var body: some View {
		Button(action: onTap) {
			HStack(alignment: .top, spacing: 12) {
				if let iconStr = item.iconURL, !iconStr.isEmpty {
					RoomAppIconView(urlString: iconStr, size: 46, radius: 12)
				} else {
					RoundedRectangle(cornerRadius: 12, style: .continuous)
						.fill(badgeInfo.color.opacity(0.18))
						.frame(width: 46, height: 46)
						.overlay(
							Image(systemName: badgeInfo.icon)
								.font(.title3)
								.foregroundStyle(badgeInfo.color)
						)
				}

				VStack(alignment: .leading, spacing: 5) {
					HStack(spacing: 6) {
						Text(badgeInfo.title)
							.font(.system(size: 10, weight: .bold))
							.foregroundStyle(badgeInfo.color)
							.padding(.horizontal, 8)
							.padding(.vertical, 3)
							.background(badgeInfo.color.opacity(0.15))
							.clipShape(Capsule())

						Spacer()

						Text(formattedDate)
							.font(.caption2)
							.foregroundStyle(.gray)

						if !item.isRead {
							Circle()
								.fill(Color.accentColor)
								.frame(width: 7, height: 7)
						}
					}

					Text(item.title)
						.font(.subheadline.bold())
						.foregroundStyle(.white)
						.multilineTextAlignment(.leading)

					Text(item.body)
						.font(.caption)
						.foregroundStyle(Color.white.opacity(0.75))
						.lineSpacing(4)
						.multilineTextAlignment(.leading)
				}
			}
			.padding(14)
			.background(Color(white: item.isRead ? 0.10 : 0.14))
			.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
			.overlay(
				RoundedRectangle(cornerRadius: 18, style: .continuous)
					.stroke(item.isRead ? Color.white.opacity(0.06) : Color.accentColor.opacity(0.35), lineWidth: 0.9)
			)
		}
		.buttonStyle(.plain)
	}
}

// MARK: - شاشة الترحيب (3 أشرطة متحركة بأيقونات المتجر مع كاش فوري بدون مربعات فارغة)
struct RoomWelcomeOnboardingView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	var onComplete: () -> Void

	@State private var isPreparing = false

	private struct OnboardingTile: Identifiable, Hashable {
		let id: String
		let url: String
		let fallbackIcon: String
		let color: Color
	}

	private var resolvedIconURLs: [String] {
		if !viewModel.cachedOnboardingIconURLs.isEmpty {
			return viewModel.cachedOnboardingIconURLs
		}
		var result: [String] = []
		var seen = Set<String>()
		for app in viewModel.allApps {
			let u = app.iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
			if !u.isEmpty && seen.insert(u).inserted {
				result.append(u)
				if result.count >= 30 { break }
			}
		}
		return result
	}

	private func tilesForRow(_ rowIndex: Int) -> [OnboardingTile] {
		let palette: [(String, Color)] = [
			("music.note", Color(red: 0.96, green: 0.26, blue: 0.42)),
			("camera.fill", Color(red: 0.88, green: 0.25, blue: 0.58)),
			("play.rectangle.fill", Color(red: 0.92, green: 0.18, blue: 0.18)),
			("gamecontroller.fill", Color(red: 0.95, green: 0.55, blue: 0.15)),
			("sparkles", Color(red: 0.52, green: 0.36, blue: 0.95)),
			("bolt.fill", Color(red: 0.14, green: 0.72, blue: 0.62)),
			("message.fill", Color(red: 0.18, green: 0.78, blue: 0.40)),
			("paintbrush.fill", Color(red: 0.22, green: 0.58, blue: 0.96)),
			("film.fill", Color(red: 0.78, green: 0.30, blue: 0.88)),
			("wand.and.stars", Color(red: 0.96, green: 0.70, blue: 0.16))
		]

		let urls = resolvedIconURLs
		if !urls.isEmpty {
			var rowURLs = urls.enumerated().compactMap { idx, u in
				(idx % 3 == rowIndex) ? u : nil
			}
			if rowURLs.count < 8 {
				var cursor = rowIndex
				while rowURLs.count < 8 {
					rowURLs.append(urls[cursor % urls.count])
					cursor += 1
				}
			}
			let limited = Array(rowURLs.prefix(10))
			return limited.enumerated().map { idx, u in
				let style = palette[(idx + rowIndex * 3) % palette.count]
				return OnboardingTile(id: "\(rowIndex)_\(idx)_\(u)", url: u, fallbackIcon: style.0, color: style.1)
			}
		}

		return (0..<10).map { idx in
			let style = palette[(idx + rowIndex * 3) % palette.count]
			return OnboardingTile(id: "placeholder_\(rowIndex)_\(idx)", url: "", fallbackIcon: style.0, color: style.1)
		}
	}

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			VStack(spacing: 0) {
				Spacer(minLength: 40)

				VStack(spacing: 14) {
					RoomInfiniteIconMarqueeRow(tiles: tilesForRow(0), moveLeft: true, speed: 24)
					RoomInfiniteIconMarqueeRow(tiles: tilesForRow(1), moveLeft: false, speed: 20)
					RoomInfiniteIconMarqueeRow(tiles: tilesForRow(2), moveLeft: true, speed: 27)
				}
				.overlay(
					HStack {
						LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
							.frame(width: 28)
						Spacer()
						LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
							.frame(width: 28)
					}
					.allowsHitTesting(false)
				)

				Spacer(minLength: 36)

				VStack(spacing: 12) {
					Text("كل التطبيقات التي تحبها، في مكان واحد")
						.font(.system(size: 23, weight: .heavy))
						.foregroundStyle(.white)
						.multilineTextAlignment(.center)
						.padding(.horizontal, 24)

					if viewModel.allApps.count > 1 {
						Text("\(RoomNumberFormatter.format(viewModel.allApps.count)) تطبيق ولعبة جاهزة للتثبيت بضغطة واحدة.")
							.font(.subheadline)
							.foregroundStyle(Color.white.opacity(0.75))
							.multilineTextAlignment(.center)
							.padding(.horizontal, 32)
					} else {
						Text("آلاف التطبيقات والألعاب بمميزات كاملة، ثبّتها بضغطة.")
							.font(.subheadline)
							.foregroundStyle(Color.white.opacity(0.68))
							.multilineTextAlignment(.center)
							.padding(.horizontal, 32)
					}
				}

				Spacer(minLength: 32)

				if isPreparing {
					VStack(spacing: 12) {
						ProgressView()
							.progressViewStyle(.circular)
							.tint(.white)
							.scaleEffect(1.25)

						Text("جاري التحقق وتجهيز المتجر...")
							.font(.subheadline.weight(.medium))
							.foregroundStyle(Color.white.opacity(0.75))
					}
					.frame(height: 64)
					.transition(.opacity)
				} else {
					Button {
						startStorePreparation()
					} label: {
						Text("ابدأ")
							.font(.headline.bold())
							.foregroundStyle(.black)
							.frame(width: 170, height: 52)
							.background(Color.white)
							.clipShape(Capsule())
							.shadow(color: .white.opacity(0.18), radius: 12, y: 4)
					}
					.buttonStyle(.plain)
					.frame(height: 64)
					.transition(.opacity)
				}

				Spacer(minLength: 44)
			}
		}
		.environment(\.layoutDirection, .rightToLeft)
		.task {
			viewModel.requestNotificationPermissionIfNeeded()
			if viewModel.allApps.count <= 1 {
				await viewModel.refreshAllFromGitHub(includeSelfUpdate: true)
			}
		}
	}

	private func startStorePreparation() {
		UIImpactFeedbackGenerator(style: .medium).impactOccurred()
		withAnimation(.easeInOut(duration: 0.25)) {
			isPreparing = true
		}

		Task {
			if viewModel.allApps.count <= 1 {
				await viewModel.fetchApps()
			}
			try? await Task.sleep(nanoseconds: 900_000_000)
			await viewModel.fetchStoreConfigFromAdminPanel()
			await viewModel.fetchTodayCardsFromAdminPanel()
			await viewModel.fetchAppsFromAdminAPI()
			await viewModel.checkForStoreSelfUpdate()
			await viewModel.fetchAdminPanelNotifications()
			viewModel.syncContinuousAppUpdateNotifications()
			onComplete()
		}
	}

	private struct RoomInfiniteIconMarqueeRow: View {
		let tiles: [OnboardingTile]
		let moveLeft: Bool
		let speed: Double

		@State private var animateOffset = false

		private var repeatedTiles: [OnboardingTile] {
			tiles + tiles + tiles
		}

		private var singleSetWidth: CGFloat {
			CGFloat(max(1, tiles.count)) * 78.0
		}

		var body: some View {
			GeometryReader { _ in
				HStack(spacing: 14) {
					ForEach(Array(repeatedTiles.enumerated()), id: \.offset) { _, tile in
						RoomAppIconView(
							urlString: tile.url,
							size: 64,
							radius: 16,
							fallbackIcon: tile.fallbackIcon,
							fallbackColor: tile.color
						)
						.overlay(
							RoundedRectangle(cornerRadius: 16, style: .continuous)
								.stroke(Color.white.opacity(0.14), lineWidth: 0.8)
						)
					}
				}
				.fixedSize(horizontal: true, vertical: false)
				.offset(x: animateOffset ? (moveLeft ? -singleSetWidth : 0) : (moveLeft ? 0 : -singleSetWidth))
				.onAppear {
					animateOffset = false
					DispatchQueue.main.async {
						withAnimation(.linear(duration: speed).repeatForever(autoreverses: false)) {
							animateOffset = true
						}
					}
				}
			}
			.frame(height: 66)
			.clipped()
			.environment(\.layoutDirection, .leftToRight)
		}
	}
}

// MARK: - مثبّت صامت بالخلفية يفتح رابط itms-services مباشرة بدون إظهار أي صفحة ويب
struct RoomHiddenWebInstallerView: UIViewRepresentable {
	let url: URL
	let triggerID: UUID

	func makeCoordinator() -> Coordinator {
		Coordinator()
	}

	func makeUIView(context: Context) -> WKWebView {
		let config = WKWebViewConfiguration()
		let webView = WKWebView(frame: .zero, configuration: config)
		webView.navigationDelegate = context.coordinator
		context.coordinator.lastTriggerID = triggerID
		context.coordinator.didOpenItms = false
		webView.load(URLRequest(url: url))
		return webView
	}

	func updateUIView(_ uiView: WKWebView, context: Context) {
		if context.coordinator.lastTriggerID != triggerID {
			context.coordinator.lastTriggerID = triggerID
			context.coordinator.didOpenItms = false
			uiView.load(URLRequest(url: url))
		}
	}

	final class Coordinator: NSObject, WKNavigationDelegate {
		var lastTriggerID: UUID?
		var didOpenItms = false

		func webView(
			_ webView: WKWebView,
			decidePolicyFor navigationAction: WKNavigationAction,
			decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
		) {
			if let targetURL = navigationAction.request.url,
			   let scheme = targetURL.scheme?.lowercased(),
			   scheme == "itms-services" {
				if !didOpenItms {
					didOpenItms = true
					DispatchQueue.main.async {
						UIApplication.shared.open(targetURL)
					}
				}
				decisionHandler(.cancel)
				return
			}
			decisionHandler(.allow)
		}

		func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
			guard !didOpenItms else { return }
			let js = """
			(function() {
				var a = document.querySelector('a[href^="itms-services://"]');
				if (a) return a.href;
				var html = document.documentElement.innerHTML;
				var m = html.match(/itms-services:\\/\\/[^"'\\s<>]+/i);
				return m ? m[0] : '';
			})();
			"""
			webView.evaluateJavaScript(js) { [weak self] result, _ in
				guard let self, !self.didOpenItms,
					  let link = result as? String,
					  !link.isEmpty,
					  let itmsURL = URL(string: link) else { return }
				self.didOpenItms = true
				DispatchQueue.main.async {
					UIApplication.shared.open(itmsURL)
				}
			}
		}
	}
}

// MARK: - واجهة تحديث المتجر (ستايل أزرق احترافي + زر أبيض + شريط نسبة مئوية + إجباري أو لاحقاً)
struct RoomSelfUpdateView: View {
	let updateInfo: RoomStoreUpdateInfo
	@ObservedObject var viewModel: RoomStoreViewModel
	let certificate: CertificatePair?
	let context: NSManagedObjectContext

	@State private var spinGears = false

	private var percentInt: Int {
		Int(min(max(viewModel.storeUpdateProgress * 100, 0), 100))
	}

	var body: some View {
		ZStack {
			LinearGradient(
				colors: [
					Color(red: 0.25, green: 0.64, blue: 0.98),
					Color(red: 0.14, green: 0.55, blue: 0.96),
					Color(red: 0.09, green: 0.48, blue: 0.92)
				],
				startPoint: .top,
				endPoint: .bottom
			)
			.ignoresSafeArea()

			Circle()
				.fill(Color.white.opacity(0.08))
				.frame(width: 420, height: 420)
				.offset(x: -110, y: -260)

			Circle()
				.fill(Color.white.opacity(0.06))
				.frame(width: 340, height: 340)
				.offset(x: 130, y: -150)

			VStack(spacing: 18) {
				Spacer(minLength: 16)

				ZStack {
					Image(systemName: "gearshape.fill")
						.font(.system(size: 54))
						.foregroundStyle(Color(red: 0.08, green: 0.20, blue: 0.42).opacity(0.55))
						.rotationEffect(.degrees(spinGears ? 360 : 0))
						.offset(x: 84, y: -86)

					Image(systemName: "gearshape.fill")
						.font(.system(size: 62))
						.foregroundStyle(Color.white.opacity(0.35))
						.rotationEffect(.degrees(spinGears ? -360 : 0))
						.offset(x: 92, y: -32)

					ForEach(0..<8, id: \.self) { idx in
						Circle()
							.fill(Color(red: 0.07, green: 0.22, blue: 0.45).opacity(0.65))
							.frame(width: 11, height: 11)
							.offset(y: -48)
							.rotationEffect(.degrees(Double(idx) * 28 - 35))
							.offset(x: -82, y: -22)
					}

					RoundedRectangle(cornerRadius: 28, style: .continuous)
						.fill(Color.white)
						.frame(width: 168, height: 270)
						.shadow(color: Color.black.opacity(0.16), radius: 22, y: 12)
						.overlay(
							VStack(spacing: 12) {
								Capsule()
									.fill(Color(red: 0.20, green: 0.58, blue: 0.96))
									.frame(width: 54, height: 8)
									.padding(.top, 6)

								HStack {
									Image(systemName: "line.3.horizontal")
										.font(.caption)
										.foregroundStyle(Color.gray.opacity(0.45))
									Spacer()
									Image(systemName: "house")
										.font(.caption)
										.foregroundStyle(Color.gray.opacity(0.45))
								}
								.padding(.horizontal, 16)

								Spacer()

								ZStack {
									Circle()
										.fill(Color(red: 0.20, green: 0.58, blue: 0.96).opacity(0.14))
										.frame(width: 62, height: 62)

									Image(systemName: viewModel.storeUpdateReadyToPrompt ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
										.font(.system(size: 28, weight: .bold))
										.foregroundStyle(Color(red: 0.14, green: 0.55, blue: 0.96))
										.rotationEffect(.degrees(viewModel.isUpdatingStore && !viewModel.storeUpdateReadyToPrompt && spinGears ? 360 : 0))
								}

								Text("تحديث")
									.font(.system(size: 13, weight: .heavy))
									.foregroundStyle(Color(red: 0.12, green: 0.22, blue: 0.38))

								Capsule()
									.fill(Color.gray.opacity(0.18))
									.frame(width: 105, height: 4)

								Capsule()
									.fill(Color(red: 0.42, green: 0.68, blue: 0.96))
									.frame(width: 82, height: 22)
									.overlay(
										Text("تحديث")
											.font(.system(size: 10, weight: .bold))
											.foregroundStyle(.white)
									)
									.padding(.bottom, 18)
							}
						)

					VStack(spacing: 0) {
						Image(systemName: "leaf.fill")
							.font(.system(size: 26))
							.foregroundStyle(Color(red: 0.12, green: 0.46, blue: 0.85))
						RoundedRectangle(cornerRadius: 4)
							.fill(Color(red: 0.06, green: 0.20, blue: 0.38))
							.frame(width: 28, height: 26)
					}
					.offset(x: -96, y: 108)
				}
				.frame(height: 280)
				.onAppear {
					withAnimation(.linear(duration: 10).repeatForever(autoreverses: false)) {
						spinGears = true
					}
				}

				Text("الإصدار: \(updateInfo.version)")
					.font(.subheadline.bold())
					.foregroundStyle(.white)
					.padding(.horizontal, 18)
					.padding(.vertical, 7)
					.background(Color.white.opacity(0.24))
					.clipShape(Capsule())

				VStack(spacing: 10) {
					Text(updateInfo.title ?? "تحديث جديد متاح")
						.font(.system(size: 30, weight: .heavy))
						.foregroundStyle(.white)
						.multilineTextAlignment(.center)

					Text(updateInfo.message ?? "تحديث جديد للمتجر بمميزات أفضل وحماية أقوى وسرعة في التثبيت")
						.font(.subheadline.weight(.medium))
						.foregroundStyle(Color.white.opacity(0.92))
						.multilineTextAlignment(.center)
						.lineSpacing(6)
						.padding(.horizontal, 28)
				}

				if viewModel.isUpdatingStore {
					VStack(spacing: 10) {
						HStack(spacing: 8) {
							ProgressView()
								.tint(.white)
								.scaleEffect(0.85)

							Text(viewModel.storeUpdateStageText)
								.font(.caption.bold())
								.foregroundStyle(.white)

							Spacer()

							Text("\(percentInt)%")
								.font(.system(.subheadline, design: .monospaced).bold())
								.foregroundStyle(.white)
						}

						GeometryReader { geo in
							ZStack(alignment: .leading) {
								Capsule()
									.fill(Color.white.opacity(0.28))
									.frame(height: 9)

								Capsule()
									.fill(Color.white)
									.frame(width: max(14, geo.size.width * viewModel.storeUpdateProgress), height: 9)
									.animation(.easeOut(duration: 0.25), value: viewModel.storeUpdateProgress)
							}
						}
						.frame(height: 9)
					}
					.padding(14)
					.background(Color.black.opacity(0.18))
					.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
					.overlay(
						RoundedRectangle(cornerRadius: 16, style: .continuous)
							.stroke(Color.white.opacity(0.28), lineWidth: 0.8)
					)
					.padding(.horizontal, 28)
					.transition(.move(edge: .bottom).combined(with: .opacity))
				}

				Button {
					if viewModel.storeUpdateReadyToPrompt {
						viewModel.reopenNativeInstallPrompt()
					} else {
						viewModel.startStoreSelfUpdate(
							info: updateInfo,
							certificate: certificate,
							context: context
						)
					}
				} label: {
					HStack(spacing: 10) {
						if viewModel.isUpdatingStore && !viewModel.storeUpdateReadyToPrompt {
							ProgressView()
								.tint(Color(red: 0.10, green: 0.50, blue: 0.94))
						} else {
							Image(systemName: viewModel.storeUpdateReadyToPrompt ? "checkmark.circle.fill" : "arrow.down.circle.fill")
								.font(.title3)
						}

						Text(viewModel.storeUpdateReadyToPrompt ? "تأكيد التثبيت الآن" : (viewModel.isUpdatingStore ? "جاري التحديث \(percentInt)%..." : "تحديث"))
							.font(.headline.bold())
					}
					.foregroundStyle(Color(red: 0.10, green: 0.48, blue: 0.92))
					.frame(maxWidth: .infinity)
					.frame(height: 54)
					.background(Color.white)
					.clipShape(Capsule())
					.shadow(color: Color.black.opacity(0.18), radius: 14, y: 6)
				}
				.disabled(viewModel.isUpdatingStore && !viewModel.storeUpdateReadyToPrompt)
				.padding(.horizontal, 28)
				.padding(.top, 4)

				Spacer(minLength: 10)

				if updateInfo.forceUpdate != true && !viewModel.isUpdatingStore {
					Button {
						viewModel.availableStoreUpdate = nil
					} label: {
						Text("لاحقاً")
							.font(.subheadline.bold())
							.foregroundStyle(.white.opacity(0.9))
							.padding(.horizontal, 24)
							.padding(.vertical, 8)
							.background(Color.white.opacity(0.16))
							.clipShape(Capsule())
					}
				}
			}
			.padding(.bottom, 26)
		}
		.environment(\.layoutDirection, .rightToLeft)
	}
}

struct RoomSourcesAndLibraryView: View {
	let sourcesTab: TabEnum
	@ObservedObject var viewModel: RoomStoreViewModel
	@State private var selectedSection = 0
	@State private var showSettings = false
	@State private var showNotifications = false

	private var libraryTab: TabEnum {
		TabEnum.defaultTabs.first {
			let k = "\($0) \($0.title)".lowercased()
			return k.contains("التطبيقات") || k.contains("library") || k.contains("المكتبة")
		} ?? sourcesTab
	}

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 10) {
				Picker("", selection: $selectedSection) {
					Text("المصادر").tag(0)
					Text("المكتبة (IPA)").tag(1)
				}
				.pickerStyle(.segmented)

				RoomTopHeaderActions(
					viewModel: viewModel,
					onNotificationsTap: { showNotifications = true },
					onSettingsTap: { showSettings = true }
				)
			}
			.padding(.horizontal)
			.padding(.vertical, 8)
			.background(Color.black)

			if selectedSection == 0 {
				TabEnum.view(for: sourcesTab)
			} else {
				TabEnum.view(for: libraryTab)
			}
		}
		.background(Color.black.ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(isPresented: $showNotifications) {
			RoomNotificationCenterView(viewModel: viewModel)
		}
		.sheet(isPresented: $showSettings) {
			TabEnum.view(for: .settings)
		}
	}
}

// MARK: - نماذج البيانات (تدعم 50,000+ تطبيق بدون توقف عند أي عنصر ناقص)
private struct LossyDecodableArray<Element: Decodable>: Decodable {
	let elements: [Element]

	private struct Dummy: Decodable {}

	init(from decoder: Decoder) throws {
		var container = try decoder.unkeyedContainer()
		var result: [Element] = []
		if let count = container.count {
			result.reserveCapacity(count)
		}
		while !container.isAtEnd {
			if let item = try? container.decode(Element.self) {
				result.append(item)
			} else {
				_ = try? container.decode(Dummy.self)
			}
		}
		self.elements = result
	}
}

private struct RoomScheduledNotifRecord: Codable, Sendable {
	let id: String
	let title: String
	let body: String
	let iconURL: String
	let bundleId: String
	let fireDate: Date
	var addedToFeed: Bool
}

struct RoomStoredNotification: Identifiable, Codable, Equatable, Sendable {
	let id: String
	let title: String
	let body: String
	let category: String
	let date: Date
	var isRead: Bool
	let iconURL: String?
	let relatedBundleId: String?
}

struct RoomStoreUpdateInfo: Codable, Equatable, Sendable {
	let version: String
	let title: String?
	let message: String?
	let downloadURL: String
	let forceUpdate: Bool?
}

struct RoomRemoteStoreConfig: Decodable, Sendable {
	let storeName: String?
	let accentColor: String?
	let primaryColor: String?
	let announcement: String?
	let sections: [String]?

	enum CodingKeys: String, CodingKey {
		case storeName, store_name
		case accentColor, accent_color
		case primaryColor, primary_color
		case announcement, message
		case sections, categories
	}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		self.storeName = (try? c.decode(String.self, forKey: .storeName))
			?? (try? c.decode(String.self, forKey: .store_name))
		self.accentColor = (try? c.decode(String.self, forKey: .accentColor))
			?? (try? c.decode(String.self, forKey: .accent_color))
		self.primaryColor = (try? c.decode(String.self, forKey: .primaryColor))
			?? (try? c.decode(String.self, forKey: .primary_color))
		self.announcement = (try? c.decode(String.self, forKey: .announcement))
			?? (try? c.decode(String.self, forKey: .message))
		self.sections = (try? c.decode([String].self, forKey: .sections))
			?? (try? c.decode([String].self, forKey: .categories))
	}
}

struct RoomStoreApp: Identifiable, Codable, Hashable, Sendable {
	let id: String
	let name: String
	let subtitle: String
	let description: String?
	let category: String
	let subCategory: String
	let featured: Bool?
	let featuredTitle: String?
	let featuredSubtitle: String?
	let version: String
	let size: String
	let minIOS: String?
	let updatedAt: String?
	let downloads: String?
	let languages: String?
	let bundleId: String?
	let iconURL: String
	let bannerURL: String?
	let screenshotURLs: [String]
	let downloadURL: String

	enum CodingKeys: String, CodingKey {
		case name, title, subtitle, type, bundleID, bundleIdentifier, bundle_id
		case version, versionDate, fullDate
		case size, down, downloadURL, download_url, ipa_url, localizedDescription
		case icon, iconURL, icon_url
		case banner, bannerURL, banner_url, image
		case screenshotURLs, screenshots, screenshot, images, previews
		case category, subCategory, sub_category, badge
	}

	init(
		id: String,
		name: String,
		subtitle: String,
		description: String? = nil,
		category: String = "apps",
		subCategory: String = "tools",
		featured: Bool? = nil,
		featuredTitle: String? = nil,
		featuredSubtitle: String? = nil,
		version: String,
		size: String,
		minIOS: String? = "iOS 15.0+",
		updatedAt: String? = "حديثاً",
		downloads: String? = "1.2K",
		languages: String? = "العربية",
		bundleId: String? = nil,
		iconURL: String,
		bannerURL: String? = nil,
		screenshotURLs: [String] = [],
		downloadURL: String
	) {
		self.id = id
		self.name = name
		self.subtitle = subtitle
		self.description = description
		self.category = category
		self.subCategory = subCategory
		self.featured = featured
		self.featuredTitle = featuredTitle
		self.featuredSubtitle = featuredSubtitle
		self.version = version
		self.size = size
		self.minIOS = minIOS
		self.updatedAt = updatedAt
		self.downloads = downloads
		self.languages = languages
		self.bundleId = bundleId
		self.iconURL = iconURL
		self.bannerURL = bannerURL
		self.screenshotURLs = screenshotURLs
		self.downloadURL = downloadURL
	}

	private static func localizeModDescription(_ raw: String) -> String {
		let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if lower.contains("subscription unlocked") {
			return "نسخة معدلة • الاشتراك المدفوع مفتوح بالكامل"
		} else if lower.contains("premium") {
			return "نسخة معدلة • جميع مزايا البريميوم مفعلة"
		} else if lower.contains("pro") {
			return "نسخة معدلة • نسخة البرو الاحترافية مفعلة"
		} else if lower.contains("plus") {
			return "نسخة معدلة • مزايا بلس الإضافية مفعلة"
		} else if lower.contains("gold") {
			return "نسخة معدلة • العضوية الذهبية مفعلة"
		} else if lower.contains("vip") {
			return "نسخة معدلة • عضوية VIP مفعلة"
		} else if raw.isEmpty {
			return "نسخة معدلة ومفتوحة المزايا"
		}
		return raw
	}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)

		let rawBundle = (try? c.decode(String.self, forKey: .bundleIdentifier))
			?? (try? c.decode(String.self, forKey: .bundleID))
			?? (try? c.decode(String.self, forKey: .bundle_id))
			?? UUID().uuidString

		let rawName = ((try? c.decode(String.self, forKey: .name))
			?? (try? c.decode(String.self, forKey: .title)))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let resolvedName = rawName.isEmpty ? (rawBundle.components(separatedBy: ".").last ?? "تطبيق معدل") : rawName

		let rawVersion: String
		if let vStr = try? c.decode(String.self, forKey: .version) {
			rawVersion = vStr
		} else if let vInt = try? c.decode(Int.self, forKey: .version) {
			rawVersion = "\(vInt)"
		} else if let vDbl = try? c.decode(Double.self, forKey: .version) {
			rawVersion = "\(vDbl)"
		} else {
			rawVersion = "1.0"
		}

		let rawDate = (try? c.decode(String.self, forKey: .versionDate)) ?? "حديثاً"
		let rawFullDate = (try? c.decode(String.self, forKey: .fullDate)) ?? rawVersion

		let d1 = try? c.decode(String.self, forKey: .downloadURL)
		let d2 = try? c.decode(String.self, forKey: .down)
		let d3 = try? c.decode(String.self, forKey: .download_url)
		let d4 = try? c.decode(String.self, forKey: .ipa_url)
		let resolvedDownload = d1 ?? d2 ?? d3 ?? d4 ?? ""

		self.id = "\(rawBundle)_\(rawVersion)_\(rawFullDate)_\(resolvedDownload.hashValue)"
		self.name = resolvedName
		self.bundleId = rawBundle
		self.version = rawVersion
		self.updatedAt = rawDate
		self.downloadURL = resolvedDownload

		let rawDesc = (try? c.decode(String.self, forKey: .localizedDescription))
			?? (try? c.decode(String.self, forKey: .subtitle))
			?? ""
		let arabicDesc = Self.localizeModDescription(rawDesc)
		self.subtitle = arabicDesc
		self.description = "\(arabicDesc) • الإصدار \(rawVersion) (آخر تحديث \(rawDate)). جاهز للتثبيت المباشر بدون قيود."

		if let byteSize = try? c.decode(Int64.self, forKey: .size), byteSize > 0 {
			let formatter = ByteCountFormatter()
			formatter.allowedUnits = [.useMB, .useGB]
			formatter.countStyle = .file
			self.size = formatter.string(fromByteCount: byteSize)
		} else if let dblSize = try? c.decode(Double.self, forKey: .size), dblSize > 0 {
			let formatter = ByteCountFormatter()
			formatter.allowedUnits = [.useMB, .useGB]
			formatter.countStyle = .file
			self.size = formatter.string(fromByteCount: Int64(dblSize))
		} else if let strSize = try? c.decode(String.self, forKey: .size) {
			let cleaned = strSize.trimmingCharacters(in: .whitespacesAndNewlines)
			self.size = (cleaned.isEmpty || cleaned == "0" || cleaned.hasPrefix("0 ")) ? "متوفر" : cleaned
		} else {
			self.size = "متوفر"
		}

		let appType: Int
		if let tInt = try? c.decode(Int.self, forKey: .type) {
			appType = tInt
		} else if let tStr = try? c.decode(String.self, forKey: .type), let parsed = Int(tStr) {
			appType = parsed
		} else {
			appType = 1
		}

		let explicitCategory = (try? c.decode(String.self, forKey: .category))?.lowercased()
		let explicitSubCategory = ((try? c.decode(String.self, forKey: .subCategory))
			?? (try? c.decode(String.self, forKey: .sub_category)))?.lowercased()

		let lower = "\(resolvedName) \(rawBundle)".lowercased()

		let gameKeywords = ["game", "piano", "gta", "minecraft", "8ball", "pool", "sudoku", "wordscape", "guesser", "elevate", "chess", "roblox", "pubg", "simcity"]
		let socialKeywords = ["insta", "tiktok", "musically", "snap", "telegram", "swiftgram", "locket", "purestatus", "wa.", "whatsapp", "unfold", "mojo", "inpreview", "social", "vibes"]
		let mediaKeywords = ["photo", "camera", "video", "picsart", "inshot", "vsco", "lightroom", "lrmobile", "epik", "polish", "dazz", "proccd", "remini", "videoleap", "premiere", "kinemaster", "vlog", "lut", "infuse", "b612", "soda", "foodie", "peachy", "prequel", "bazaart", "facetune"]
		let designKeywords = ["notability", "collanote", "goodnotes", "alight", "fresco", "sketch", "draw", "pixel", "color", "mockup", "animock", "scrl", "canva", "noteplan", "drafts"]

		let isGame = (explicitCategory == "games") || (appType == 2) || gameKeywords.contains(where: { lower.contains($0) })
		self.category = isGame ? "games" : "apps"

		if let sub = explicitSubCategory, !sub.isEmpty {
			self.subCategory = sub
		} else if isGame {
			self.subCategory = "games"
		} else if socialKeywords.contains(where: { lower.contains($0) }) {
			self.subCategory = "social"
		} else if mediaKeywords.contains(where: { lower.contains($0) }) {
			self.subCategory = "media"
		} else if designKeywords.contains(where: { lower.contains($0) }) {
			self.subCategory = "design"
		} else {
			self.subCategory = "tools"
		}

		self.iconURL = (try? c.decode(String.self, forKey: .iconURL))
			?? (try? c.decode(String.self, forKey: .icon_url))
			?? (try? c.decode(String.self, forKey: .icon))
			?? ""

		let s1 = try? c.decode([String].self, forKey: .screenshotURLs)
		let s2 = try? c.decode([String].self, forKey: .screenshots)
		let s3 = try? c.decode([String].self, forKey: .screenshot)
		let s4 = try? c.decode([String].self, forKey: .images)
		let s5 = try? c.decode([String].self, forKey: .previews)
		let decodedScreenshots: [String] = s1 ?? s2 ?? s3 ?? s4 ?? s5 ?? []
		self.screenshotURLs = decodedScreenshots.filter { !$0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty }

		let b1 = try? c.decode(String.self, forKey: .bannerURL)
		let b2 = try? c.decode(String.self, forKey: .banner_url)
		let b3 = try? c.decode(String.self, forKey: .banner)
		let b4 = try? c.decode(String.self, forKey: .image)
		let decodedBanner = b1 ?? b2 ?? b3 ?? b4 ?? self.screenshotURLs.first
		self.bannerURL = (decodedBanner?.isEmpty == false) ? decodedBanner : self.iconURL

		let customCardTitle = (try? c.decode(String.self, forKey: .title))?.trimmingCharacters(in: .whitespacesAndNewlines)
		let customCardSub = (try? c.decode(String.self, forKey: .subtitle))?.trimmingCharacters(in: .whitespacesAndNewlines)

		self.featured = nil
		self.featuredTitle = (customCardTitle?.isEmpty == false) ? customCardTitle : resolvedName
		self.featuredSubtitle = (customCardSub?.isEmpty == false) ? customCardSub : arabicDesc
		self.minIOS = "iOS 15.0+"
		self.downloads = "1.2K"
		self.languages = "متعدد اللغات"
	}

	func encode(to encoder: Encoder) throws {
		var c = encoder.container(keyedBy: CodingKeys.self)
		try c.encode(name, forKey: .name)
		try c.encodeIfPresent(bundleId, forKey: .bundleIdentifier)
		try c.encode(version, forKey: .version)
		try c.encodeIfPresent(updatedAt, forKey: .versionDate)
		try c.encode(subtitle, forKey: .localizedDescription)
		try c.encode(iconURL, forKey: .iconURL)
		try c.encodeIfPresent(bannerURL, forKey: .bannerURL)
		try c.encode(screenshotURLs, forKey: .screenshotURLs)
		try c.encode(downloadURL, forKey: .downloadURL)
	}

	var hasDistinctBanner: Bool {
		guard let b = bannerURL, !b.isEmpty else { return false }
		return b != iconURL
	}

	var safeDescription: String {
		description ?? "نسخة معدلة ومحدثة جاهزة للتثبيت المباشر على جهازك بدون قيود."
	}
	var safeMinIOS: String { minIOS ?? "iOS 15.0+" }
	var safeUpdatedAt: String { updatedAt ?? "حديثاً" }
	var safeDownloads: String { downloads ?? "1.2K" }
	var safeLanguages: String { languages ?? "العربية" }
	var safeBundleId: String { bundleId ?? "com.room.\(id)" }
}

private struct LimitedLossyDecodableArray<Element: Decodable>: Decodable {
	let elements: [Element]

	private struct Dummy: Decodable {}

	init(from decoder: Decoder) throws {
		var container = try decoder.unkeyedContainer()
		var result: [Element] = []
		result.reserveCapacity(1000)
		while !container.isAtEnd && result.count < 1000 {
			if let item = try? container.decode(Element.self) {
				result.append(item)
			} else {
				_ = try? container.decode(Dummy.self)
			}
		}
		self.elements = result
	}
}

struct RoomStoreRepo: Decodable, Sendable {
	let name: String?
	let apps: [RoomStoreApp]

	enum CodingKeys: String, CodingKey {
		case name, apps
	}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		self.name = try? c.decode(String.self, forKey: .name)
		let lossy = try c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .apps)
		self.apps = lossy.elements
	}
}

private struct RoomFlexibleAppsEnvelope: Decodable, Sendable {
	let apps: [RoomStoreApp]

	enum CodingKeys: String, CodingKey {
		case apps, cards, today, results, items, data
	}

	init(from decoder: Decoder) throws {
		if let direct = try? LossyDecodableArray<RoomStoreApp>(from: decoder) {
			self.apps = direct.elements
			return
		}
		let c = try decoder.container(keyedBy: CodingKeys.self)
		if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .apps) {
			self.apps = a.elements
		} else if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .cards) {
			self.apps = a.elements
		} else if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .today) {
			self.apps = a.elements
		} else if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .results) {
			self.apps = a.elements
		} else if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .items) {
			self.apps = a.elements
		} else if let a = try? c.decode(LossyDecodableArray<RoomStoreApp>.self, forKey: .data) {
			self.apps = a.elements
		} else {
			self.apps = []
		}
	}
}

struct RoomAdminNotificationItem: Codable, Identifiable, Sendable {
	let id: String
	let title: String
	let body: String
	let type: String?
	let iconURL: String?
	let bundleId: String?
}

private struct ITunesLookupResponse: Decodable {
	struct Item: Decodable {
		let screenshotUrls: [String]?
		let ipadScreenshotUrls: [String]?
	}
	let results: [Item]
}

private struct ParsedRepoPayload: Sendable {
	let allApps: [RoomStoreApp]
	let appsList: [RoomStoreApp]
	let gamesList: [RoomStoreApp]
	let todayFeatured: [RoomStoreApp]
	let appsBySubCategory: [String: [RoomStoreApp]]
	let onboardingIconURLs: [String]
}

final class RoomIPADownloader: NSObject, URLSessionDownloadDelegate {
	private var session: URLSession?
	private var task: URLSessionDownloadTask?
	private let onProgress: (Double) -> Void
	private let onCompletion: (Result<URL, Error>) -> Void

	init(onProgress: @escaping (Double) -> Void, onCompletion: @escaping (Result<URL, Error>) -> Void) {
		self.onProgress = onProgress
		self.onCompletion = onCompletion
		super.init()
		let config = URLSessionConfiguration.default
		config.waitsForConnectivity = true
		config.timeoutIntervalForRequest = 120
		config.timeoutIntervalForResource = 1800
		self.session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
	}

	func start(url: URL) {
		let downloadTask = session?.downloadTask(with: url)
		self.task = downloadTask
		downloadTask?.resume()
	}

	func cancel() {
		task?.cancel()
		session?.invalidateAndCancel()
	}

	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
		guard totalBytesExpectedToWrite > 0 else { return }
		let ratio = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
		onProgress(min(max(ratio, 0.0), 1.0))
	}

	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
		do {
			let destURL = FileManager.default.temporaryDirectory.appendingPathComponent("Room_\(UUID().uuidString).ipa")
			if FileManager.default.fileExists(atPath: destURL.path) {
				try FileManager.default.removeItem(at: destURL)
			}
			try FileManager.default.moveItem(at: location, to: destURL)
			onCompletion(.success(destURL))
		} catch {
			onCompletion(.failure(error))
		}
		session.finishTasksAndInvalidate()
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		if let error {
			onCompletion(.failure(error))
			session.finishTasksAndInvalidate()
		}
	}
}

@MainActor
class RoomStoreViewModel: ObservableObject {
	static let shared = RoomStoreViewModel()

	enum InstallStage: Equatable {
		case idle
		case downloading
		case signing
		case installing
		case installed
	}

	@Published var allApps: [RoomStoreApp] = []
	@Published var appsList: [RoomStoreApp] = []
	@Published var gamesList: [RoomStoreApp] = []
	@Published var todayFeatured: [RoomStoreApp] = []
	@Published var appsBySubCategory: [String: [RoomStoreApp]] = [:]
	@Published var remoteStoreConfig: RoomRemoteStoreConfig? = nil

	@Published var favoriteIDs: Set<String> = []
	@Published var ownedKeys: Set<String> = []
	@Published var installedVersionsByKey: [String: String] = [:]
	@Published var fetchedScreenshotsByBundle: [String: [String]] = [:]
	@Published var notificationFeed: [RoomStoredNotification] = []
	@Published var cachedOnboardingIconURLs: [String] = []
	@Published var isLoading = false

	@Published var activeApp: RoomStoreApp? = nil
	@Published var queuedApps: [RoomStoreApp] = []
	@Published var installStage: InstallStage = .idle
	@Published var progressValue: Double = 0.0
	@Published var errorMessage: String? = nil

	@Published var availableStoreUpdate: RoomStoreUpdateInfo? = nil
	@Published var isUpdatingStore: Bool = false
	@Published var storeUpdateProgress: Double = 0.0
	@Published var storeUpdateStageText: String = "جاري التحديث..."
	@Published var storeUpdateReadyToPrompt: Bool = false

	@Published var silentWebEndpointURL: URL? = nil
	@Published var silentWebTriggerID = UUID()
	private var lastItmsURL: URL? = nil

	private var storedCertificate: CertificatePair? = nil
	private var storedContext: NSManagedObjectContext? = nil

	private var activeDownloader: RoomIPADownloader? = nil
	private var storeUpdateDownloader: RoomIPADownloader? = nil
	private var progressTimer: Timer? = nil
	private var storeUpdateTimer: Timer? = nil
	private var rotationTimer: Timer? = nil
	private var installMonitorTask: Task<Void, Never>? = nil
	private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
	private var didAskNotifPermission = false
	private var isFetchingApps = false
	private var hasCustomTodayCardsFromPanel = false
	private var panelPinnedIDs: Set<String> = []

	private var activeStatusVM: InstallerStatusViewModel? = nil
	private var activeServerInstaller: ServerInstaller? = nil

	private let ownedStorageKey = "Room.ownedAppKeys"
	private let installedVersionsStorageKey = "Room.installedAppVersions"
	private let lastKnownCountKey = "Room.lastKnownAppCount"
	private let seenAdminNotifsKey = "Room.seenAdminNotifIDs"
	private let feedStorageKey = "Room.savedNotificationFeedV4"
	private let cachedIconsStorageKey = "Room.cachedOnboardingIcons"
	private let continuousNotifFileName = "Room_continuous_updates_queue.json"
	private let appsDiskCacheFileName = "Room_apps_1000_cache.json"
	private let todayDiskCacheFileName = "Room_today_cards_cache.json"
	private var didTriggerInitialPreload = false

	// MARK: - روابط لوحة تحكم dr-doom.co.uk + رابط التوقيع على سيرفرك
	private let adminBaseURL = "https://dr-doom.co.uk"
	private let adminUnifiedRepoURL = "https://dr-doom.co.uk/apps.json"
	private let adminNotificationsURL = "https://dr-doom.co.uk/notifications_api.php"
	private let adminStoreConfigURL = "https://dr-doom.co.uk/api/app-config/"
	private let adminTodayCardsURL = "https://dr-doom.co.uk/api/today/"
	private let adminAppsListURL = "https://dr-doom.co.uk/api/apps/"
	private let adminAppUpdateURL = "https://dr-doom.co.uk/api/app-update/"
	private let adminUDIDNotificationsURL = "https://dr-doom.co.uk/api/notifications/"
	private let adminRegisterPushURL = "https://dr-doom.co.uk/api/register-push/"
	private let adminSignURL = "https://dr-doom.co.uk/api/sign/"

	private let defaultRepoURL = "https://raw.githubusercontent.com/hassan201211/123456qwert/refs/heads/main/apps.json"
	private let storeSelfUpdateURL = "https://raw.githubusercontent.com/hassan201211/123456qwert/refs/heads/main/update.json"
	private let githubNotificationsURL = "https://raw.githubusercontent.com/hassan201211/123456qwert/refs/heads/main/notifications.json"

	var resolvedDeviceUDID: String {
		let defaults = UserDefaults.standard
		for key in ["Room.deviceUDID", "device_udid", "udid", "UDID"] {
			if let val = defaults.string(forKey: key)?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
				return val
			}
		}
		return UIDevice.current.identifierForVendor?.uuidString ?? ""
	}

	var unreadNotificationsCount: Int {
		notificationFeed.filter { !$0.isRead }.count
	}

	init() {
		if let saved = UserDefaults.standard.array(forKey: ownedStorageKey) as? [String] {
			self.ownedKeys = Set(saved)
		}
		if let savedVers = UserDefaults.standard.dictionary(forKey: installedVersionsStorageKey) as? [String: String] {
			self.installedVersionsByKey = savedVers
		}
		if let savedIcons = UserDefaults.standard.stringArray(forKey: cachedIconsStorageKey) {
			self.cachedOnboardingIconURLs = savedIcons
		}
		UserDefaults.standard.removeObject(forKey: "Room.knownAppVersions")
		loadNotificationFeed()
		loadAppsFromDiskCacheImmediately()
		startPeriodicRotationTimer()
	}

	// استدعِ هذه الدالة داخل شاشة رائد الفضاء (Splash Screen) ليتم تحميل التطبيقات والصور قبل فتح الواجهة
	func preloadOnAppLaunch() {
		guard !didTriggerInitialPreload else { return }
		didTriggerInitialPreload = true
		Task {
			await refreshAllFromGitHub(includeSelfUpdate: true)
		}
	}

	private func cacheFileURL(_ name: String) -> URL? {
		FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(name)
	}

	private func saveAppsToDiskCache(apps: [RoomStoreApp], today: [RoomStoreApp]) {
		let appsSlice = Array(apps.prefix(1000))
		let todaySlice = Array(today.prefix(15))
		let appsURL = cacheFileURL(appsDiskCacheFileName)
		let todayURL = cacheFileURL(todayDiskCacheFileName)
		Task.detached(priority: .utility) {
			if let appsURL, let data = try? JSONEncoder().encode(appsSlice) {
				try? data.write(to: appsURL, options: .atomic)
			}
			if let todayURL, !todaySlice.isEmpty, let tData = try? JSONEncoder().encode(todaySlice) {
				try? tData.write(to: todayURL, options: .atomic)
			}
		}
	}

	private func loadAppsFromDiskCacheImmediately() {
		if let todayURL = cacheFileURL(todayDiskCacheFileName),
		   let tData = try? Data(contentsOf: todayURL),
		   let cachedToday = try? JSONDecoder().decode([RoomStoreApp].self, from: tData),
		   !cachedToday.isEmpty {
			self.todayFeatured = cachedToday
			let urls = cachedToday.flatMap { [$0.iconURL, $0.bannerURL ?? ""] }
			RoomImageCache.shared.prefetch(urls: urls)
		}

		if let appsURL = cacheFileURL(appsDiskCacheFileName),
		   let data = try? Data(contentsOf: appsURL),
		   let cachedApps = try? JSONDecoder().decode([RoomStoreApp].self, from: data),
		   !cachedApps.isEmpty {
			var appsBucket: [RoomStoreApp] = []
			var gamesBucket: [RoomStoreApp] = []
			var subBuckets: [String: [RoomStoreApp]] = [:]
			var preferredToday: [RoomStoreApp] = []
			var fallbackToday: [RoomStoreApp] = []

			for app in cachedApps.prefix(1000) {
				if app.category == "games" {
					gamesBucket.append(app)
				} else {
					appsBucket.append(app)
					subBuckets[app.subCategory, default: []].append(app)
				}
				if preferredToday.count < 10 && (app.subCategory == "social" || app.subCategory == "media") {
					preferredToday.append(app)
				} else if fallbackToday.count < 10 {
					fallbackToday.append(app)
				}
			}

			self.allApps = Array(cachedApps.prefix(1000))
			self.appsList = appsBucket
			self.gamesList = gamesBucket
			self.appsBySubCategory = subBuckets
			if self.todayFeatured.isEmpty {
				self.todayFeatured = Array((preferredToday + fallbackToday).prefix(10))
			}

			let preloadURLs = (self.todayFeatured.prefix(10).flatMap { [$0.iconURL, $0.bannerURL ?? ""] })
				+ self.appsList.prefix(25).map(\.iconURL)
				+ self.gamesList.prefix(15).map(\.iconURL)
			RoomImageCache.shared.prefetch(urls: preloadURLs)
		}
	}

	// MARK: - استيراد الشهادة المحقونة من سيرفر dr-doom.co.uk تلقائياً عند أول تشغيل
	func autoImportBundledCertificateIfNeeded(existingCertsCount: Int) {
		guard let p12URL = Bundle.main.url(forResource: "cert", withExtension: "p12", subdirectory: "RoomCert"),
			  let provURL = Bundle.main.url(forResource: "profile", withExtension: "mobileprovision", subdirectory: "RoomCert")
				?? Bundle.main.url(forResource: "cert", withExtension: "mobileprovision", subdirectory: "RoomCert") else {
			return
		}

		var password = ""
		var nickname = "شهادة Room"

		if let metaURL = Bundle.main.url(forResource: "room_cert", withExtension: "json", subdirectory: "RoomCert")
			?? Bundle.main.url(forResource: "cert", withExtension: "json", subdirectory: "RoomCert"),
		   let data = try? Data(contentsOf: metaURL),
		   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {

			for key in ["password", "p12_password", "pass", "cert_password"] {
				if let val = json[key] as? String, !val.isEmpty {
					password = val
					break
				}
			}
			for key in ["nickname", "name", "label", "cert_name"] {
				if let val = json[key] as? String, !val.isEmpty {
					nickname = val
					break
				}
			}
			for key in ["udid", "device_udid", "UDID"] {
				if let val = json[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					UserDefaults.standard.set(val.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "Room.deviceUDID")
					break
				}
			}
		}

		let importedFlagKey = "Room.didAutoImportBundledCert_\(password.hashValue)"
		if UserDefaults.standard.bool(forKey: importedFlagKey) && existingCertsCount > 0 {
			return
		}

		FR.handleCertificateFiles(
			p12URL: p12URL,
			provisionURL: provURL,
			p12Password: password,
			certificateName: nickname
		) { error in
			DispatchQueue.main.async {
				if error == nil {
					UserDefaults.standard.set(true, forKey: importedFlagKey)
					UserDefaults.standard.set(0, forKey: "feather.selectedCert")
				}
			}
		}
	}

	private func startPeriodicRotationTimer() {
		rotationTimer?.invalidate()
		rotationTimer = Timer.scheduledTimer(withTimeInterval: 35.0, repeats: true) { [weak self] _ in
			Task { @MainActor in
				self?.rotateAppsAndGamesOrder(stepCount: 3)
			}
		}
	}

	private func rotateSingleList(_ list: inout [RoomStoreApp], stepCount: Int) {
		let pinned = list.filter { panelPinnedIDs.contains($0.id) }
		var rest = list.filter { !panelPinnedIDs.contains($0.id) }
		guard rest.count > 1 else {
			list = pinned + rest
			return
		}
		let moves = min(max(1, stepCount), rest.count - 1)
		for _ in 0..<moves {
			let lastItem = rest.removeLast()
			rest.insert(lastItem, at: 0)
		}
		list = pinned + rest
	}

	// تبديل أماكن التطبيقات والألعاب فقط مع إبقاء بطاقات «اليوم» ثابتة دون تغيير أفتاراتها
	func rotateAppsAndGamesOrder(stepCount: Int = 3) {
		rotateSingleList(&appsList, stepCount: stepCount)
		rotateSingleList(&gamesList, stepCount: stepCount)
		for (key, var bucket) in appsBySubCategory {
			rotateSingleList(&bucket, stepCount: stepCount)
			appsBySubCategory[key] = bucket
		}
	}

	func apps(forSubCategory filter: String) -> [RoomStoreApp] {
		if filter == "all" { return appsList }
		return appsBySubCategory[filter] ?? []
	}

	func apps(forBrowseCategoryKey key: String) -> [RoomStoreApp] {
		switch key {
		case "apps": return appsList
		case "games": return gamesList
		default: return appsBySubCategory[key] ?? []
		}
	}

	func requestNotificationPermissionIfNeeded() {
		guard !didAskNotifPermission else { return }
		didAskNotifPermission = true
		UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
			Task { @MainActor [weak self] in
				UserDefaults.standard.set(granted, forKey: "Room.notifEnabled")
				if granted {
					self?.syncContinuousAppUpdateNotifications()
				}
			}
		}
	}

	func refreshAllFromGitHub(includeSelfUpdate: Bool = true) async {
		registerDevicePushTokenIfPossible()
		async let t1: Void = fetchTodayCardsFromAdminPanel()
		async let t2: Void = fetchApps()
		async let t3: Void = fetchAppsFromAdminAPI()
		async let t4: Void = fetchStoreConfigFromAdminPanel()
		async let t5: Void = fetchAdminPanelNotifications()
		_ = await (t1, t2, t3, t4, t5)
		syncContinuousAppUpdateNotifications()
		if includeSelfUpdate {
			await checkForStoreSelfUpdate()
		}
	}

	func registerDevicePushTokenIfPossible(oneSignalId: String? = nil) {
		let defaults = UserDefaults.standard
		let udid = resolvedDeviceUDID
		let token = oneSignalId
			?? defaults.string(forKey: "Room.oneSignalPlayerId")
			?? defaults.string(forKey: "onesignal_id")
			?? defaults.string(forKey: "push_token")
			?? ""

		guard !udid.isEmpty, !token.isEmpty else { return }
		RoomAPI.shared.registerPush(udid: udid, oneSignalId: token)
	}

	func fetchStoreConfigFromAdminPanel() async {
		guard let url = URL(string: "\(adminStoreConfigURL)?t=\(Int(Date().timeIntervalSince1970))") else { return }
		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let config = try JSONDecoder().decode(RoomRemoteStoreConfig.self, from: data)
			self.remoteStoreConfig = config
		} catch {
		}
	}

	func fetchTodayCardsFromAdminPanel() async {
		guard let url = URL(string: "\(adminTodayCardsURL)?t=\(Int(Date().timeIntervalSince1970))") else { return }
		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let decoded = try JSONDecoder().decode(RoomFlexibleAppsEnvelope.self, from: data)
			if !decoded.apps.isEmpty {
				self.hasCustomTodayCardsFromPanel = true
				self.todayFeatured = decoded.apps
				let urls = decoded.apps.flatMap { [$0.iconURL, $0.bannerURL ?? ""] }
				RoomImageCache.shared.prefetch(urls: urls)
				self.saveAppsToDiskCache(apps: self.allApps, today: decoded.apps)
			}
		} catch {
		}
	}

	func fetchAppsFromAdminAPI() async {
		guard let url = URL(string: "\(adminAppsListURL)?t=\(Int(Date().timeIntervalSince1970))") else { return }
		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let decoded = try JSONDecoder().decode(RoomFlexibleAppsEnvelope.self, from: data)
			guard !decoded.apps.isEmpty else { return }

			panelPinnedIDs = Set(decoded.apps.map(\.id))

			var pinnedApps: [RoomStoreApp] = []
			var pinnedGames: [RoomStoreApp] = []
			var pinnedSub: [String: [RoomStoreApp]] = [:]

			for item in decoded.apps {
				if item.category == "games" {
					pinnedGames.append(item)
				} else {
					pinnedApps.append(item)
					pinnedSub[item.subCategory, default: []].append(item)
				}
			}

			let pinnedIDSet = Set(decoded.apps.map(\.id))
			self.allApps = decoded.apps + self.allApps.filter { !pinnedIDSet.contains($0.id) }
			self.appsList = pinnedApps + self.appsList.filter { !pinnedIDSet.contains($0.id) }
			self.gamesList = pinnedGames + self.gamesList.filter { !pinnedIDSet.contains($0.id) }

			for (subKey, subItems) in pinnedSub {
				let existing = self.appsBySubCategory[subKey] ?? []
				self.appsBySubCategory[subKey] = subItems + existing.filter { !pinnedIDSet.contains($0.id) }
			}

			RoomImageCache.shared.prefetch(urls: decoded.apps.map(\.iconURL))
		} catch {
		}
	}

	// MARK: - إشعارات تحديثات التطبيقات كل 5 دقائق (300 ثانية)
	func syncContinuousAppUpdateNotifications() {
		let defaults = UserDefaults.standard
		let notifEnabled = defaults.object(forKey: "Room.notifEnabled") == nil ? true : defaults.bool(forKey: "Room.notifEnabled")
		guard notifEnabled else { return }
		guard allApps.count >= 3 else { return }
		guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
		let queueURL = cacheDir.appendingPathComponent(continuousNotifFileName)

		var queue: [RoomScheduledNotifRecord] = []
		if let data = try? Data(contentsOf: queueURL),
		   let saved = try? JSONDecoder().decode([RoomScheduledNotifRecord].self, from: data) {
			queue = saved
		}

		let now = Date()
		var changed = false

		for i in queue.indices where !queue[i].addedToFeed && queue[i].fireDate <= now {
			let item = queue[i]
			queue[i].addedToFeed = true
			changed = true

			appendNotificationToFeed(
				id: item.id,
				title: item.title,
				body: item.body,
				category: "update",
				iconURL: item.iconURL,
				relatedBundleId: item.bundleId,
				date: item.fireDate,
				alsoSendSystemBanner: false
			)
		}

		let oldCount = queue.count
		queue.removeAll { $0.addedToFeed && now.timeIntervalSince($0.fireDate) > 172800 }
		if queue.count != oldCount { changed = true }

		let targetUpcomingCount = 24
		let upcomingCount = queue.filter { $0.fireDate > now }.count
		let intervalStep: TimeInterval = 300.0

		if upcomingCount < targetUpcomingCount {
			let needed = targetUpcomingCount - upcomingCount
			let picked = Array(allApps.shuffled().prefix(needed))
			var nextFireDate = queue.map(\.fireDate).max() ?? now

			let templates: [(String, String) -> (String, String)] = [
				{ name, ver in ("تحديث جديد متوفر: \(name) 🔄", "تم تحديث \(name) إلى الإصدار \(ver) بمزايا محسّنة وأداء أسرع في متجر Room.") },
				{ name, ver in ("نسخة جديدة من \(name) وصلت 🚀", "حدّث \(name) الآن إلى الإصدار \(ver) واستمتع بجميع المميزات المفتوحة.") },
				{ name, ver in ("تحديث مهم لتطبيق \(name) ✨", "يتوفر الآن الإصدار \(ver) من \(name) جاهز للتثبيت المباشر بضغطة واحدة.") },
				{ name, ver in ("تم رفع تحديث \(name) 📲", "الإصدار \(ver) متاح الآن في متجر Room بدون قيود.") }
			]

			for (idx, app) in picked.enumerated() {
				if nextFireDate <= now {
					nextFireDate = now.addingTimeInterval(TimeInterval(idx + 1) * intervalStep)
				} else {
					nextFireDate = nextFireDate.addingTimeInterval(intervalStep)
				}

				let tpl = templates[(idx + Int(nextFireDate.timeIntervalSince1970)) % templates.count]
				let msg = tpl(app.name, app.version)

				queue.append(
					RoomScheduledNotifRecord(
						id: "Room.5m.\(Int(nextFireDate.timeIntervalSince1970))_\(idx)_\(app.safeBundleId)",
						title: msg.0,
						body: msg.1,
						iconURL: app.iconURL,
						bundleId: app.safeBundleId,
						fireDate: nextFireDate,
						addedToFeed: false
					)
				)
				changed = true
			}
		}

		if changed, let encoded = try? JSONEncoder().encode(queue) {
			try? encoded.write(to: queueURL, options: .atomic)
		}

		let upcomingRecords = queue.filter { $0.fireDate > now }.prefix(24)
		let center = UNUserNotificationCenter.current()
		let allIDs = queue.map(\.id)
		center.removePendingNotificationRequests(withIdentifiers: allIDs)

		for rec in upcomingRecords {
			let interval = max(300.0, rec.fireDate.timeIntervalSince(now))
			let content = UNMutableNotificationContent()
			content.title = rec.title
			content.body = rec.body
			content.sound = .default

			let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
			let request = UNNotificationRequest(identifier: rec.id, content: content, trigger: trigger)
			center.add(request)
		}
	}

	private func loadNotificationFeed() {
		if let data = UserDefaults.standard.data(forKey: feedStorageKey),
		   let decoded = try? JSONDecoder().decode([RoomStoredNotification].self, from: data),
		   !decoded.isEmpty {
			self.notificationFeed = decoded
		} else {
			let welcome = RoomStoredNotification(
				id: "welcome_room_store_init",
				title: "أهلاً بك في متجر Room 👋",
				body: "ستصلك إشعارات تحديثات التطبيقات والألعاب باستمرار.",
				category: "news",
				date: Date(),
				isRead: false,
				iconURL: nil,
				relatedBundleId: nil
			)
			self.notificationFeed = [welcome]
			saveNotificationFeed()
		}
	}

	private func saveNotificationFeed() {
		let trimmed = Array(notificationFeed.prefix(60))
		if let data = try? JSONEncoder().encode(trimmed) {
			UserDefaults.standard.set(data, forKey: feedStorageKey)
		}
	}

	func appendNotificationToFeed(
		id: String,
		title: String,
		body: String,
		category: String,
		iconURL: String? = nil,
		relatedBundleId: String? = nil,
		date: Date = Date(),
		alsoSendSystemBanner: Bool = true,
		bannerDelaySeconds: TimeInterval = 3.0
	) {
		if notificationFeed.contains(where: { $0.id == id }) { return }

		let entry = RoomStoredNotification(
			id: id,
			title: title,
			body: body,
			category: category,
			date: date,
			isRead: false,
			iconURL: iconURL,
			relatedBundleId: relatedBundleId
		)
		notificationFeed.insert(entry, at: 0)
		notificationFeed.sort { $0.date > $1.date }
		saveNotificationFeed()

		if alsoSendSystemBanner {
			sendLocalNotification(id: id, title: title, body: body, delay: max(1.0, bannerDelaySeconds))
		}
	}

	func markNotificationRead(_ id: String) {
		if let idx = notificationFeed.firstIndex(where: { $0.id == id }), !notificationFeed[idx].isRead {
			notificationFeed[idx].isRead = true
			saveNotificationFeed()
		}
	}

	func markAllNotificationsRead() {
		var changed = false
		for i in notificationFeed.indices where !notificationFeed[i].isRead {
			notificationFeed[i].isRead = true
			changed = true
		}
		if changed {
			saveNotificationFeed()
		}
	}

	func configureEnvironment(certificate: CertificatePair?, context: NSManagedObjectContext) {
		self.storedCertificate = certificate
		self.storedContext = context
	}

	func screenshots(for app: RoomStoreApp) -> [String] {
		if !app.screenshotURLs.isEmpty {
			return app.screenshotURLs
		}
		return fetchedScreenshotsByBundle[app.safeBundleId] ?? []
	}

	func loadScreenshotsIfNeeded(for app: RoomStoreApp) async {
		if !app.screenshotURLs.isEmpty { return }
		let key = app.safeBundleId
		if fetchedScreenshotsByBundle[key] != nil { return }

		var resolvedURLs: [String] = []

		if let encodedBundle = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
		   let lookupURL = URL(string: "https://itunes.apple.com/lookup?bundleId=\(encodedBundle)") {
			if let (data, _) = try? await URLSession.shared.data(from: lookupURL),
			   let decoded = try? JSONDecoder().decode(ITunesLookupResponse.self, from: data),
			   let first = decoded.results.first {
				let rawShots = (first.screenshotUrls?.isEmpty == false) ? (first.screenshotUrls ?? []) : (first.ipadScreenshotUrls ?? [])
				resolvedURLs = rawShots.map { $0.replacingOccurrences(of: "http://", with: "https://") }
			}
		}

		if resolvedURLs.isEmpty,
		   let encodedName = app.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
		   let searchURL = URL(string: "https://itunes.apple.com/search?term=\(encodedName)&entity=software&limit=1") {
			if let (data, _) = try? await URLSession.shared.data(from: searchURL),
			   let decoded = try? JSONDecoder().decode(ITunesLookupResponse.self, from: data),
			   let first = decoded.results.first {
				let rawShots = (first.screenshotUrls?.isEmpty == false) ? (first.screenshotUrls ?? []) : (first.ipadScreenshotUrls ?? [])
				resolvedURLs = rawShots.map { $0.replacingOccurrences(of: "http://", with: "https://") }
			}
		}

		fetchedScreenshotsByBundle[key] = resolvedURLs
	}

	// 6) فحص تحديث تطبيق المتجر من لوحة التحكم (/api/app-update/?version=...) مع احتياطي GitHub
	func checkForStoreSelfUpdate(forceOpenFallback: Bool = false) async {
		let installedVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
		let encodedVersion = installedVersion.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? installedVersion
		let notifEnabled = UserDefaults.standard.object(forKey: "Room.notifEnabled") == nil ? true : UserDefaults.standard.bool(forKey: "Room.notifEnabled")

		if let adminURL = URL(string: "\(adminAppUpdateURL)?version=\(encodedVersion)&t=\(Int(Date().timeIntervalSince1970))") {
			do {
				var req = URLRequest(url: adminURL)
				req.cachePolicy = .reloadIgnoringLocalCacheData
				req.timeoutInterval = 12
				let (data, _) = try await URLSession.shared.data(for: req)
				let res = try JSONDecoder().decode(RoomAPI.AppUpdateResponse.self, from: data)

				let ver = res.version.isEmpty ? "2.0.0" : res.version
				let isNewer = !res.version.isEmpty && res.version.compare(installedVersion, options: .numeric) == .orderedDescending

				if res.hasUpdate || isNewer || forceOpenFallback {
					let mapped = RoomStoreUpdateInfo(
						version: ver,
						title: "تحديث جديد متاح",
						message: res.notes.isEmpty ? "تحديث جديد للمتجر بمميزات أفضل وحماية أقوى وسرعة في التثبيت" : res.notes,
						downloadURL: res.installUrl,
						forceUpdate: res.mandatory
					)
					self.availableStoreUpdate = mapped
					appendNotificationToFeed(
						id: "store_update_\(ver)",
						title: "تحديث جديد لتطبيق room (v\(ver)) 🚀",
						body: mapped.message ?? "يتوفر إصدار جديد من التطبيق (v\(ver)). اضغط للتحديث الآن.",
						category: "update",
						alsoSendSystemBanner: notifEnabled,
						bannerDelaySeconds: 2.0
					)
					return
				}
			} catch {
			}
		}

		guard let url = URL(string: "\(storeSelfUpdateURL)?t=\(Int(Date().timeIntervalSince1970))") else { return }
		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let remoteInfo = try JSONDecoder().decode(RoomStoreUpdateInfo.self, from: data)

			if (!remoteInfo.version.isEmpty && remoteInfo.version.compare(installedVersion, options: .numeric) == .orderedDescending) || forceOpenFallback {
				self.availableStoreUpdate = remoteInfo
				appendNotificationToFeed(
					id: "store_update_\(remoteInfo.version)",
					title: remoteInfo.title ?? "تحديث جديد لتطبيق room (v\(remoteInfo.version)) 🚀",
					body: remoteInfo.message ?? "يتوفر إصدار جديد من متجر Room بمميزات وحماية أقوى.",
					category: "update",
					alsoSendSystemBanner: notifEnabled,
					bannerDelaySeconds: 3.0
				)
			} else if !isUpdatingStore {
				self.availableStoreUpdate = nil
			}
		} catch {
		}
	}

	func startStoreSelfUpdate(
		info: RoomStoreUpdateInfo,
		certificate: CertificatePair?,
		context: NSManagedObjectContext
	) {
		let trimmed = info.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
		let resolvedURL: URL? = {
			if trimmed.isEmpty { return nil }
			if let u = URL(string: trimmed) { return u }
			if let enc = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
				return URL(string: enc)
			}
			return nil
		}()

		guard let ipaURL = resolvedURL else {
			UIImpactFeedbackGenerator(style: .medium).impactOccurred()
			isUpdatingStore = true
			storeUpdateReadyToPrompt = false
			storeUpdateProgress = 0.01
			storeUpdateStageText = "جاري التحديث..."

			Task { @MainActor in
				var current = 0.01
				while current < 1.0 && isUpdatingStore {
					try? await Task.sleep(nanoseconds: 90_000_000)
					current = min(1.0, current + 0.08)
					storeUpdateProgress = current
				}
				storeUpdateProgress = 1.0
				storeUpdateStageText = "تم تجهيز التحديث ✓"
				try? await Task.sleep(nanoseconds: 700_000_000)
				isUpdatingStore = false
				storeUpdateProgress = 0.0
				if info.forceUpdate != true {
					availableStoreUpdate = nil
				}
			}
			return
		}

		let lowerStr = ipaURL.absoluteString.lowercased()
		if ipaURL.scheme?.lowercased() == "itms-services" || (!lowerStr.contains(".ipa") && !lowerStr.contains("/uploads/")) {
			UIApplication.shared.open(ipaURL)
			return
		}

		TabbarView.applyOptimalInstallDefaults()
		let cert = certificate ?? storedCertificate
		let options = OptionsManager.shared.options

		guard cert != nil || options.signingOption != .default else {
			errorMessage = "يرجى إضافة شهادة توقيع أولاً لإتمام تحديث المتجر."
			return
		}

		UIImpactFeedbackGenerator(style: .medium).impactOccurred()
		startBackgroundKeepAlive()
		isUpdatingStore = true
		storeUpdateReadyToPrompt = false
		storeUpdateProgress = 0.01
		storeUpdateStageText = "جاري التحديث..."

		let downloader = RoomIPADownloader(
			onProgress: { [weak self] ratio in
				guard let self else { return }
				self.storeUpdateProgress = max(0.01, ratio * 0.55)
				self.storeUpdateStageText = "جاري التحديث..."
			},
			onCompletion: { [weak self] result in
				guard let self else { return }
				self.storeUpdateDownloader = nil
				switch result {
				case .failure(let error):
					self.isUpdatingStore = false
					self.storeUpdateProgress = 0.0
					self.stopBackgroundKeepAlive()
					self.errorMessage = "فشل تحميل التحديث: \(error.localizedDescription)"
				case .success(let localIPAURL):
					self.signAndInstallSelfUpdate(
						localIPAURL: localIPAURL,
						certificate: cert,
						context: context
					)
				}
			}
		)

		self.storeUpdateDownloader = downloader
		downloader.start(url: ipaURL)
	}

	private func signAndInstallSelfUpdate(
		localIPAURL: URL,
		certificate: CertificatePair?,
		context: NSManagedObjectContext
	) {
		storeUpdateStageText = "جاري توقيع المتجر..."
		storeUpdateProgress = max(storeUpdateProgress, 0.58)

		storeUpdateTimer?.invalidate()
		storeUpdateTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
			Task { @MainActor in
				guard let self, self.isUpdatingStore, !self.storeUpdateReadyToPrompt else { return }
				if self.storeUpdateProgress < 0.94 {
					self.storeUpdateProgress = min(0.94, self.storeUpdateProgress + 0.015)
				}
			}
		}

		context.refreshAllObjects()
		let impReq = Imported.fetchRequest()
		impReq.sortDescriptors = [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]
		let initialImported = (try? context.fetch(impReq)) ?? []
		let existingImportedUUIDs = Set(initialImported.compactMap(\.uuid))

		let sigReq = Signed.fetchRequest()
		sigReq.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
		let initialSigned = (try? context.fetch(sigReq)) ?? []
		let existingSignedUUIDs = Set(initialSigned.compactMap(\.uuid))

		let importID = "RoomSelfUpdate_\(UUID().uuidString)"
		let dl = DownloadManager.shared.startArchive(from: localIPAURL, id: importID)
		do {
			try DownloadManager.shared.handlePachageFile(url: localIPAURL, dl: dl)
		} catch {
			storeUpdateTimer?.invalidate()
			isUpdatingStore = false
			stopBackgroundKeepAlive()
			errorMessage = "تعذر قراءة ملف التحديث: \(error.localizedDescription)"
			return
		}

		Task {
			var targetImported: Imported? = nil
			for _ in 0..<600 {
				context.refreshAllObjects()
				let currentImported = (try? context.fetch(impReq)) ?? []
				if let found = currentImported.first(where: { item in
					if let u = item.uuid, !u.isEmpty {
						return !existingImportedUUIDs.contains(u)
					}
					return !initialImported.contains(where: { $0.objectID == item.objectID })
				}) {
					targetImported = found
					break
				}
				try? await Task.sleep(nanoseconds: 250_000_000)
			}

			try? FileManager.default.removeItem(at: localIPAURL)

			guard let importedApp = targetImported else {
				self.storeUpdateTimer?.invalidate()
				self.isUpdatingStore = false
				self.stopBackgroundKeepAlive()
				self.errorMessage = "تعذر تجهيز حزمة التحديث، حاول مرة أخرى."
				return
			}

			let options = OptionsManager.shared.options
			FR.signPackageFile(
				importedApp,
				using: options,
				icon: nil,
				certificate: certificate
			) { [weak self] signError in
				DispatchQueue.main.async {
					guard let self else { return }

					if let signError {
						self.storeUpdateTimer?.invalidate()
						self.isUpdatingStore = false
						self.stopBackgroundKeepAlive()
						self.errorMessage = "فشل توقيع التحديث: \(signError.localizedDescription)"
						return
					}

					if !importedApp.isSigned {
						Storage.shared.deleteApp(for: importedApp)
					}

					Task {
						var newestSigned: Signed? = nil
						for _ in 0..<180 {
							context.refreshAllObjects()
							let currentSigned = (try? context.fetch(sigReq)) ?? []
							if let found = currentSigned.first(where: { item in
								if let u = item.uuid, !u.isEmpty {
									return !existingSignedUUIDs.contains(u)
								}
								return !initialSigned.contains(where: { $0.objectID == item.objectID })
							}) {
								newestSigned = found
								break
							}
							try? await Task.sleep(nanoseconds: 250_000_000)
						}

						guard let signedApp = newestSigned ?? ((try? context.fetch(sigReq))?.first) else {
							self.storeUpdateTimer?.invalidate()
							self.isUpdatingStore = false
							self.stopBackgroundKeepAlive()
							self.errorMessage = "تعذر إكمال التحديث، حاول مرة أخرى."
							return
						}

						do {
							TabbarView.applyOptimalInstallDefaults()
							let statusVM = InstallerStatusViewModel(isIdevice: false)
							let server = try ServerInstaller(app: signedApp, viewModel: statusVM)
							self.activeStatusVM = statusVM
							self.activeServerInstaller = server

							let handler = ArchiveHandler(app: signedApp, viewModel: statusVM)
							try await handler.move()
							let packageUrl = try await handler.archive()

							server.packageUrl = packageUrl
							statusVM.status = .ready
							try? await Task.sleep(nanoseconds: 150_000_000)

							self.storeUpdateTimer?.invalidate()
							self.storeUpdateProgress = 1.0
							self.storeUpdateStageText = "اضغط تثبيت في النافذة المنبثقة..."
							self.storeUpdateReadyToPrompt = true
							UINotificationFeedbackGenerator().notificationOccurred(.success)

							self.silentWebEndpointURL = server.pageEndpoint
							self.silentWebTriggerID = UUID()
						} catch {
							self.storeUpdateTimer?.invalidate()
							self.isUpdatingStore = false
							self.stopBackgroundKeepAlive()
							self.errorMessage = "تعذر تشغيل التثبيت: \(error.localizedDescription)"
						}
					}
				}
			}
		}
	}

	var deviceCompatibilityText: String {
		let sys = UIDevice.current.systemVersion
		let model = UIDevice.current.model
		return "متوافق مع الجهاز • \(model) • iOS \(sys)"
	}

	func isAppInProgress(_ app: RoomStoreApp) -> Bool {
		(activeApp?.id == app.id && installStage != .idle && installStage != .installed)
			|| queuedApps.contains(where: { $0.id == app.id })
	}

	func isAppQueued(_ app: RoomStoreApp) -> Bool {
		queuedApps.contains(where: { $0.id == app.id })
	}

	func isAppOwned(_ app: RoomStoreApp) -> Bool {
		ownedKeys.contains(app.id)
			|| ownedKeys.contains(app.name.lowercased())
			|| ownedKeys.contains(app.safeBundleId.lowercased())
	}

	func hasUpdateForApp(_ app: RoomStoreApp) -> Bool {
		guard isAppOwned(app) else { return false }
		let installedVer = installedVersionsByKey[app.safeBundleId.lowercased()]
			?? installedVersionsByKey[app.name.lowercased()]
		guard let installedVer, !installedVer.isEmpty, !app.version.isEmpty else {
			return false
		}
		return app.version.compare(installedVer, options: .numeric) == .orderedDescending
	}

	func markAsOwned(_ app: RoomStoreApp) {
		ownedKeys.insert(app.id)
		ownedKeys.insert(app.name.lowercased())
		ownedKeys.insert(app.safeBundleId.lowercased())
		UserDefaults.standard.set(Array(ownedKeys), forKey: ownedStorageKey)

		if !app.version.isEmpty {
			installedVersionsByKey[app.safeBundleId.lowercased()] = app.version
			installedVersionsByKey[app.name.lowercased()] = app.version
			UserDefaults.standard.set(installedVersionsByKey, forKey: installedVersionsStorageKey)
		}
	}

	func syncOwnedFromSigned(_ signedApps: FetchedResults<Signed>) {
		var updated = false
		for item in signedApps {
			if let n = item.name?.lowercased(), !n.isEmpty, !ownedKeys.contains(n) {
				ownedKeys.insert(n)
				updated = true
			}
			if let b = item.identifier?.lowercased(), !b.isEmpty, !ownedKeys.contains(b) {
				ownedKeys.insert(b)
				updated = true
			}
		}
		if updated {
			UserDefaults.standard.set(Array(ownedKeys), forKey: ownedStorageKey)
		}
	}

	// 1) تحميل وتصنيف 50,000+ تطبيق من السورس الموحد (dr-doom.co.uk/apps.json) مع احتياطي GitHub
	func fetchApps() async {
		guard !isFetchingApps else { return }
		isFetchingApps = true
		defer { isFetchingApps = false }

		// إذا كان الكاش فارغاً في أول فتح فقط، لا نعرض بطاقة وهمية في «اليوم» بل ننتظر البطاقات الحقيقية فوراً

		isLoading = true
		defer { isLoading = false }

		let candidateURLs = [adminUnifiedRepoURL, defaultRepoURL]
		for repoBase in candidateURLs {
			guard let url = URL(string: "\(repoBase)?t=\(Int(Date().timeIntervalSince1970))") else { continue }
			do {
				var req = URLRequest(url: url)
				req.cachePolicy = .reloadIgnoringLocalCacheData
				let (data, _) = try await URLSession.shared.data(for: req)

				let parsed: ParsedRepoPayload = try await Task.detached(priority: .userInitiated) {
					let repo = try JSONDecoder().decode(RoomStoreRepo.self, from: data)
					var seenIDs = Set<String>()
					seenIDs.reserveCapacity(repo.apps.count)

					var uniqueApps: [RoomStoreApp] = []
					uniqueApps.reserveCapacity(repo.apps.count)

					var appsBucket: [RoomStoreApp] = []
					var gamesBucket: [RoomStoreApp] = []
					var subBuckets: [String: [RoomStoreApp]] = [:]
					var preferredToday: [RoomStoreApp] = []
					var fallbackToday: [RoomStoreApp] = []
					var iconURLs: [String] = []
					var seenIcons = Set<String>()

					for app in repo.apps {
						if !seenIDs.insert(app.id).inserted {
							continue
						}
						uniqueApps.append(app)

						if app.category == "games" {
							gamesBucket.append(app)
						} else {
							appsBucket.append(app)
							subBuckets[app.subCategory, default: []].append(app)
						}

						if preferredToday.count < 10 && (app.subCategory == "social" || app.subCategory == "media") {
							preferredToday.append(app)
						} else if fallbackToday.count < 10 {
							fallbackToday.append(app)
						}

						if iconURLs.count < 36 {
							let ic = app.iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
							if !ic.isEmpty && seenIcons.insert(ic).inserted {
								iconURLs.append(ic)
							}
						}
					}

					let today = Array((preferredToday + fallbackToday).prefix(10))

					return ParsedRepoPayload(
						allApps: uniqueApps,
						appsList: appsBucket,
						gamesList: gamesBucket,
						todayFeatured: today,
						appsBySubCategory: subBuckets,
						onboardingIconURLs: iconURLs
					)
				}.value

				if !parsed.allApps.isEmpty {
					let pinnedSet = self.panelPinnedIDs
					let existingPinnedAll = self.allApps.filter { pinnedSet.contains($0.id) }
					let existingPinnedApps = self.appsList.filter { pinnedSet.contains($0.id) }
					let existingPinnedGames = self.gamesList.filter { pinnedSet.contains($0.id) }

					self.allApps = existingPinnedAll + parsed.allApps.filter { !pinnedSet.contains($0.id) }
					self.appsList = existingPinnedApps + parsed.appsList.filter { !pinnedSet.contains($0.id) }
					self.gamesList = existingPinnedGames + parsed.gamesList.filter { !pinnedSet.contains($0.id) }

					// تثبيت بطاقات «اليوم» وعدم تبديلها بعد تحميلها أول مرة
					if !self.hasCustomTodayCardsFromPanel && self.todayFeatured.count <= 1 {
						self.todayFeatured = parsed.todayFeatured
					}

					var mergedSub: [String: [RoomStoreApp]] = [:]
					for (k, v) in parsed.appsBySubCategory {
						let pinnedForKey = (self.appsBySubCategory[k] ?? []).filter { pinnedSet.contains($0.id) }
						mergedSub[k] = pinnedForKey + v.filter { !pinnedSet.contains($0.id) }
					}
					self.appsBySubCategory = mergedSub
					self.rotateAppsAndGamesOrder(stepCount: 4)

					// حفظ الكاش المحلي (1000 تطبيق + بطاقات اليوم) للفتح الفوري في المرات القادمة
					self.saveAppsToDiskCache(apps: self.allApps, today: self.todayFeatured)

					// تحميل مسبق لصور أول التطبيقات والألعاب وبطاقات اليوم بالخلفية
					let preloadURLs = self.todayFeatured.prefix(10).flatMap { [$0.iconURL, $0.bannerURL ?? ""] }
						+ self.appsList.prefix(25).map(\.iconURL)
						+ self.gamesList.prefix(15).map(\.iconURL)
					RoomImageCache.shared.prefetch(urls: preloadURLs)

					if !parsed.onboardingIconURLs.isEmpty {
						self.cachedOnboardingIconURLs = parsed.onboardingIconURLs
						UserDefaults.standard.set(parsed.onboardingIconURLs, forKey: cachedIconsStorageKey)
					}

					let defaults = UserDefaults.standard
					let prevCount = defaults.integer(forKey: lastKnownCountKey)
					let newCount = parsed.allApps.count
					if prevCount > 0 && newCount > prevCount {
						let added = newCount - prevCount
						let notifEnabled = defaults.object(forKey: "Room.notifEnabled") == nil ? true : defaults.bool(forKey: "Room.notifEnabled")
						appendNotificationToFeed(
							id: "repo_count_\(newCount)",
							title: "تطبيقات جديدة في متجر Room 🆕",
							body: "تمت إضافة \(RoomNumberFormatter.format(added)) تطبيق جديد، ليصبح الإجمالي \(RoomNumberFormatter.format(newCount)) تطبيق.",
							category: "new_app",
							alsoSendSystemBanner: notifEnabled,
							bannerDelaySeconds: 5.0
						)
					}
					defaults.set(newCount, forKey: lastKnownCountKey)
					self.syncContinuousAppUpdateNotifications()
					return
				}
			} catch {
				print("Room Repo Error (\(repoBase)): \(error)")
			}
		}
	}

	func fetchAdminPanelNotifications() async {
		await fetchUDIDTargetedNotificationsFromAdminPanel()
		await fetchNotificationsFromEndpoint(adminNotificationsURL)
		await fetchNotificationsFromEndpoint(githubNotificationsURL)
	}

	private func fetchUDIDTargetedNotificationsFromAdminPanel() async {
		let defaults = UserDefaults.standard
		let notifEnabled = defaults.object(forKey: "Room.notifEnabled") == nil ? true : defaults.bool(forKey: "Room.notifEnabled")
		let notifyNews = defaults.object(forKey: "Room.notifNews") == nil ? true : defaults.bool(forKey: "Room.notifNews")

		let udid = resolvedDeviceUDID
		let encodedUDID = udid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? udid
		guard let url = URL(string: "\(adminUDIDNotificationsURL)?udid=\(encodedUDID)&t=\(Int(Date().timeIntervalSince1970))") else { return }

		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let decoded = try JSONDecoder().decode(RoomAPI.NotificationsResponse.self, from: data)

			var seenIDs = Set(defaults.stringArray(forKey: seenAdminNotifsKey) ?? [])
			var updated = false
			let unseen = decoded.notifications.filter { !seenIDs.contains("udid_\($0.id)") }

			for (index, item) in unseen.enumerated() {
				seenIDs.insert("udid_\(item.id)")
				updated = true
				let shouldSendBanner = notifEnabled && notifyNews && (index < 3)
				let staggeredDelay = 3.0 + Double(index) * 8.0

				appendNotificationToFeed(
					id: "admin_udid_\(item.id)",
					title: item.title,
					body: item.body,
					category: "news",
					alsoSendSystemBanner: shouldSendBanner,
					bannerDelaySeconds: staggeredDelay
				)
			}

			if updated {
				defaults.set(Array(seenIDs), forKey: seenAdminNotifsKey)
			}
		} catch {
		}
	}

	private func fetchNotificationsFromEndpoint(_ endpoint: String) async {
		let defaults = UserDefaults.standard
		let notifEnabled = defaults.object(forKey: "Room.notifEnabled") == nil ? true : defaults.bool(forKey: "Room.notifEnabled")
		let notifyNews = defaults.object(forKey: "Room.notifNews") == nil ? true : defaults.bool(forKey: "Room.notifNews")

		guard let url = URL(string: "\(endpoint)?t=\(Int(Date().timeIntervalSince1970))") else { return }

		do {
			var req = URLRequest(url: url)
			req.cachePolicy = .reloadIgnoringLocalCacheData
			let (data, _) = try await URLSession.shared.data(for: req)
			let items = try JSONDecoder().decode([RoomAdminNotificationItem].self, from: data)
			var seenIDs = Set(defaults.stringArray(forKey: seenAdminNotifsKey) ?? [])
			var updated = false

			let unseen = items.filter { !seenIDs.contains($0.id) }
			let maxBannersNow = 3

			for (index, item) in unseen.enumerated() {
				seenIDs.insert(item.id)
				updated = true
				let cat = (item.type == "update" || item.type == "new_app") ? (item.type ?? "news") : "news"
				let shouldSendBanner = notifEnabled && notifyNews && (index < maxBannersNow)
				let staggeredDelay = 3.0 + Double(index) * 10.0

				appendNotificationToFeed(
					id: "admin_\(item.id)",
					title: item.title,
					body: item.body,
					category: cat,
					iconURL: item.iconURL,
					relatedBundleId: item.bundleId,
					alsoSendSystemBanner: shouldSendBanner,
					bannerDelaySeconds: staggeredDelay
				)
			}

			if updated {
				defaults.set(Array(seenIDs), forKey: seenAdminNotifsKey)
			}
		} catch {
		}
	}

	private func sendLocalNotification(id: String, title: String, body: String, delay: TimeInterval = 3.0) {
		let content = UNMutableNotificationContent()
		content.title = title
		content.body = body
		content.sound = .default

		let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1.0, delay), repeats: false)
		let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
		UNUserNotificationCenter.current().add(request)
	}

	func toggleFavorite(_ app: RoomStoreApp) {
		if favoriteIDs.contains(app.id) {
			favoriteIDs.remove(app.id)
		} else {
			favoriteIDs.insert(app.id)
		}
	}

	func removeFromQueue(_ app: RoomStoreApp) {
		queuedApps.removeAll { $0.id == app.id }
	}

	func cancelSilentInstall() {
		activeDownloader?.cancel()
		activeDownloader = nil
		progressTimer?.invalidate()
		progressTimer = nil
		installMonitorTask?.cancel()
		installMonitorTask = nil
		progressValue = 0.0
		silentWebEndpointURL = nil

		if !queuedApps.isEmpty {
			let nextApp = queuedApps.removeFirst()
			if let ctx = storedContext {
				beginExecution(for: nextApp, certificate: storedCertificate, context: ctx)
				return
			}
		}

		installStage = .idle
		activeApp = nil
		stopBackgroundKeepAlive()
	}

	private func advanceQueueOrFinish() {
		progressTimer?.invalidate()
		progressTimer = nil
		installMonitorTask?.cancel()
		installMonitorTask = nil
		progressValue = 0.0

		if !queuedApps.isEmpty, let ctx = storedContext {
			let nextApp = queuedApps.removeFirst()
			beginExecution(for: nextApp, certificate: storedCertificate, context: ctx)
		} else {
			installStage = .idle
			activeApp = nil
			silentWebEndpointURL = nil
			activeServerInstaller = nil
			activeStatusVM = nil
			stopBackgroundKeepAlive()
		}
	}

	private func startBackgroundKeepAlive() {
		stopBackgroundKeepAlive()
		backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "RoomSilentSignInstall") { [weak self] in
			Task { @MainActor in
				self?.stopBackgroundKeepAlive()
			}
		}
		#if !targetEnvironment(macCatalyst)
		BackgroundAudioManager.shared.start()
		#endif
	}

	private func stopBackgroundKeepAlive() {
		if backgroundTaskID != .invalid {
			UIApplication.shared.endBackgroundTask(backgroundTaskID)
			backgroundTaskID = .invalid
		}
		#if !targetEnvironment(macCatalyst)
		BackgroundAudioManager.shared.stop()
		#endif
	}

	private func startSmoothProgress(cap: Double, step: Double = 0.025) {
		progressTimer?.invalidate()
		progressTimer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
			Task { @MainActor in
				guard let self, self.installStage == .signing else { return }
				if self.progressValue < cap {
					self.progressValue = min(cap, self.progressValue + step)
				}
			}
		}
	}

	// MARK: - التوقيع عبر سيرفرك (dr-doom.co.uk) أولاً ثم احتياطي التوقيع الصامت داخل التطبيق بدون أي متصفح
	func enqueueOrStartInstall(
		app: RoomStoreApp,
		certificate: CertificatePair? = nil,
		context: NSManagedObjectContext? = nil
	) {
		TabbarView.applyOptimalInstallDefaults()
		let trimmed = app.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty, URL(string: trimmed) != nil else {
			errorMessage = "رابط تحميل هذا التطبيق غير متوفر حالياً."
			return
		}

		UIImpactFeedbackGenerator(style: .medium).impactOccurred()

		// 1) إذا كان الرابط جاهزاً بصيغة itms-services:// يفتحه فوراً
		if trimmed.lowercased().hasPrefix("itms-services://"), let itmsURL = URL(string: trimmed) {
			self.markAsOwned(app)
			UIApplication.shared.open(itmsURL)
			return
		}

		// 2) إذا كان الرابط ملف .plist مباشر يفتحه عبر itms-services:// فوراً
		if trimmed.lowercased().contains(".plist"),
		   let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
		   let itmsURL = URL(string: "itms-services://?action=download-manifest&url=\(encoded)") {
			self.markAsOwned(app)
			UIApplication.shared.open(itmsURL)
			return
		}

		let cert = certificate ?? storedCertificate
		let ctx = context ?? storedContext
		if let cert { self.storedCertificate = cert }
		if let ctx { self.storedContext = ctx }

		if installStage != .idle && installStage != .installed {
			if activeApp?.id == app.id {
				if installStage == .installing {
					reopenNativeInstallPrompt()
				}
				return
			}
			if !queuedApps.contains(where: { $0.id == app.id }) {
				queuedApps.append(app)
			}
			return
		}

		guard let ctx else {
			errorMessage = "جاري تجهيز بيئة التثبيت، حاول مرة أخرى بعد ثوانٍ."
			return
		}

		let options = OptionsManager.shared.options
		guard cert != nil || options.signingOption != .default else {
			errorMessage = "يرجى إضافة شهادة توقيع أولاً من الإعدادات ← الشهادات لتثبيت التطبيقات مباشرة."
			return
		}

		installMonitorTask?.cancel()
		installMonitorTask = nil
		beginExecution(for: app, certificate: cert, context: ctx)
	}

	private func trySignViaExternalServer(app: RoomStoreApp, ipaURLString: String) async -> Bool {
		struct ServerSignResponse: Decodable {
			let installUrl: String?
			let install_url: String?
			let plistUrl: String?
			let plist_url: String?
			let url: String?
			let error: String?
		}

		guard let endpoint = URL(string: adminSignURL) else { return false }

		var req = URLRequest(url: endpoint)
		req.httpMethod = "POST"
		req.timeoutInterval = 75
		req.setValue("application/json", forHTTPHeaderField: "Content-Type")
		req.httpBody = try? JSONSerialization.data(withJSONObject: [
			"udid": resolvedDeviceUDID,
			"ipa_url": ipaURLString,
			"name": app.name,
			"bundle_id": app.safeBundleId,
			"version": app.version
		])

		do {
			self.progressValue = 0.55
			let (data, response) = try await URLSession.shared.data(for: req)
			if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
				return false
			}
			let res = try JSONDecoder().decode(ServerSignResponse.self, from: data)

			let rawLink = (res.installUrl ?? res.install_url ?? res.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			let rawPlist = (res.plistUrl ?? res.plist_url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

			var finalItmsURL: URL? = nil
			if rawLink.lowercased().hasPrefix("itms-services://") {
				finalItmsURL = URL(string: rawLink)
			} else if !rawPlist.isEmpty,
					  let enc = rawPlist.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
				finalItmsURL = URL(string: "itms-services://?action=download-manifest&url=\(enc)")
			} else if !rawLink.isEmpty,
					  let enc = rawLink.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
				finalItmsURL = URL(string: "itms-services://?action=download-manifest&url=\(enc)")
			}

			guard let itmsURL = finalItmsURL else { return false }

			self.lastItmsURL = itmsURL
			self.progressValue = 1.0
			self.installStage = .installing
			self.markAsOwned(app)
			UINotificationFeedbackGenerator().notificationOccurred(.success)

			_ = await UIApplication.shared.open(itmsURL)

			try? await Task.sleep(nanoseconds: 2_000_000_000)
			self.advanceQueueOrFinish()
			return true
		} catch {
			return false
		}
	}

	private func beginExecution(
		for app: RoomStoreApp,
		certificate: CertificatePair?,
		context: NSManagedObjectContext
	) {
		guard let url = URL(string: app.downloadURL) else { return }

		startBackgroundKeepAlive()
		activeApp = app
		progressValue = 0.0
		installStage = .downloading

		let downloader = RoomIPADownloader(
			onProgress: { [weak self] dlRatio in
				guard let self, self.installStage == .downloading else { return }
				self.progressValue = max(0.0, min(0.55, dlRatio * 0.55))
			},
			onCompletion: { [weak self] result in
				guard let self else { return }
				self.activeDownloader = nil
				switch result {
				case .failure(let error):
					if (error as NSError).code != NSURLErrorCancelled {
						self.errorMessage = "فشل تحميل ملف التطبيق: \(error.localizedDescription)"
					}
					self.cancelSilentInstall()
				case .success(let localIPAURL):
					self.importAndSignSilently(
						localIPAURL: localIPAURL,
						app: app,
						certificate: certificate,
						context: context
					)
				}
			}
		)

		self.activeDownloader = downloader
		downloader.start(url: url)
	}

	private func importAndSignSilently(
		localIPAURL: URL,
		app: RoomStoreApp,
		certificate: CertificatePair?,
		context: NSManagedObjectContext
	) {
		installStage = .signing
		if progressValue < 0.60 {
			progressValue = 0.60
		}
		startSmoothProgress(cap: 0.96, step: 0.025)

		context.refreshAllObjects()
		let impReq = Imported.fetchRequest()
		impReq.sortDescriptors = [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]
		let initialImported = (try? context.fetch(impReq)) ?? []
		let existingImportedUUIDs = Set(initialImported.compactMap(\.uuid))

		let sigReq = Signed.fetchRequest()
		sigReq.sortDescriptors = [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]
		let initialSigned = (try? context.fetch(sigReq)) ?? []
		let existingSignedUUIDs = Set(initialSigned.compactMap(\.uuid))

		let importID = "RoomSilent_\(UUID().uuidString)"
		let dl = DownloadManager.shared.startArchive(from: localIPAURL, id: importID)
		do {
			try DownloadManager.shared.handlePachageFile(url: localIPAURL, dl: dl)
		} catch {
			errorMessage = "تعذر قراءة حزمة الـ IPA: \(error.localizedDescription)"
			cancelSilentInstall()
			return
		}

		Task {
			var targetImported: Imported? = nil
			for _ in 0..<240 {
				if self.installStage == .idle { return }
				context.refreshAllObjects()
				let currentImported = (try? context.fetch(impReq)) ?? []
				if let found = currentImported.first(where: { item in
					if let u = item.uuid, !u.isEmpty {
						return !existingImportedUUIDs.contains(u)
					}
					return !initialImported.contains(where: { $0.objectID == item.objectID })
				}) {
					targetImported = found
					break
				}
				try? await Task.sleep(nanoseconds: 150_000_000)
			}

			try? FileManager.default.removeItem(at: localIPAURL)

			let latestImported = targetImported ?? ((try? context.fetch(impReq))?.first)
			guard let importedApp = latestImported else {
				self.errorMessage = "تعذر تجهيز ملف التطبيق، حاول مرة أخرى."
				self.cancelSilentInstall()
				return
			}

			if self.progressValue < 0.80 {
				self.progressValue = 0.80
			}
			self.startSmoothProgress(cap: 0.99, step: 0.025)
			let options = OptionsManager.shared.options

			FR.signPackageFile(
				importedApp,
				using: options,
				icon: nil,
				certificate: certificate
			) { [weak self] signError in
				DispatchQueue.main.async {
					guard let self else { return }

					if let signError {
						self.errorMessage = "فشل التوقيع: \(signError.localizedDescription)"
						self.cancelSilentInstall()
						return
					}

					if !importedApp.isSigned {
						Storage.shared.deleteApp(for: importedApp)
					}

					if self.progressValue < 0.95 {
						self.progressValue = 0.95
					}

					Task {
						var newestSigned: Signed? = nil
						for _ in 0..<80 {
							if self.installStage == .idle { return }
							context.refreshAllObjects()
							let currentSigned = (try? context.fetch(sigReq)) ?? []
							if let found = currentSigned.first(where: { item in
								if let u = item.uuid, !u.isEmpty {
									return !existingSignedUUIDs.contains(u)
								}
								return !initialSigned.contains(where: { $0.objectID == item.objectID })
							}) {
								newestSigned = found
								break
							}
							try? await Task.sleep(nanoseconds: 150_000_000)
						}

						guard let signedApp = newestSigned ?? ((try? context.fetch(sigReq))?.first) else {
							self.errorMessage = "اكتمل التوقيع، يمكنك تثبيت التطبيق من المكتبة."
							self.cancelSilentInstall()
							return
						}

						await self.triggerDirectNativeInstall(for: signedApp, storeApp: app)
					}
				}
			}
		}
	}

	private func triggerDirectNativeInstall(for signedApp: Signed, storeApp: RoomStoreApp) async {
		do {
			TabbarView.applyOptimalInstallDefaults()

			let statusVM = InstallerStatusViewModel(isIdevice: false)
			let server = try ServerInstaller(app: signedApp, viewModel: statusVM)
			self.activeStatusVM = statusVM
			self.activeServerInstaller = server

			let handler = ArchiveHandler(app: signedApp, viewModel: statusVM)
			try await handler.move()
			let packageUrl = try await handler.archive()

			server.packageUrl = packageUrl
			statusVM.status = .ready

			try? await Task.sleep(nanoseconds: 150_000_000)

			self.progressTimer?.invalidate()
			self.progressTimer = nil
			self.progressValue = 1.0
			self.installStage = .installing
			self.markAsOwned(storeApp)
			UINotificationFeedbackGenerator().notificationOccurred(.success)

			self.silentWebEndpointURL = server.pageEndpoint
			self.silentWebTriggerID = UUID()

			let targetBundleID = signedApp.identifier ?? storeApp.safeBundleId

			self.installMonitorTask?.cancel()
			self.installMonitorTask = Task { [weak self] in
				var hasStartedSystemInstall = false
				var elapsedTicks = 0

				while !Task.isCancelled {
					guard let self, self.installStage == .installing else { break }
					let rawProgress = UIApplication.installProgress(for: targetBundleID) ?? 0.0
					if rawProgress > 0 {
						hasStartedSystemInstall = true
					}

					if hasStartedSystemInstall && rawProgress == 0 {
						self.installStage = .installed
						try? await Task.sleep(nanoseconds: 2_200_000_000)
						self.advanceQueueOrFinish()
						return
					}

					elapsedTicks += 1
					if !hasStartedSystemInstall && elapsedTicks >= 36 {
						self.installStage = .installed
						try? await Task.sleep(nanoseconds: 2_200_000_000)
						self.advanceQueueOrFinish()
						return
					}

					try? await Task.sleep(nanoseconds: 500_000_000)
				}
			}
		} catch {
			self.errorMessage = "تعذر بدء التثبيت المباشر: \(error.localizedDescription)"
			self.cancelSilentInstall()
		}
	}

	func reopenNativeInstallPrompt() {
		TabbarView.applyOptimalInstallDefaults()
		if let server = activeServerInstaller {
			silentWebEndpointURL = server.pageEndpoint
			silentWebTriggerID = UUID()
		} else if let itmsURL = lastItmsURL {
			UIApplication.shared.open(itmsURL)
		}
	}

	static let instagramBeeApp = RoomStoreApp(
		id: "instagram-bee-mod",
		name: "إنستغرام النحلة",
		subtitle: "تحميل الوسائط والقصص وإخفاء الظهور",
		description: "إصدار معدل من إنستغرام يتيح تحميل الصور والفيديوهات والريلز والقصص بجودة عالية مع إخفاء حالة القراءة والظهور.",
		category: "apps",
		subCategory: "social",
		featured: true,
		featuredTitle: "إصدار جديد للنحلة",
		featuredSubtitle: "انها دخلت في أعماق إنستغرام وغيرت الكثير",
		version: "350.0",
		size: "145.0 MB",
		minIOS: "iOS 15.0+",
		updatedAt: "حديثاً",
		downloads: "4.8K",
		languages: "العربية",
		bundleId: "com.burbn.instagram",
		iconURL: "https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/4b/98/0d/4b980d65-6b3e-8d1e-24a7-22e6f9814d12/Prod-0-0-1x_U007emarketing-0-7-0-85-220.png/512x512bb.jpg",
		bannerURL: nil,
		screenshotURLs: [],
		downloadURL: ""
	)

	static let featuredStarterApps: [RoomStoreApp] = [instagramBeeApp]
}

// MARK: - واجهة اليوم (بطاقات ثابتة لا تتبدل أفتاراتها)
struct RoomTodayView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@State private var selectedApp: RoomStoreApp? = nil
	@State private var showSettings = false
	@State private var showNotifications = false

	var body: some View {
		ScrollView(showsIndicators: false) {
			VStack(alignment: .leading, spacing: 20) {
				HStack(alignment: .center, spacing: 10) {
					VStack(alignment: .leading, spacing: 6) {
						Text("اليوم")
							.font(.system(size: 26, weight: .heavy))
							.foregroundStyle(.white)
							.padding(.horizontal, 22)
							.padding(.vertical, 9)
							.background(Color(white: 0.13))
							.clipShape(Capsule())
							.overlay(
								Capsule()
									.stroke(Color.white.opacity(0.12), lineWidth: 0.8)
							)
							.shadow(color: Color.accentColor.opacity(0.16), radius: 10, y: 3)

						if !viewModel.allApps.isEmpty {
							RoomCountBadge(count: viewModel.allApps.count, label: "تطبيق ولعبة")
						}
					}

					Spacer()

					RoomTopHeaderActions(
						viewModel: viewModel,
						onNotificationsTap: { showNotifications = true },
						onSettingsTap: { showSettings = true }
					)
				}
				.padding(.horizontal, 16)
				.padding(.top, 8)

				LazyVStack(spacing: 20) {
					ForEach(viewModel.todayFeatured) { app in
						TodayVisualCard(
							app: app,
							viewModel: viewModel,
							onOpenDetail: { selectedApp = app },
							onInstallTap: { viewModel.enqueueOrStartInstall(app: app) }
						)
					}
				}
				.padding(.horizontal, 16)
			}
			.padding(.top, 6)
			.padding(.bottom, viewModel.installStage != .idle ? 150 : 95)
		}
		.refreshable {
			viewModel.rotateAppsAndGamesOrder(stepCount: 5)
			await viewModel.refreshAllFromGitHub()
		}
		.background(Color.black.ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(item: $selectedApp) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.sheet(isPresented: $showNotifications) {
			RoomNotificationCenterView(viewModel: viewModel)
		}
		.sheet(isPresented: $showSettings) {
			TabEnum.view(for: .settings)
		}
	}
}

struct TodayVisualCard: View {
	let app: RoomStoreApp
	@ObservedObject var viewModel: RoomStoreViewModel
	var onOpenDetail: () -> Void
	var onInstallTap: () -> Void

	var body: some View {
		ZStack(alignment: .bottom) {
			if app.hasDistinctBanner, let banner = app.bannerURL {
				RoomCachedBackgroundView(urlString: banner, blurred: false)
					.frame(height: 430)
					.frame(maxWidth: .infinity)
					.clipped()
			} else {
				ZStack {
					RoomCachedBackgroundView(urlString: app.iconURL, blurred: true)
						.frame(height: 430)
						.frame(maxWidth: .infinity)
						.clipped()

					VStack {
						RoomAppIconView(urlString: app.iconURL, size: 112, radius: 26)
							.shadow(color: .black.opacity(0.45), radius: 14, y: 8)
							.padding(.top, 54)
						Spacer()
					}
				}
				.frame(height: 430)
			}

			LinearGradient(
				stops: [
					.init(color: .black.opacity(0.08), location: 0.0),
					.init(color: .clear, location: 0.36),
					.init(color: .black.opacity(0.68), location: 0.60),
					.init(color: Color(white: 0.08).opacity(0.96), location: 0.80),
					.init(color: Color(white: 0.08), location: 1.0)
				],
				startPoint: .top,
				endPoint: .bottom
			)

			VStack(alignment: .leading, spacing: 14) {
				HStack {
					Text("متوفر الآن • \(app.size)")
						.font(.caption2.bold())
						.foregroundStyle(.white)
						.padding(.horizontal, 10)
						.padding(.vertical, 5)
						.background(Color.black.opacity(0.55))
						.background(.ultraThinMaterial)
						.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
						.overlay(
							RoundedRectangle(cornerRadius: 8, style: .continuous)
								.stroke(Color.white.opacity(0.14), lineWidth: 0.6)
						)
					Spacer()
				}

				Spacer()

				VStack(alignment: .leading, spacing: 6) {
					Text(app.featuredTitle ?? app.subtitle)
						.font(.system(size: 20, weight: .heavy))
						.foregroundStyle(.white)
						.lineLimit(2)
						.multilineTextAlignment(.leading)

					Text(app.subtitle)
						.font(.caption.weight(.medium))
						.foregroundStyle(.white.opacity(0.78))
						.lineLimit(1)
				}

				HStack(spacing: 12) {
					RoomAppIconView(urlString: app.iconURL, size: 46, radius: 11)
						.overlay(
							RoundedRectangle(cornerRadius: 11, style: .continuous)
								.stroke(Color.white.opacity(0.14), lineWidth: 0.8)
						)

					VStack(alignment: .leading, spacing: 3) {
						Text(app.name)
							.font(.subheadline.bold())
							.foregroundStyle(.white)
							.lineLimit(1)

						Text("\(app.category == "games" ? "ألعاب مهكرة" : "تطبيقات") • \(app.version) • \(app.size)")
							.font(.caption2)
							.foregroundStyle(.white.opacity(0.7))
							.lineLimit(1)
					}

					Spacer()

					Button(action: onInstallTap) {
						if viewModel.isAppQueued(app) {
							HStack(spacing: 4) {
								Image(systemName: "clock")
									.font(.caption2)
								Text("في الطابور")
									.font(.caption.bold())
							}
							.padding(.horizontal, 14)
							.padding(.vertical, 8)
							.background(Color.white.opacity(0.16))
							.foregroundStyle(.white.opacity(0.85))
							.clipShape(Capsule())
						} else if viewModel.isAppInProgress(app) {
							ZStack {
								Circle()
									.stroke(Color.white.opacity(0.22), lineWidth: 2.5)
								Circle()
									.trim(from: 0, to: max(0.08, viewModel.progressValue))
									.stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
									.rotationEffect(.degrees(-90))
									.animation(.easeOut(duration: 0.25), value: viewModel.progressValue)
								RoundedRectangle(cornerRadius: 2)
									.fill(Color.white)
									.frame(width: 8, height: 8)
							}
							.frame(width: 32, height: 32)
						} else if viewModel.hasUpdateForApp(app) {
							Text("تحديث")
								.font(.subheadline.bold())
								.padding(.horizontal, 20)
								.padding(.vertical, 8)
								.background(Color.accentColor)
								.foregroundStyle(.white)
								.clipShape(Capsule())
						} else if viewModel.isAppOwned(app) {
							Text("ممتلك")
								.font(.subheadline.bold())
								.padding(.horizontal, 18)
								.padding(.vertical, 8)
								.background(Color.white.opacity(0.18))
								.foregroundStyle(.white.opacity(0.92))
								.clipShape(Capsule())
						} else {
							Text("تثبيت")
								.font(.subheadline.bold())
								.padding(.horizontal, 22)
								.padding(.vertical, 8)
								.background(Color.white.opacity(0.24))
								.background(.ultraThinMaterial)
								.foregroundStyle(.white)
								.clipShape(Capsule())
								.overlay(
									Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.7)
								)
						}
					}
					.buttonStyle(.plain)
				}
				.padding(.top, 2)
			}
			.padding(18)
		}
		.frame(height: 430)
		.frame(maxWidth: .infinity)
		.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
		.overlay(
			RoundedRectangle(cornerRadius: 26, style: .continuous)
				.stroke(Color.white.opacity(0.10), lineWidth: 0.8)
		)
		.contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
		.onTapGesture {
			onOpenDetail()
		}
	}
}

// MARK: - واجهة التطبيقات (تحميل تدريجي 40 تطبيقاً بدون لاك أو كراش مهما بلغ العدد)
struct RoomAppsView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@State private var selectedFilter = "all"
	@State private var visibleCount = 40
	@State private var selectedApp: RoomStoreApp? = nil
	@State private var showSettings = false
	@State private var showNotifications = false

	private struct AppFilterChip: Identifiable {
		let id: String
		let title: String
	}

	private let filters: [AppFilterChip] = [
		AppFilterChip(id: "all", title: "الكل"),
		AppFilterChip(id: "social", title: "إنستغرام وتواصل"),
		AppFilterChip(id: "media", title: "تصوير ومونتاج"),
		AppFilterChip(id: "tools", title: "أدوات"),
		AppFilterChip(id: "design", title: "تصميم وإنتاجية")
	]

	private var filteredApps: [RoomStoreApp] {
		viewModel.apps(forSubCategory: selectedFilter)
	}

	private var visibleApps: ArraySlice<RoomStoreApp> {
		filteredApps.prefix(visibleCount)
	}

	var body: some View {
		ScrollView(showsIndicators: false) {
			VStack(alignment: .leading, spacing: 18) {
				HStack(alignment: .center) {
					VStack(alignment: .leading, spacing: 4) {
						Text("التطبيقات")
							.font(.system(size: 32, weight: .bold))
							.foregroundStyle(.white)
						RoomCountBadge(count: filteredApps.count, label: "تطبيق متاح")
					}
					Spacer()
					RoomTopHeaderActions(
						viewModel: viewModel,
						onNotificationsTap: { showNotifications = true },
						onSettingsTap: { showSettings = true }
					)
				}
				.padding(.horizontal)

				ScrollView(.horizontal, showsIndicators: false) {
					HStack(spacing: 10) {
						ForEach(filters) { chip in
							let isSelected = (selectedFilter == chip.id)
							Button {
								withAnimation(.easeInOut(duration: 0.2)) {
									selectedFilter = chip.id
									visibleCount = 40
								}
							} label: {
								Text(chip.title)
									.font(.subheadline.bold())
									.padding(.horizontal, 18)
									.padding(.vertical, 9)
									.background(isSelected ? Color.accentColor : Color(white: 0.16))
									.foregroundStyle(.white)
									.clipShape(Capsule())
							}
							.buttonStyle(.plain)
						}
					}
					.padding(.horizontal)
				}

				if !filteredApps.isEmpty {
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 14) {
							ForEach(filteredApps.prefix(4)) { app in
								Button {
									selectedApp = app
								} label: {
									FeaturedHorizontalCard(app: app, badge: "تطبيق مميز")
								}
								.buttonStyle(.plain)
							}
						}
						.padding(.horizontal)
					}

					LazyVStack(alignment: .leading, spacing: 14) {
						Text(filters.first(where: { $0.id == selectedFilter })?.title ?? "جميع التطبيقات")
							.font(.title2.bold())
							.foregroundStyle(.white)
							.padding(.horizontal)

						ForEach(visibleApps) { app in
							RoomStoreAppRow(
								app: app,
								viewModel: viewModel,
								onOpenDetail: { selectedApp = app },
								onInstallTap: { viewModel.enqueueOrStartInstall(app: app) }
							)
							.padding(.horizontal)
						}

						if visibleCount < filteredApps.count {
							HStack {
								Spacer()
								ProgressView()
									.tint(.white)
								Text("جارِ تحميل المزيد...")
									.font(.caption)
									.foregroundStyle(.gray)
								Spacer()
							}
							.padding(.vertical, 14)
							.onAppear {
								visibleCount = min(visibleCount + 40, filteredApps.count)
							}
						}
					}
				} else {
					VStack(spacing: 12) {
						Image(systemName: "square.stack.3d.up")
							.font(.largeTitle)
							.foregroundStyle(.gray)
						Text("لا توجد تطبيقات في هذا القسم حالياً")
							.foregroundStyle(.gray)
					}
					.frame(maxWidth: .infinity)
					.padding(.top, 70)
				}
			}
			.padding(.top, 10)
			.padding(.bottom, viewModel.installStage != .idle ? 150 : 95)
		}
		.refreshable {
			viewModel.rotateAppsAndGamesOrder(stepCount: 5)
		}
		.background(Color.black.ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(item: $selectedApp) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.sheet(isPresented: $showNotifications) {
			RoomNotificationCenterView(viewModel: viewModel)
		}
		.sheet(isPresented: $showSettings) {
			TabEnum.view(for: .settings)
		}
	}
}

// MARK: - واجهة الألعاب (تحميل تدريجي + العدد الدقيق بالأعلى)
struct RoomGamesView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@State private var visibleCount = 40
	@State private var selectedApp: RoomStoreApp? = nil
	@State private var showSettings = false
	@State private var showNotifications = false

	var body: some View {
		ScrollView(showsIndicators: false) {
			VStack(alignment: .leading, spacing: 22) {
				HStack(alignment: .center) {
					VStack(alignment: .leading, spacing: 4) {
						Text("الألعاب")
							.font(.system(size: 32, weight: .bold))
							.foregroundStyle(.white)
						RoomCountBadge(count: viewModel.gamesList.count, label: "لعبة متاحة")
					}
					Spacer()
					RoomTopHeaderActions(
						viewModel: viewModel,
						onNotificationsTap: { showNotifications = true },
						onSettingsTap: { showSettings = true }
					)
				}
				.padding(.horizontal)

				if viewModel.gamesList.isEmpty {
					VStack(spacing: 12) {
						Image(systemName: "gamecontroller")
							.font(.largeTitle)
							.foregroundStyle(.gray)
						Text("لا توجد ألعاب مضافة حالياً")
							.foregroundStyle(.gray)
					}
					.frame(maxWidth: .infinity)
					.padding(.top, 80)
				} else {
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 14) {
							ForEach(viewModel.gamesList.prefix(4)) { game in
								Button {
									selectedApp = game
								} label: {
									FeaturedHorizontalCard(app: game, badge: "لعبة مميزة")
								}
								.buttonStyle(.plain)
							}
						}
						.padding(.horizontal)
					}

					LazyVStack(alignment: .leading, spacing: 14) {
						Text("جميع الألعاب")
							.font(.title2.bold())
							.foregroundStyle(.white)
							.padding(.horizontal)

						ForEach(viewModel.gamesList.prefix(visibleCount)) { game in
							RoomStoreAppRow(
								app: game,
								viewModel: viewModel,
								onOpenDetail: { selectedApp = game },
								onInstallTap: { viewModel.enqueueOrStartInstall(app: game) }
							)
							.padding(.horizontal)
						}

						if visibleCount < viewModel.gamesList.count {
							HStack {
								Spacer()
								ProgressView()
									.tint(.white)
								Text("جارِ تحميل المزيد...")
									.font(.caption)
									.foregroundStyle(.gray)
								Spacer()
							}
							.padding(.vertical, 14)
							.onAppear {
								visibleCount = min(visibleCount + 40, viewModel.gamesList.count)
							}
						}
					}
				}
			}
			.padding(.top, 10)
			.padding(.bottom, viewModel.installStage != .idle ? 150 : 95)
		}
		.refreshable {
			viewModel.rotateAppsAndGamesOrder(stepCount: 5)
		}
		.background(Color.black.ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(item: $selectedApp) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.sheet(isPresented: $showNotifications) {
			RoomNotificationCenterView(viewModel: viewModel)
		}
		.sheet(isPresented: $showSettings) {
			TabEnum.view(for: .settings)
		}
	}
}

struct FeaturedHorizontalCard: View {
	let app: RoomStoreApp
	let badge: String

	var body: some View {
		ZStack(alignment: .bottomLeading) {
			RoomCachedBackgroundView(urlString: app.iconURL, blurred: true)
				.frame(width: 295, height: 185)
				.clipped()

			LinearGradient(
				colors: [.black.opacity(0.15), .black.opacity(0.88)],
				startPoint: .top,
				endPoint: .bottom
			)

			VStack(alignment: .leading, spacing: 10) {
				HStack(spacing: 12) {
					RoomAppIconView(urlString: app.iconURL, size: 58, radius: 14)
						.shadow(color: .black.opacity(0.4), radius: 6, y: 3)

					VStack(alignment: .leading, spacing: 3) {
						Text("\(badge) • \(app.size)")
							.font(.caption.bold())
							.foregroundStyle(Color.accentColor)
						Text(app.name)
							.font(.title3.bold())
							.foregroundStyle(.white)
							.lineLimit(1)
					}
					Spacer()
				}

				Text(app.subtitle)
					.font(.caption)
					.foregroundStyle(.white.opacity(0.8))
					.lineLimit(1)
			}
			.padding(16)
		}
		.frame(width: 295, height: 185)
		.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
	}
}

// MARK: - واجهة البحث (تصميم App Store + زر إغلاق كيبورد X واحد)
struct RoomSearchView: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@State private var searchText = ""
	@State private var searchResults: [RoomStoreApp] = []
	@State private var totalMatchesCount: Int = 0
	@State private var visibleLimit: Int = 40
	@State private var activeCategorySheet: BrowseCat? = nil
	@State private var selectedApp: RoomStoreApp? = nil
	@State private var showSettings = false
	@State private var showNotifications = false
	@FocusState private var isSearchFocused: Bool

	struct BrowseCat: Identifiable {
		let id = UUID()
		let title: String
		let cleanTitle: String
		let key: String
		let icon: String
		let colors: [Color]
	}

	private let categories: [BrowseCat] = [
		BrowseCat(title: "التطبيقات الأكثر\nتنزيلاً", cleanTitle: "التطبيقات الأكثر تنزيلاً", key: "apps", icon: "trophy.fill", colors: [Color(red: 0.30, green: 0.72, blue: 0.96), Color(red: 0.16, green: 0.48, blue: 0.88)]),
		BrowseCat(title: "الألعاب الأكثر\nتنزيلاً", cleanTitle: "الألعاب الأكثر تنزيلاً", key: "games", icon: "gamecontroller.fill", colors: [Color(red: 0.98, green: 0.58, blue: 0.32), Color(red: 0.88, green: 0.36, blue: 0.24)]),
		BrowseCat(title: "إنستغرام\nوتواصل اجتماعي", cleanTitle: "إنستغرام وتواصل اجتماعي", key: "social", icon: "bubble.left.and.bubble.right.fill", colors: [Color(red: 0.32, green: 0.52, blue: 0.96), Color(red: 0.22, green: 0.34, blue: 0.82)]),
		BrowseCat(title: "تصوير\nومونتاج فيديو", cleanTitle: "تصوير ومونتاج فيديو", key: "media", icon: "camera.fill", colors: [Color(red: 0.96, green: 0.76, blue: 0.24), Color(red: 0.86, green: 0.52, blue: 0.14)]),
		BrowseCat(title: "تصميم\nوإنتاجية", cleanTitle: "تصميم وإنتاجية", key: "design", icon: "paperplane.fill", colors: [Color(red: 0.52, green: 0.80, blue: 0.92), Color(red: 0.32, green: 0.58, blue: 0.84)]),
		BrowseCat(title: "أدوات\nوتخصيص", cleanTitle: "أدوات وتخصيص", key: "tools", icon: "wrench.and.screwdriver.fill", colors: [Color(red: 0.30, green: 0.82, blue: 0.56), Color(red: 0.14, green: 0.62, blue: 0.42)])
	]

	private var suggestionColumns: [[RoomStoreApp]] {
		let items = Array(viewModel.allApps.prefix(12))
		var cols: [[RoomStoreApp]] = []
		var i = 0
		while i < items.count {
			let end = min(i + 3, items.count)
			cols.append(Array(items[i..<end]))
			i += 3
		}
		return cols
	}

	var body: some View {
		ScrollView(showsIndicators: false) {
			VStack(alignment: .leading, spacing: 20) {
				HStack(alignment: .center) {
					VStack(alignment: .leading, spacing: 4) {
						Text("بحث")
							.font(.system(size: 32, weight: .bold))
							.foregroundStyle(.white)
						RoomCountBadge(count: viewModel.allApps.count, label: "تطبيق ولعبة")
					}
					Spacer()
					RoomTopHeaderActions(
						viewModel: viewModel,
						onNotificationsTap: { showNotifications = true },
						onSettingsTap: { showSettings = true }
					)
				}
				.padding(.horizontal)

				HStack(spacing: 10) {
					HStack(spacing: 10) {
						Image(systemName: "magnifyingglass")
							.foregroundStyle(.gray)
						TextField("ألعاب وتطبيقات ومقالات والمزيد", text: $searchText)
							.foregroundStyle(.white)
							.focused($isSearchFocused)
						Image(systemName: "mic.fill")
							.foregroundStyle(.gray)
					}
					.padding(.horizontal, 14)
					.padding(.vertical, 11)
					.background(Color(white: 0.14))
					.clipShape(Capsule())

					if isSearchFocused || !searchText.isEmpty {
						Button {
							UIImpactFeedbackGenerator(style: .light).impactOccurred()
							searchText = ""
							isSearchFocused = false
						} label: {
							Circle()
								.fill(Color(white: 0.18))
								.frame(width: 42, height: 42)
								.overlay(
									Image(systemName: "xmark")
										.font(.system(size: 16, weight: .bold))
										.foregroundStyle(.white)
								)
						}
						.buttonStyle(.plain)
						.transition(.scale.combined(with: .opacity))
					}
				}
				.padding(.horizontal)
				.animation(.easeInOut(duration: 0.2), value: isSearchFocused)

				if searchText.isEmpty {
					VStack(alignment: .leading, spacing: 12) {
						HStack(spacing: 6) {
							Text("مقترحات")
								.font(.title2.bold())
								.foregroundStyle(.white)
							Image(systemName: "chevron.left")
								.font(.headline.bold())
								.foregroundStyle(.gray)
						}
						.padding(.horizontal)

						ScrollView(.horizontal, showsIndicators: false) {
							HStack(alignment: .top, spacing: 14) {
								ForEach(Array(suggestionColumns.enumerated()), id: \.offset) { _, col in
									VStack(spacing: 12) {
										ForEach(col) { app in
											HStack(spacing: 12) {
												RoomAppIconView(urlString: app.iconURL, size: 54, radius: 13)
												VStack(alignment: .leading, spacing: 3) {
													Text(app.name)
														.font(.subheadline.bold())
														.foregroundStyle(.white)
														.lineLimit(1)
													Text(app.subtitle)
														.font(.caption2)
														.foregroundStyle(.gray)
														.lineLimit(1)
												}
												Spacer(minLength: 6)
												RoomAppActionBadge(
													app: app,
													viewModel: viewModel,
													onTap: { viewModel.enqueueOrStartInstall(app: app) }
												)
											}
											.contentShape(Rectangle())
											.onTapGesture {
												isSearchFocused = false
												selectedApp = app
											}
										}
									}
									.frame(width: 305)
								}
							}
							.padding(.horizontal)
						}
					}

					VStack(alignment: .leading, spacing: 12) {
						HStack(spacing: 4) {
							Text("تصفح")
								.font(.title2.bold())
								.foregroundStyle(.white)
							Image(systemName: "chevron.left")
								.font(.headline.bold())
								.foregroundStyle(.gray)
						}
						.padding(.horizontal)

						LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
							ForEach(categories) { cat in
								Button {
									UIImpactFeedbackGenerator(style: .light).impactOccurred()
									isSearchFocused = false
									activeCategorySheet = cat
								} label: {
									ZStack {
										LinearGradient(colors: cat.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
										VStack {
											HStack {
												Spacer()
												Image(systemName: cat.icon)
													.font(.system(size: 28, weight: .semibold))
													.foregroundStyle(.white.opacity(0.88))
											}
											Spacer()
											HStack {
												Text(cat.title)
													.font(.system(size: 15, weight: .bold))
													.foregroundStyle(.white)
													.multilineTextAlignment(.leading)
													.lineLimit(2)
												Spacer()
											}
										}
										.padding(12)
									}
									.frame(height: 108)
									.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
								}
								.buttonStyle(.plain)
							}
						}
						.padding(.horizontal)
					}
				} else {
					VStack(alignment: .leading, spacing: 12) {
						Text("نتائج البحث (\(RoomNumberFormatter.format(totalMatchesCount)))")
							.font(.title3.bold())
							.foregroundStyle(.white)
							.padding(.horizontal)

						LazyVStack(spacing: 12) {
							ForEach(searchResults.prefix(visibleLimit)) { app in
								HStack(spacing: 12) {
									RoomAppIconView(urlString: app.iconURL, size: 60, radius: 14)

									VStack(alignment: .leading, spacing: 4) {
										Text(app.name)
											.font(.headline)
											.foregroundStyle(.white)
											.lineLimit(1)
										Text("\(app.subtitle) • \(app.size)")
											.font(.caption)
											.foregroundStyle(.gray)
											.lineLimit(1)
									}
									Spacer()
									RoomAppActionBadge(
										app: app,
										viewModel: viewModel,
										onTap: { viewModel.enqueueOrStartInstall(app: app) }
									)
								}
								.padding(10)
								.background(Color(white: 0.11))
								.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
								.contentShape(Rectangle())
								.onTapGesture {
									isSearchFocused = false
									selectedApp = app
								}
							}

							if visibleLimit < searchResults.count {
								HStack {
									Spacer()
									ProgressView().tint(.white)
									Spacer()
								}
								.padding(.vertical, 10)
								.onAppear {
									visibleLimit = min(visibleLimit + 40, searchResults.count)
								}
							}
						}
						.padding(.horizontal)
					}
				}
			}
			.padding(.top, 10)
			.padding(.bottom, viewModel.installStage != .idle ? 150 : 95)
		}
		.scrollDismissesKeyboard(.interactively)
		.task(id: "\(searchText)_\(viewModel.allApps.count)") {
			let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
			visibleLimit = 40
			if query.isEmpty {
				searchResults = []
				totalMatchesCount = 0
				return
			}
			try? await Task.sleep(nanoseconds: 180_000_000)
			if Task.isCancelled { return }
			let snapshot = viewModel.allApps
			let outcome = await Task.detached(priority: .userInitiated) { () -> ([RoomStoreApp], Int) in
				var found: [RoomStoreApp] = []
				var count = 0
				for app in snapshot {
					if app.name.localizedCaseInsensitiveContains(query) || app.subtitle.localizedCaseInsensitiveContains(query) {
						count += 1
						if found.count < 200 {
							found.append(app)
						}
					}
				}
				return (found, count)
			}.value
			if !Task.isCancelled {
				searchResults = outcome.0
				totalMatchesCount = outcome.1
			}
		}
		.background(Color.black.ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(item: $activeCategorySheet) { cat in
			RoomCategoryAppsSheet(category: cat, viewModel: viewModel)
		}
		.sheet(item: $selectedApp) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.sheet(isPresented: $showNotifications) {
			RoomNotificationCenterView(viewModel: viewModel)
		}
		.sheet(isPresented: $showSettings) {
			TabEnum.view(for: .settings)
		}
	}
}

struct RoomCategoryAppsSheet: View {
	let category: RoomSearchView.BrowseCat
	@ObservedObject var viewModel: RoomStoreViewModel

	@Environment(\.dismiss) private var dismiss
	@State private var localSearch = ""
	@State private var displayedApps: [RoomStoreApp] = []
	@State private var totalInCategory: Int = 0
	@State private var visibleCount = 40
	@State private var selectedApp: RoomStoreApp? = nil

	var body: some View {
		NavigationStack {
			ZStack {
				Color.black.ignoresSafeArea()

				ScrollView(showsIndicators: false) {
					VStack(spacing: 16) {
						ZStack {
							LinearGradient(
								colors: category.colors,
								startPoint: .topLeading,
								endPoint: .bottomTrailing
							)

							HStack(spacing: 14) {
								RoundedRectangle(cornerRadius: 16, style: .continuous)
									.fill(Color.white.opacity(0.20))
									.frame(width: 58, height: 58)
									.overlay(
										Image(systemName: category.icon)
											.font(.system(size: 26, weight: .bold))
											.foregroundStyle(.white)
									)

								VStack(alignment: .leading, spacing: 4) {
									Text(category.cleanTitle)
										.font(.title3.bold())
										.foregroundStyle(.white)

									Text("\(RoomNumberFormatter.format(totalInCategory)) تطبيق متاح للتثبيت المباشر")
										.font(.caption)
										.foregroundStyle(.white.opacity(0.85))
								}

								Spacer()
							}
							.padding(18)
						}
						.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
						.padding(.horizontal, 16)
						.padding(.top, 8)

						HStack(spacing: 10) {
							Image(systemName: "magnifyingglass")
								.foregroundStyle(.gray)
							TextField("ابحث داخل \(category.cleanTitle)...", text: $localSearch)
								.foregroundStyle(.white)
							if !localSearch.isEmpty {
								Button { localSearch = "" } label: {
									Image(systemName: "xmark.circle.fill")
										.foregroundStyle(.gray)
								}
							}
						}
						.padding(.horizontal, 12)
						.padding(.vertical, 10)
						.background(Color(white: 0.12))
						.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
						.padding(.horizontal, 16)

						if displayedApps.isEmpty {
							VStack(spacing: 12) {
								Image(systemName: category.icon)
									.font(.system(size: 36))
									.foregroundStyle(.gray)
								Text("لا توجد تطبيقات في هذا القسم حالياً")
									.font(.headline)
									.foregroundStyle(.white)
								Text("سيتم إضافة تطبيقات جديدة قريباً في متجر Room.")
									.font(.caption)
									.foregroundStyle(.gray)
							}
							.frame(maxWidth: .infinity)
							.padding(.top, 60)
						} else {
							LazyVStack(spacing: 12) {
								ForEach(displayedApps.prefix(visibleCount)) { app in
									RoomStoreAppRow(
										app: app,
										viewModel: viewModel,
										onOpenDetail: { selectedApp = app },
										onInstallTap: { viewModel.enqueueOrStartInstall(app: app) }
									)
									.padding(12)
									.background(Color(white: 0.10))
									.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
								}

								if visibleCount < displayedApps.count {
									HStack {
										Spacer()
										ProgressView().tint(.white)
										Spacer()
									}
									.padding(.vertical, 12)
									.onAppear {
										visibleCount = min(visibleCount + 40, displayedApps.count)
									}
								}
							}
							.padding(.horizontal, 16)
						}
					}
					.padding(.bottom, 40)
				}
			}
			.navigationTitle(category.cleanTitle)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					Button {
						dismiss()
					} label: {
						Circle()
							.fill(Color(white: 0.16))
							.frame(width: 34, height: 34)
							.overlay(
								Image(systemName: "xmark")
									.font(.caption.bold())
									.foregroundStyle(.white)
							)
					}
				}
			}
		}
		.task(id: "\(localSearch)_\(viewModel.allApps.count)") {
			let base = viewModel.apps(forBrowseCategoryKey: category.key)
			let query = localSearch.trimmingCharacters(in: .whitespacesAndNewlines)
			visibleCount = 40
			if query.isEmpty {
				displayedApps = base
				totalInCategory = base.count
				return
			}
			try? await Task.sleep(nanoseconds: 160_000_000)
			if Task.isCancelled { return }
			let filtered = await Task.detached(priority: .userInitiated) {
				base.filter {
					$0.name.localizedCaseInsensitiveContains(query) ||
					$0.subtitle.localizedCaseInsensitiveContains(query)
				}
			}.value
			if !Task.isCancelled {
				displayedApps = filtered
				totalInCategory = filtered.count
			}
		}
		.sheet(item: $selectedApp) { app in
			RoomAppDetailView(app: app, viewModel: viewModel)
		}
		.environment(\.layoutDirection, .rightToLeft)
		.preferredColorScheme(.dark)
	}
}

// MARK: - بطاقة صورة المعاينة الذكية (عرضية للعريض، وطولية للطويل تلقائياً)
private struct RoomAdaptiveScreenshotCard: View {
	let urlString: String
	var onTap: () -> Void

	@State private var loadedImage: UIImage? = nil

	private var isLandscape: Bool {
		guard let img = loadedImage ?? RoomImageCache.shared.cachedImage(for: urlString) else {
			return false
		}
		return img.size.width > (img.size.height * 1.05)
	}

	private var cardWidth: CGFloat {
		isLandscape ? 320 : 195
	}

	private var cardHeight: CGFloat {
		isLandscape ? 195 : 390
	}

	var body: some View {
		Button(action: onTap) {
			ZStack {
				if let img = loadedImage ?? RoomImageCache.shared.cachedImage(for: urlString) {
					Image(uiImage: img)
						.resizable()
						.scaledToFill()
				} else {
					RoundedRectangle(cornerRadius: 18, style: .continuous)
						.fill(Color(white: 0.14))
						.overlay(
							ProgressView()
								.tint(.white)
						)
				}
			}
			.frame(width: cardWidth, height: cardHeight)
			.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
			.overlay(
				RoundedRectangle(cornerRadius: 18, style: .continuous)
					.stroke(Color.white.opacity(0.14), lineWidth: 0.8)
			)
			.animation(.easeInOut(duration: 0.2), value: isLandscape)
		}
		.buttonStyle(.plain)
		.task(id: urlString) {
			if let cached = RoomImageCache.shared.cachedImage(for: urlString) {
				loadedImage = cached
				return
			}
			loadedImage = nil
			if let fetched = await RoomImageCache.shared.loadImage(from: urlString) {
				loadedImage = fetched
			}
		}
	}
}

// MARK: - واجهة تفاصيل التطبيق (تصميم Apple App Store الكامل)
struct RoomAppDetailView: View {
	let app: RoomStoreApp
	@ObservedObject var viewModel: RoomStoreViewModel

	@Environment(\.dismiss) private var dismiss
	@Environment(\.managedObjectContext) private var viewContext
	@State private var copiedBundle = false
	@State private var showReportAlert = false
	@State private var showQueueSheet = false
	@State private var selectedSimilarApp: RoomStoreApp? = nil
	@State private var selectedScreenshotURL: String? = nil

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>

	private var activeCertificate: CertificatePair? {
		let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		if certificates.indices.contains(storedCert) {
			return certificates[storedCert]
		}
		return certificates.first
	}

	private var similarApps: [RoomStoreApp] {
		var result: [RoomStoreApp] = []
		result.reserveCapacity(10)
		for item in viewModel.allApps {
			if item.id != app.id {
				result.append(item)
				if result.count == 10 { break }
			}
		}
		return result
	}

	private var isThisAppActive: Bool {
		viewModel.activeApp?.id == app.id && viewModel.installStage != .idle
	}

	private var isThisAppQueued: Bool {
		viewModel.isAppQueued(app)
	}

	private var percentInt: Int {
		Int(min(max(viewModel.progressValue * 100, 0), 100))
	}

	private var displayScreenshots: [String] {
		viewModel.screenshots(for: app)
	}

	var body: some View {
		ZStack(alignment: .top) {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(alignment: .leading, spacing: 20) {
					ZStack(alignment: .bottom) {
						RoomCachedBackgroundView(urlString: app.bannerURL ?? app.iconURL, blurred: true)
							.frame(height: 170)
							.frame(maxWidth: .infinity)
							.clipped()
							.overlay(
								LinearGradient(
									colors: [.black.opacity(0.25), .black.opacity(0.85), .black],
									startPoint: .top,
									endPoint: .bottom
								)
							)
					}

					HStack(alignment: .top, spacing: 16) {
						RoomAppIconView(urlString: app.iconURL, size: 108, radius: 24)
							.overlay(
								RoundedRectangle(cornerRadius: 24, style: .continuous)
									.stroke(Color.white.opacity(0.14), lineWidth: 0.8)
							)
							.shadow(color: .black.opacity(0.5), radius: 10, y: 5)

						VStack(alignment: .leading, spacing: 6) {
							Text(app.name)
								.font(.system(size: 22, weight: .bold))
								.foregroundStyle(.white)
								.lineLimit(2)

							Text(app.subtitle)
								.font(.subheadline)
								.foregroundStyle(.gray)
								.lineLimit(2)

							Spacer(minLength: 6)

							HStack(spacing: 10) {
								Button {
									if isThisAppActive && viewModel.installStage == .installing {
										viewModel.reopenNativeInstallPrompt()
									} else {
										viewModel.enqueueOrStartInstall(
											app: app,
											certificate: activeCertificate,
											context: viewContext
										)
									}
								} label: {
									HStack(spacing: 6) {
										if isThisAppActive && viewModel.installStage == .downloading {
											Text("تحميل \(percentInt)%")
										} else if isThisAppActive && viewModel.installStage == .signing {
											Text("توقيع \(percentInt)%")
										} else if isThisAppActive && viewModel.installStage == .installing {
											ProgressView().tint(.white).scaleEffect(0.8)
											Text("تثبيت...")
										} else if isThisAppActive && viewModel.installStage == .installed {
											Image(systemName: "checkmark")
											Text("تم")
										} else if isThisAppQueued {
											Text("في الطابور")
										} else {
											Text(viewModel.hasUpdateForApp(app) ? "تحديث" : "تثبيت")
										}
									}
									.font(.subheadline.bold())
									.foregroundStyle(.white)
									.padding(.horizontal, 24)
									.padding(.vertical, 9)
									.background(
										app.downloadURL.isEmpty
											? Color.gray
											: (isThisAppActive && viewModel.installStage == .installed
												? Color.green
												: Color(red: 0.04, green: 0.52, blue: 1.0))
									)
									.clipShape(Capsule())
								}
								.disabled(
									app.downloadURL.isEmpty
										|| isThisAppQueued
										|| (isThisAppActive && (viewModel.installStage == .downloading || viewModel.installStage == .signing))
								)

								Spacer()

								Button {
									viewModel.toggleFavorite(app)
								} label: {
									let isFav = viewModel.favoriteIDs.contains(app.id)
									Image(systemName: isFav ? "heart.fill" : "heart")
										.font(.title3)
										.foregroundStyle(isFav ? .pink : Color(red: 0.04, green: 0.52, blue: 1.0))
								}

								if let shareURL = URL(string: app.downloadURL), !app.downloadURL.isEmpty {
									ShareLink(item: shareURL) {
										Image(systemName: "square.and.arrow.up")
											.font(.title3)
											.foregroundStyle(Color(red: 0.04, green: 0.52, blue: 1.0))
									}
								}
							}
						}
					}
					.padding(.horizontal)
					.padding(.top, -36)

					Divider().background(Color.white.opacity(0.12)).padding(.horizontal)

					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 0) {
							AppStoreStatColumn(top: "التقييمات", middle: "4.9", bottom: "★★★★★")
							Divider().frame(height: 36).background(Color.white.opacity(0.15))
							AppStoreStatColumn(top: "الإصدار", middle: app.version, bottom: app.safeUpdatedAt)
							Divider().frame(height: 36).background(Color.white.opacity(0.15))
							AppStoreStatColumn(top: "الحجم", middle: app.size, bottom: "حجم الملف")
							Divider().frame(height: 36).background(Color.white.opacity(0.15))
							AppStoreStatColumn(top: "الفئة", middle: app.category == "games" ? "ألعاب" : "تطبيقات", bottom: "معدّل")
							Divider().frame(height: 36).background(Color.white.opacity(0.15))
							AppStoreStatColumn(top: "التحميلات", middle: app.safeDownloads, bottom: "تنزيل")
						}
						.padding(.horizontal)
					}

					Divider().background(Color.white.opacity(0.12)).padding(.horizontal)

					VStack(alignment: .leading, spacing: 8) {
						HStack {
							Text("ما الجديد")
								.font(.title3.bold())
								.foregroundStyle(.white)
							Spacer()
							Text("الإصدار \(app.version)")
								.font(.caption)
								.foregroundStyle(.gray)
						}

						Text(app.safeDescription)
							.font(.subheadline)
							.foregroundStyle(Color.white.opacity(0.85))
							.lineSpacing(5)
					}
					.padding(.horizontal)

					if !displayScreenshots.isEmpty {
						VStack(alignment: .leading, spacing: 10) {
							Text("معاينة")
								.font(.title3.bold())
								.foregroundStyle(.white)
								.padding(.horizontal)

							ScrollView(.horizontal, showsIndicators: false) {
								HStack(spacing: 12) {
									ForEach(displayScreenshots, id: \.self) { shotURL in
										RoomAdaptiveScreenshotCard(urlString: shotURL) {
											selectedScreenshotURL = shotURL
										}
									}
								}
								.padding(.horizontal)
							}
						}
					}

					Divider().background(Color.white.opacity(0.12)).padding(.horizontal)

					VStack(alignment: .leading, spacing: 10) {
						Text("التقييمات والمراجعات")
							.font(.title3.bold())
							.foregroundStyle(.white)

						HStack(alignment: .center, spacing: 16) {
							VStack(spacing: 2) {
								Text("4.9")
									.font(.system(size: 46, weight: .heavy))
									.foregroundStyle(.white)
								Text("من 5")
									.font(.caption.bold())
									.foregroundStyle(.gray)
							}

							VStack(alignment: .leading, spacing: 4) {
								HStack(spacing: 3) {
									ForEach(0..<5, id: \.self) { _ in
										Image(systemName: "star.fill")
											.font(.caption)
											.foregroundStyle(.white)
									}
								}
								Text("نسخة موثوقة ومجربة في متجر Room")
									.font(.caption)
									.foregroundStyle(.gray)
							}
							Spacer()
						}
						.padding(14)
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
					}
					.padding(.horizontal)

					Divider().background(Color.white.opacity(0.12)).padding(.horizontal)

					VStack(alignment: .leading, spacing: 12) {
						Text("معلومات")
							.font(.title3.bold())
							.foregroundStyle(.white)

						VStack(spacing: 0) {
							AppStoreInfoRow(title: "الحجم", value: app.size)
							Divider().background(Color.white.opacity(0.1))
							AppStoreInfoRow(title: "الفئة", value: app.category == "games" ? "ألعاب مهكرة" : "تطبيقات معدلة")
							Divider().background(Color.white.opacity(0.1))
							AppStoreInfoRow(title: "التوافق", value: viewModel.deviceCompatibilityText)
							Divider().background(Color.white.opacity(0.1))
							AppStoreInfoRow(title: "اللغات", value: app.safeLanguages)
							Divider().background(Color.white.opacity(0.1))

							HStack {
								Text("المعرّف")
									.font(.subheadline)
									.foregroundStyle(.gray)
								Spacer()
								Text(app.safeBundleId)
									.font(.system(.caption, design: .monospaced))
									.foregroundStyle(.white)
									.lineLimit(1)
								Button {
									UIPasteboard.general.string = app.safeBundleId
									withAnimation { copiedBundle = true }
									DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
										withAnimation { copiedBundle = false }
									}
								} label: {
									Text(copiedBundle ? "تم" : "نسخ")
										.font(.caption2.bold())
										.padding(.horizontal, 10)
										.padding(.vertical, 5)
										.background(Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.2))
										.foregroundStyle(Color(red: 0.04, green: 0.52, blue: 1.0))
										.clipShape(Capsule())
								}
							}
							.padding(.vertical, 12)
						}
					}
					.padding(.horizontal)

					if !similarApps.isEmpty {
						VStack(alignment: .leading, spacing: 12) {
							Text("ربما يعجبك أيضاً")
								.font(.title3.bold())
								.foregroundStyle(.white)
								.padding(.horizontal)

							ScrollView(.horizontal, showsIndicators: false) {
								HStack(spacing: 14) {
									ForEach(similarApps) { item in
										Button {
											selectedSimilarApp = item
										} label: {
											VStack(spacing: 6) {
												RoomAppIconView(urlString: item.iconURL, size: 68, radius: 16)
												Text(item.name)
													.font(.caption2)
													.foregroundStyle(.white)
													.lineLimit(1)
													.frame(width: 72)
											}
										}
										.buttonStyle(.plain)
									}
								}
								.padding(.horizontal)
							}
						}
					}

					Button {
						showReportAlert = true
					} label: {
						HStack(spacing: 10) {
							Image(systemName: "flag")
								.foregroundStyle(.orange)
							Text("الإبلاغ عن مشكلة")
								.font(.subheadline)
								.foregroundStyle(.orange)
							Spacer()
							Image(systemName: "chevron.left")
								.font(.caption.bold())
								.foregroundStyle(.gray)
						}
						.padding(14)
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
					}
					.padding(.horizontal)
				}
				.padding(.bottom, viewModel.installStage != .idle ? 120 : 50)
			}
			.ignoresSafeArea(edges: .top)

			HStack {
				Button { dismiss() } label: {
					Circle()
						.fill(Color.black.opacity(0.65))
						.frame(width: 38, height: 38)
						.overlay(
							Image(systemName: "chevron.right")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						)
				}
				Spacer()
			}
			.padding(.horizontal)
			.padding(.top, 10)

			if viewModel.installStage != .idle, let activeItem = viewModel.activeApp {
				VStack {
					Spacer()
					RoomFloatingInstallBar(
						app: activeItem,
						viewModel: viewModel,
						onTap: { showQueueSheet = true },
						onActionTap: { viewModel.reopenNativeInstallPrompt() }
					)
					.padding(.horizontal)
					.padding(.bottom, 16)
				}
				.transition(.move(edge: .bottom).combined(with: .opacity))
			}
		}
		.task(id: app.id) {
			await viewModel.loadScreenshotsIfNeeded(for: app)
		}
		.environment(\.layoutDirection, .rightToLeft)
		.sheet(isPresented: $showQueueSheet) {
			RoomInstallQueueSheet(viewModel: viewModel)
				.presentationDetents([.height(290), .medium])
				.presentationDragIndicator(.visible)
		}
		.sheet(item: $selectedSimilarApp) { nextApp in
			RoomAppDetailView(app: nextApp, viewModel: viewModel)
		}
		.fullScreenCover(isPresented: Binding(
			get: { selectedScreenshotURL != nil },
			set: { if !$0 { selectedScreenshotURL = nil } }
		)) {
			ZStack(alignment: .topLeading) {
				Color.black.ignoresSafeArea()
				if let urlStr = selectedScreenshotURL {
					RoomFullScreenScreenshotView(urlString: urlStr)
				}
				Button {
					selectedScreenshotURL = nil
				} label: {
					Circle()
						.fill(Color.white.opacity(0.18))
						.frame(width: 38, height: 38)
						.overlay(
							Image(systemName: "xmark")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						)
				}
				.padding(20)
			}
		}
		.alert("تنبيه التثبيت", isPresented: Binding(
			get: { viewModel.errorMessage != nil },
			set: { if !$0 { viewModel.errorMessage = nil } }
		)) {
			Button("حسناً", role: .cancel) {
				viewModel.errorMessage = nil
			}
		} message: {
			Text(viewModel.errorMessage ?? "")
		}
		.alert("الإبلاغ عن مشكلة", isPresented: $showReportAlert) {
			Button("حسناً", role: .cancel) { }
		} message: {
			Text("تم إرسال بلاغك بخصوص \(app.name) وسيتم فحص الرابط قريباً.")
		}
	}
}

private struct AppStoreStatColumn: View {
	let top: String
	let middle: String
	let bottom: String

	var body: some View {
		VStack(spacing: 4) {
			Text(top)
				.font(.system(size: 10, weight: .semibold))
				.foregroundStyle(.gray)
			Text(middle)
				.font(.system(size: 18, weight: .bold))
				.foregroundStyle(Color.white.opacity(0.9))
				.lineLimit(1)
			Text(bottom)
				.font(.system(size: 10))
				.foregroundStyle(.gray)
				.lineLimit(1)
		}
		.frame(minWidth: 88)
		.padding(.horizontal, 8)
	}
}

private struct AppStoreInfoRow: View {
	let title: String
	let value: String

	var body: some View {
		HStack {
			Text(title)
				.font(.subheadline)
				.foregroundStyle(.gray)
			Spacer()
			Text(value)
				.font(.subheadline)
				.foregroundStyle(.white)
				.multilineTextAlignment(.trailing)
		}
		.padding(.vertical, 12)
	}
}

private struct RoomFullScreenScreenshotView: View {
	let urlString: String
	@State private var loadedImage: UIImage? = nil

	var body: some View {
		Group {
			if let img = loadedImage ?? RoomImageCache.shared.cachedImage(for: urlString) {
				Image(uiImage: img)
					.resizable()
					.scaledToFit()
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				ProgressView().tint(.white)
			}
		}
		.task(id: urlString) {
			if let cached = RoomImageCache.shared.cachedImage(for: urlString) {
				loadedImage = cached
				return
			}
			loadedImage = await RoomImageCache.shared.loadImage(from: urlString)
		}
	}
}

struct RoomInstallQueueSheet: View {
	@ObservedObject var viewModel: RoomStoreViewModel
	@Environment(\.dismiss) private var dismiss

	private var percentInt: Int {
		Int(min(max(viewModel.progressValue * 100, 0), 100))
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack(alignment: .top) {
				VStack(alignment: .leading, spacing: 4) {
					Text("طابور التثبيت")
						.font(.title3.bold())
						.foregroundStyle(.white)
					Text("تثبت التطبيقات واحداً تلو الآخر. يمكنك مواصلة التصفح في المتجر.")
						.font(.caption)
						.foregroundStyle(.gray)
				}

				Spacer()

				Button {
					dismiss()
				} label: {
					Circle()
						.fill(Color.white.opacity(0.12))
						.frame(width: 30, height: 30)
						.overlay(
							Image(systemName: "xmark")
								.font(.caption.bold())
								.foregroundStyle(.white.opacity(0.85))
						)
				}
			}
			.padding(.top, 18)

			if viewModel.activeApp == nil && viewModel.queuedApps.isEmpty {
				VStack(spacing: 6) {
					Text("الطابور فارغ")
						.font(.headline)
						.foregroundStyle(.white)
					Text("يظهر هنا أي تطبيق تثبته.")
						.font(.caption)
						.foregroundStyle(.gray)
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 34)
				.background(Color(white: 0.12))
				.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
			} else {
				ScrollView(showsIndicators: false) {
					VStack(spacing: 10) {
						if let current = viewModel.activeApp, viewModel.installStage != .idle {
							HStack(spacing: 12) {
								RoomAppIconView(urlString: current.iconURL, size: 46, radius: 12)

								VStack(alignment: .leading, spacing: 5) {
									Text(current.name)
										.font(.subheadline.bold())
										.foregroundStyle(.white)
										.lineLimit(1)

									if viewModel.installStage == .installed {
										Text("تم التثبيت ✓")
											.font(.caption.bold())
											.foregroundStyle(.green)
									} else if viewModel.installStage == .installing {
										Text("جاري الترقية والتثبيت")
											.font(.caption)
											.foregroundStyle(Color.accentColor)
									} else if viewModel.installStage == .downloading {
										Text("جارِ التحميل \(percentInt)%")
											.font(.caption)
											.foregroundStyle(.gray)
									} else {
										Text("جارِ التوقيع \(percentInt)%")
											.font(.caption)
											.foregroundStyle(.gray)
									}

									GeometryReader { geo in
										ZStack(alignment: .leading) {
											Capsule()
												.fill(Color.white.opacity(0.14))
												.frame(height: 3.5)
											Capsule()
												.fill(viewModel.installStage == .installed ? Color.green : Color.accentColor)
												.frame(width: max(8, geo.size.width * viewModel.progressValue), height: 3.5)
										}
									}
									.frame(height: 4)
								}

								Spacer()

								Button {
									viewModel.cancelSilentInstall()
								} label: {
									Text("إزالة")
										.font(.caption.bold())
										.padding(.horizontal, 12)
										.padding(.vertical, 7)
										.background(Color.white.opacity(0.12))
										.foregroundStyle(.white)
										.clipShape(Capsule())
								}
							}
							.padding(12)
							.background(Color(white: 0.13))
							.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
						}

						ForEach(viewModel.queuedApps) { queued in
							HStack(spacing: 12) {
								RoomAppIconView(urlString: queued.iconURL, size: 44, radius: 11)

								VStack(alignment: .leading, spacing: 3) {
									Text(queued.name)
										.font(.subheadline.bold())
										.foregroundStyle(.white)
										.lineLimit(1)
									Text("في الانتظار • \(queued.size)")
										.font(.caption)
										.foregroundStyle(.gray)
								}

								Spacer()

								Button {
									viewModel.removeFromQueue(queued)
								} label: {
									Text("إزالة")
										.font(.caption.bold())
										.padding(.horizontal, 12)
										.padding(.vertical, 7)
										.background(Color.white.opacity(0.12))
										.foregroundStyle(.white)
										.clipShape(Capsule())
								}
							}
							.padding(12)
							.background(Color(white: 0.11))
							.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
						}
					}
				}
			}

			Spacer(minLength: 0)
		}
		.padding(.horizontal, 18)
		.background(Color(white: 0.08).ignoresSafeArea())
		.environment(\.layoutDirection, .rightToLeft)
	}
}

struct RoomFloatingInstallBar: View {
	let app: RoomStoreApp
	@ObservedObject var viewModel: RoomStoreViewModel
	var onTap: () -> Void
	var onActionTap: () -> Void

	private var percentInt: Int {
		Int(min(max(viewModel.progressValue * 100, 0), 100))
	}

	var body: some View {
		HStack(spacing: 12) {
			Button(action: onTap) {
				HStack(spacing: 12) {
					RoomAppIconView(urlString: app.iconURL, size: 44, radius: 12)

					VStack(alignment: .leading, spacing: 5) {
						HStack(spacing: 6) {
							Text(app.name)
								.font(.subheadline.bold())
								.foregroundStyle(.white)
								.lineLimit(1)

							if !viewModel.queuedApps.isEmpty {
								Text("+\(viewModel.queuedApps.count)")
									.font(.system(size: 10, weight: .bold))
									.padding(.horizontal, 6)
									.padding(.vertical, 2)
									.background(Color.accentColor.opacity(0.28))
									.foregroundStyle(Color.accentColor)
									.clipShape(Capsule())
							}
						}

						if viewModel.installStage == .installed {
							HStack(spacing: 4) {
								Text("تم التثبيت ✓")
									.foregroundStyle(.green)
									.fontWeight(.semibold)
							}
							.font(.caption)
						} else if viewModel.installStage == .installing {
							HStack(spacing: 4) {
								Text("جاري الترقية والتثبيت")
									.foregroundStyle(Color.accentColor)
									.fontWeight(.semibold)
							}
							.font(.caption)
							.lineLimit(1)
						} else if viewModel.installStage == .downloading {
							Text("جارِ التحميل \(percentInt)%")
								.font(.caption)
								.foregroundStyle(.gray)
						} else {
							Text("جارِ التوقيع \(percentInt)%")
								.font(.caption)
								.foregroundStyle(.gray)
						}

						GeometryReader { geo in
							ZStack(alignment: .leading) {
								Capsule()
									.fill(Color.white.opacity(0.14))
									.frame(height: 4)
								Capsule()
									.fill(viewModel.installStage == .installed || viewModel.installStage == .installing ? Color.green : Color.accentColor)
									.frame(width: max(8, geo.size.width * viewModel.progressValue), height: 4)
									.animation(.easeOut(duration: 0.25), value: viewModel.progressValue)
							}
						}
						.frame(height: 4)
					}
				}
			}
			.buttonStyle(.plain)

			Spacer()

			if viewModel.installStage == .installing {
				Button(action: onActionTap) {
					Text("تثبيت")
						.font(.caption.bold())
						.padding(.horizontal, 14)
						.padding(.vertical, 7)
						.background(Color.white)
						.foregroundStyle(.black)
						.clipShape(Capsule())
				}
			}

			Button {
				viewModel.cancelSilentInstall()
			} label: {
				Circle()
					.fill(Color.white.opacity(0.14))
					.frame(width: 30, height: 30)
					.overlay(
						Image(systemName: "xmark")
							.font(.caption2.bold())
							.foregroundStyle(.white.opacity(0.88))
					)
			}
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 11)
		.background(Color(white: 0.14).opacity(0.98))
		.overlay(
			RoundedRectangle(cornerRadius: 20, style: .continuous)
				.stroke(Color.white.opacity(0.12), lineWidth: 1)
		)
		.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
		.shadow(color: .black.opacity(0.60), radius: 16, y: 8)
		.environment(\.layoutDirection, .rightToLeft)
	}
}

struct RoomAppActionBadge: View {
	let app: RoomStoreApp
	@ObservedObject var viewModel: RoomStoreViewModel
	var lightStyle: Bool = false
	var onTap: () -> Void = {}

	var body: some View {
		Button(action: onTap) {
			if viewModel.isAppQueued(app) {
				HStack(spacing: 4) {
					Image(systemName: "clock")
						.font(.caption2)
					Text("في الطابور")
						.font(.caption.bold())
				}
				.padding(.horizontal, 12)
				.padding(.vertical, 6)
				.background(Color.white.opacity(0.12))
				.foregroundStyle(.gray)
				.clipShape(Capsule())
			} else if viewModel.isAppInProgress(app) {
				ZStack {
					Circle()
						.stroke(Color.white.opacity(0.18), lineWidth: 2.5)
					Circle()
						.trim(from: 0, to: max(0.08, viewModel.progressValue))
						.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
						.rotationEffect(.degrees(-90))
						.animation(.easeOut(duration: 0.25), value: viewModel.progressValue)
					RoundedRectangle(cornerRadius: 2)
						.fill(Color.accentColor)
						.frame(width: 8, height: 8)
				}
				.frame(width: 30, height: 30)
			} else if viewModel.hasUpdateForApp(app) {
				Text("تحديث")
					.font(.subheadline.bold())
					.padding(.horizontal, 18)
					.padding(.vertical, 6)
					.background(Color.accentColor)
					.foregroundStyle(.white)
					.clipShape(Capsule())
			} else if viewModel.isAppOwned(app) {
				Text("ممتلك")
					.font(.subheadline.bold())
					.padding(.horizontal, 16)
					.padding(.vertical, 6)
					.background(lightStyle ? Color.white.opacity(0.18) : Color.white.opacity(0.1))
					.foregroundStyle(lightStyle ? .white.opacity(0.9) : .gray)
					.clipShape(Capsule())
			} else {
				Text("تثبيت")
					.font(.subheadline.bold())
					.padding(.horizontal, 18)
					.padding(.vertical, 6)
					.background(lightStyle ? Color.white.opacity(0.24) : Color.white.opacity(0.15))
					.foregroundStyle(lightStyle ? .white : Color.accentColor)
					.clipShape(Capsule())
			}
		}
		.buttonStyle(.plain)
	}
}

struct RoomStoreAppRow: View {
	let app: RoomStoreApp
	@ObservedObject var viewModel: RoomStoreViewModel
	var onOpenDetail: () -> Void
	var onInstallTap: () -> Void

	var body: some View {
		HStack(spacing: 12) {
			HStack(spacing: 12) {
				RoomAppIconView(urlString: app.iconURL, size: 60, radius: 14)

				VStack(alignment: .leading, spacing: 4) {
					Text(app.name)
						.font(.headline)
						.foregroundStyle(.white)
						.lineLimit(1)
					Text("\(app.subtitle) • \(app.size)")
						.font(.caption)
						.foregroundStyle(.gray)
						.lineLimit(1)
				}
			}
			.contentShape(Rectangle())
			.onTapGesture {
				onOpenDetail()
			}

			Spacer()

			RoomAppActionBadge(
				app: app,
				viewModel: viewModel,
				onTap: onInstallTap
			)
		}
	}
}

struct RoomAppIconView: View {
	let urlString: String
	let size: CGFloat
	let radius: CGFloat
	var fallbackIcon: String = "app.fill"
	var fallbackColor: Color = Color(white: 0.22)

	@State private var loadedImage: UIImage? = nil

	var body: some View {
		Group {
			if let img = loadedImage ?? RoomImageCache.shared.cachedImage(for: urlString) {
				Image(uiImage: img)
					.resizable()
					.scaledToFill()
			} else {
				RoundedRectangle(cornerRadius: radius, style: .continuous)
					.fill(
						LinearGradient(
							colors: [fallbackColor, fallbackColor.opacity(0.55)],
							startPoint: .topLeading,
							endPoint: .bottomTrailing
						)
					)
					.overlay(
						Image(systemName: fallbackIcon)
							.font(.system(size: size * 0.42, weight: .bold))
							.foregroundStyle(.white.opacity(0.9))
					)
			}
		}
		.frame(width: size, height: size)
		.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
		.task(id: urlString) {
			if let cached = RoomImageCache.shared.cachedImage(for: urlString) {
				loadedImage = cached
				return
			}
			loadedImage = nil
			if let fetched = await RoomImageCache.shared.loadImage(from: urlString) {
				loadedImage = fetched
			}
		}
	}
}

private struct RoomCachedBackgroundView: View {
	let urlString: String
	let blurred: Bool

	@State private var loadedImage: UIImage? = nil

	var body: some View {
		Group {
			if let img = loadedImage ?? RoomImageCache.shared.cachedImage(for: urlString) {
				Image(uiImage: img)
					.resizable()
					.scaledToFill()
					.blur(radius: blurred ? 24 : 0)
					.opacity(blurred ? 0.68 : 1.0)
			} else {
				LinearGradient(
					colors: [Color(red: 0.08, green: 0.22, blue: 0.38), Color(white: 0.06)],
					startPoint: .topLeading,
					endPoint: .bottomTrailing
				)
			}
		}
		.task(id: urlString) {
			if let cached = RoomImageCache.shared.cachedImage(for: urlString) {
				loadedImage = cached
				return
			}
			loadedImage = nil
			if let fetched = await RoomImageCache.shared.loadImage(from: urlString) {
				loadedImage = fetched
			}
		}
	}
}
