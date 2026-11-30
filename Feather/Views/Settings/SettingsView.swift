//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import CoreData
import UserNotifications
import NimbleViews
import UIKit
import Darwin
import IDeviceSwift

// MARK: - نموذج قراءة بيانات الشهادة والـ UDID الحقيقي من ملف .mobileprovision
struct RoomProvisionInfo {
	let certName: String
	let teamName: String
	let creationDate: Date?
	let expirationDate: Date?
	let udid: String?

	static func loadActive(from certificates: FetchedResults<CertificatePair>, selectedIndex: Int) -> RoomProvisionInfo? {
		let fm = FileManager.default
		let certsDir = fm.certificates

		var targetFolder: URL? = nil
		if selectedIndex >= 0 && selectedIndex < certificates.count {
			let cert = certificates[selectedIndex]
			if let uuid = cert.value(forKey: "uuid") as? String, !uuid.isEmpty {
				let candidate = certsDir.appendingPathComponent(uuid)
				if fm.fileExists(atPath: candidate.path) {
					targetFolder = candidate
				}
			}
		}

		var provisionURL: URL? = nil
		if let folder = targetFolder,
		   let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
			provisionURL = files.first(where: { $0.pathExtension.lowercased() == "mobileprovision" })
		}

		if provisionURL == nil,
		   let enumerator = fm.enumerator(at: certsDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
			var foundFiles: [URL] = []
			for case let fileURL as URL in enumerator where fileURL.pathExtension.lowercased() == "mobileprovision" {
				foundFiles.append(fileURL)
			}
			provisionURL = foundFiles.first
		}

		guard let fileURL = provisionURL, let rawData = try? Data(contentsOf: fileURL) else {
			return nil
		}

		guard let startRange = rawData.range(of: Data("<?xml".utf8)),
			  let endRange = rawData.range(of: Data("</plist>".utf8), in: startRange.lowerBound..<rawData.endIndex) else {
			return nil
		}

		let plistData = rawData.subdata(in: startRange.lowerBound..<endRange.upperBound)
		guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
			return nil
		}

		let name = (plist["Name"] as? String) ?? (plist["TeamName"] as? String) ?? "شهادة Room"
		let team = (plist["TeamName"] as? String) ?? name
		let created = plist["CreationDate"] as? Date
		let expires = plist["ExpirationDate"] as? Date
		let devices = plist["ProvisionedDevices"] as? [String]
		let extractedUDID = devices?.count == 1 ? devices?.first : devices?.first

		return RoomProvisionInfo(
			certName: name,
			teamName: team,
			creationDate: created,
			expirationDate: expires,
			udid: extractedUDID
		)
	}

	static var exactDeviceModelName: String {
		#if targetEnvironment(simulator)
		if let simModel = ProcessInfo().environment["SIMULATOR_MODEL_IDENTIFIER"] {
			return mapModelIdentifier(simModel)
		}
		#endif
		var systemInfo = utsname()
		uname(&systemInfo)
		let machineMirror = Mirror(reflecting: systemInfo.machine)
		let identifier = machineMirror.children.reduce("") { id, element in
			guard let value = element.value as? Int8, value != 0 else { return id }
			return id + String(UnicodeScalar(UInt8(value)))
		}
		return mapModelIdentifier(identifier)
	}

	private static func mapModelIdentifier(_ id: String) -> String {
		let map: [String: String] = [
			"iPhone12,1": "iPhone 11",
			"iPhone12,3": "iPhone 11 Pro",
			"iPhone12,5": "iPhone 11 Pro Max",
			"iPhone12,8": "iPhone SE (2nd Gen)",
			"iPhone13,1": "iPhone 12 mini",
			"iPhone13,2": "iPhone 12",
			"iPhone13,3": "iPhone 12 Pro",
			"iPhone13,4": "iPhone 12 Pro Max",
			"iPhone14,4": "iPhone 13 mini",
			"iPhone14,5": "iPhone 13",
			"iPhone14,2": "iPhone 13 Pro",
			"iPhone14,3": "iPhone 13 Pro Max",
			"iPhone14,6": "iPhone SE (3rd Gen)",
			"iPhone14,7": "iPhone 14",
			"iPhone14,8": "iPhone 14 Plus",
			"iPhone15,2": "iPhone 14 Pro",
			"iPhone15,3": "iPhone 14 Pro Max",
			"iPhone15,4": "iPhone 15",
			"iPhone15,5": "iPhone 15 Plus",
			"iPhone16,1": "iPhone 15 Pro",
			"iPhone16,2": "iPhone 15 Pro Max",
			"iPhone17,3": "iPhone 16",
			"iPhone17,4": "iPhone 16 Plus",
			"iPhone17,1": "iPhone 16 Pro",
			"iPhone17,2": "iPhone 16 Pro Max",
			"iPhone17,5": "iPhone 16e",
			"iPhone18,3": "iPhone 17",
			"iPhone18,4": "iPhone 17 Air",
			"iPhone18,1": "iPhone 17 Pro",
			"iPhone18,2": "iPhone 17 Pro Max"
		]
		if let exact = map[id] {
			return exact
		}
		let fallback = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
		return fallback.isEmpty ? UIDevice.current.model : fallback
	}
}

// MARK: - Main Settings View
struct SettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1

	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>

	private var selectedCertificate: CertificatePair? {
		guard _storedSelectedCert >= 0, _storedSelectedCert < _certificates.count else {
			return _certificates.first
		}
		return _certificates[_storedSelectedCert]
	}

	private let instagramURL = URL(string: "https://www.instagram.com/doom_rom")!
	private let tiktokURL = URL(string: "https://www.tiktok.com/@doom_rom")!
	private let telegramURL = URL(string: "https://t.me/doom_plass")!
	private let whatsappURL = URL(string: "https://wa.me/9647874717754")!

	var body: some View {
		NavigationStack {
			ZStack {
				Color.black.ignoresSafeArea()

				ScrollView(showsIndicators: false) {
					VStack(spacing: 18) {
						VStack(spacing: 0) {
							NavigationLink {
								RoomAccountDetailView(
									certificate: selectedCertificate,
									certificates: _certificates,
									selectedIndex: _storedSelectedCert
								)
							} label: {
								RoomSettingsNavRow(title: "الحساب", systemIcon: "person.crop.circle")
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							NavigationLink {
								CertificatesView()
							} label: {
								RoomSettingsNavRow(title: "الشهادات", systemIcon: "checkmark.seal")
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							NavigationLink {
								RoomNotificationsSettingsView()
							} label: {
								RoomSettingsNavRow(title: "الإشعارات", systemIcon: "bell")
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							NavigationLink {
								AppearanceView()
							} label: {
								RoomSettingsNavRow(title: "المظهر", systemIcon: "paintbrush")
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							NavigationLink {
								RoomTranslationSettingsView()
							} label: {
								RoomSettingsNavRow(title: "الترجمة", systemIcon: "globe")
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(instagramURL)
							} label: {
								RoomSettingsSocialRow(title: "انستغرام", kind: .instagram)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(tiktokURL)
							} label: {
								RoomSettingsSocialRow(title: "تيك توك", kind: .tiktok)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(telegramURL)
							} label: {
								RoomSettingsSocialRow(title: "تيليجرام", kind: .telegram)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(whatsappURL)
							} label: {
								RoomSettingsSocialRow(title: "واتساب", kind: .whatsapp)
							}
							.buttonStyle(.plain)
						}
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

						HStack(spacing: 12) {
							Image(systemName: _serverMethod == 1 ? "desktopcomputer" : "iphone")
								.font(.system(size: 18, weight: .medium))
								.foregroundStyle(Color.accentColor)
								.frame(width: 26)

							Text("نوع التثبيت")
								.font(.body)
								.foregroundStyle(.white)

							Spacer()

							Menu {
								Button {
									_serverMethod = 1
									UserDefaults.standard.set(1, forKey: "Feather.serverMethod")
								} label: {
									Label {
										Text("تثبيت من السيرفر")
									} icon: {
										Image(systemName: _serverMethod == 1 ? "checkmark" : "desktopcomputer")
									}
								}

								Button {
									_serverMethod = 0
									UserDefaults.standard.set(0, forKey: "Feather.serverMethod")
								} label: {
									Label {
										Text("تنزيل من الجهاز")
									} icon: {
										Image(systemName: _serverMethod == 0 ? "checkmark" : "iphone")
									}
								}
							} label: {
								HStack(spacing: 6) {
									Text(_serverMethod == 1 ? "تثبيت من السيرفر" : "تنزيل من الجهاز")
										.font(.subheadline)
										.foregroundStyle(.gray)
									Image(systemName: "chevron.up.chevron.down")
										.font(.caption2.bold())
										.foregroundStyle(.gray)
								}
								.padding(.vertical, 6)
							}
						}
						.padding(.horizontal, 16)
						.padding(.vertical, 12)
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

						VStack(alignment: .leading, spacing: 8) {
							NavigationLink {
								ResetView()
							} label: {
								RoomSettingsNavRow(title: "إعادة تعيين", systemIcon: "trash")
							}
							.buttonStyle(.plain)
							.background(Color(white: 0.11))
							.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

							Text("إعادة تعيين مصادر التطبيقات والشهادات والتطبيقات والمحتويات العامة.")
								.font(.caption)
								.foregroundStyle(.gray)
								.padding(.horizontal, 8)
						}
					}
					.padding(.horizontal, 16)
					.padding(.top, 12)
					.padding(.bottom, 40)
				}
			}
			.navigationTitle("الإعدادات")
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
								Image(systemName: "chevron.right")
									.font(.subheadline.bold())
									.foregroundStyle(.white)
							)
					}
				}
			}
		}
		.environment(\.layoutDirection, .rightToLeft)
		.preferredColorScheme(.dark)
	}
}

// MARK: - Sub-Page 1: الحساب (بيانات الجهاز والاشتراك الحقيقية لكل مستخدم)
private struct RoomAccountDetailView: View {
	let certificate: CertificatePair?
	let certificates: FetchedResults<CertificatePair>
	let selectedIndex: Int

	@Environment(\.dismiss) private var dismiss
	@State private var copiedUDID = false
	@State private var isChecking = false
	@State private var provisionInfo: RoomProvisionInfo? = nil
	@State private var serverCheckMessage: String? = nil

	private var isSubscriptionActive: Bool {
		guard certificate != nil || provisionInfo != nil else { return false }
		if let exp = provisionInfo?.expirationDate {
			return exp > Date()
		}
		return true
	}

	private var deviceIdentifier: String {
		if let provUDID = provisionInfo?.udid, !provUDID.isEmpty {
			return provUDID
		}
		if let stored = UserDefaults.standard.string(forKey: "Feather.udid"), !stored.isEmpty {
			return stored
		}
		return UIDevice.current.identifierForVendor?.uuidString ?? "غير متوفر"
	}

	private var certDisplayName: String {
		if let name = provisionInfo?.certName, !name.isEmpty {
			return name
		}
		if let cert = certificate,
		   let nick = cert.value(forKey: "nickname") as? String, !nick.isEmpty {
			return nick
		}
		return certificate != nil ? "شهادة Room المفعلة" : "لا توجد شهادة"
	}

	private var registrationDateText: String {
		guard let date = provisionInfo?.creationDate ?? certificate?.date else { return "—" }
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd"
		return f.string(from: date)
	}

	private var expirationDateText: String {
		if let expDate = provisionInfo?.expirationDate {
			let f = DateFormatter()
			f.dateFormat = "yyyy-MM-dd"
			return f.string(from: expDate)
		}
		guard let regDate = certificate?.date else { return "—" }
		let expDate = Calendar.current.date(byAdding: .year, value: 1, to: regDate) ?? regDate
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd"
		return f.string(from: expDate)
	}

	private var remainingDays: Int {
		let targetExp: Date?
		if let expDate = provisionInfo?.expirationDate {
			targetExp = expDate
		} else if let regDate = certificate?.date {
			targetExp = Calendar.current.date(byAdding: .year, value: 1, to: regDate)
		} else {
			targetExp = nil
		}
		guard let exp = targetExp else { return 0 }
		let days = Calendar.current.dateComponents([.day], from: Date(), to: exp).day ?? 0
		return max(0, days)
	}

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(spacing: 20) {
					VStack(spacing: 10) {
						Circle()
							.fill(Color.accentColor.opacity(0.18))
							.frame(width: 78, height: 78)
							.overlay(
								Image(systemName: "person.crop.circle.fill")
									.font(.system(size: 56))
									.foregroundStyle(Color.accentColor)
							)

						Text(RoomProvisionInfo.exactDeviceModelName)
							.font(.title2.bold())
							.foregroundStyle(.white)

						HStack(spacing: 6) {
							Image(systemName: isSubscriptionActive ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
								.font(.caption.bold())
							Text(isSubscriptionActive ? "تم تفعيل الاشتراك" : "يرجى إضافة شهادة")
								.font(.caption.bold())
						}
						.foregroundStyle(isSubscriptionActive ? Color.green : Color.orange)
						.padding(.horizontal, 14)
						.padding(.vertical, 6)
						.background((isSubscriptionActive ? Color.green : Color.orange).opacity(0.16))
						.clipShape(Capsule())
					}
					.padding(.top, 8)

					VStack(alignment: .leading, spacing: 8) {
						Text("معلومات الجهاز")
							.font(.caption.bold())
							.foregroundStyle(.gray)
							.padding(.horizontal, 8)

						VStack(spacing: 0) {
							HStack {
								Text("الجهاز")
									.foregroundStyle(.white)
								Spacer()
								Text("\(UIDevice.current.model) (iOS \(UIDevice.current.systemVersion))")
									.font(.subheadline)
									.foregroundStyle(.gray)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)

							RoomSettingsDivider()

							HStack(spacing: 10) {
								VStack(alignment: .leading, spacing: 4) {
									Text("UDID")
										.foregroundStyle(.white)
									Text(deviceIdentifier)
										.font(.system(.caption2, design: .monospaced))
										.foregroundStyle(.gray)
										.lineLimit(1)
								}

								Spacer()

								Button {
									UIPasteboard.general.string = deviceIdentifier
									withAnimation { copiedUDID = true }
									DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
										withAnimation { copiedUDID = false }
									}
								} label: {
									HStack(spacing: 4) {
										Image(systemName: copiedUDID ? "checkmark" : "doc.on.doc")
										Text(copiedUDID ? "تم" : "نسخ")
									}
									.font(.caption.bold())
									.foregroundStyle(Color.accentColor)
									.padding(.horizontal, 12)
									.padding(.vertical, 6)
									.background(Color.accentColor.opacity(0.18))
									.clipShape(Capsule())
								}
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 12)
						}
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
					}

					VStack(alignment: .leading, spacing: 8) {
						Text("الاشتراك والشهادة")
							.font(.caption.bold())
							.foregroundStyle(.gray)
							.padding(.horizontal, 8)

						VStack(spacing: 0) {
							HStack {
								Text("الاشتراك")
									.foregroundStyle(.white)
								Spacer()
								HStack(spacing: 5) {
									Image(systemName: isSubscriptionActive ? "checkmark.circle.fill" : "xmark.circle.fill")
										.font(.caption)
									Text(isSubscriptionActive ? "نشط ومفعل" : "غير مفعل")
										.font(.subheadline.bold())
								}
								.foregroundStyle(isSubscriptionActive ? .green : .red)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)

							RoomSettingsDivider()

							HStack {
								Text("تاريخ التسجيل")
									.foregroundStyle(.white)
								Spacer()
								Text(registrationDateText)
									.font(.subheadline)
									.foregroundStyle(.gray)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)

							RoomSettingsDivider()

							HStack {
								Text("الشهادة")
									.foregroundStyle(.white)
								Spacer()
								Text(certDisplayName)
									.font(.subheadline)
									.foregroundStyle(.gray)
									.lineLimit(1)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)

							RoomSettingsDivider()

							HStack {
								Text("انتهاء الشهادة")
									.foregroundStyle(.white)
								Spacer()
								Text(expirationDateText)
									.font(.subheadline)
									.foregroundStyle(.gray)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)

							RoomSettingsDivider()

							HStack {
								Text("المدة المتبقية")
									.foregroundStyle(.white)
								Spacer()
								Text(isSubscriptionActive ? "متبقي \(remainingDays) يوم" : "—")
									.font(.subheadline.bold())
									.foregroundStyle(isSubscriptionActive ? .green : .gray)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)
						}
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
					}

					Button {
						verifySubscriptionNow()
					} label: {
						HStack(spacing: 8) {
							if isChecking {
								ProgressView().tint(.white)
							} else {
								Image(systemName: "arrow.clockwise")
									.foregroundStyle(Color.accentColor)
							}
							Text("التحقق من الاشتراك")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						}
						.frame(maxWidth: .infinity)
						.padding(.vertical, 15)
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
					}
				}
				.padding(.horizontal, 16)
				.padding(.bottom, 40)
			}
		}
		.navigationTitle("الحساب")
		.navigationBarTitleDisplayMode(.inline)
		.navigationBarBackButtonHidden(true)
		.onAppear {
			provisionInfo = RoomProvisionInfo.loadActive(from: certificates, selectedIndex: selectedIndex)
		}
		.alert("حالة الاشتراك", isPresented: Binding(
			get: { serverCheckMessage != nil },
			set: { if !$0 { serverCheckMessage = nil } }
		)) {
			Button("حسناً", role: .cancel) { serverCheckMessage = nil }
		} message: {
			Text(serverCheckMessage ?? "")
		}
		.toolbar {
			ToolbarItem(placement: .topBarLeading) {
				Button {
					dismiss()
				} label: {
					Circle()
						.fill(Color(white: 0.16))
						.frame(width: 34, height: 34)
						.overlay(
							Image(systemName: "chevron.right")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						)
				}
			}
		}
		.environment(\.layoutDirection, .rightToLeft)
	}

	private func verifySubscriptionNow() {
		withAnimation { isChecking = true }
		UIImpactFeedbackGenerator(style: .light).impactOccurred()
		provisionInfo = RoomProvisionInfo.loadActive(from: certificates, selectedIndex: selectedIndex)

		Task {
			try? await Task.sleep(nanoseconds: 600_000_000)
			await MainActor.run {
				withAnimation { isChecking = false }
				if isSubscriptionActive {
					serverCheckMessage = "اشتراكك نشط ومفعل على جهاز \(RoomProvisionInfo.exactDeviceModelName) (متبقي \(remainingDays) يوم)."
				} else {
					serverCheckMessage = "لا توجد شهادة نشطة حالياً، يرجى تثبيت ملف الاشتراك من موقع dr-doom.co.uk."
				}
			}
		}
	}
}

// MARK: - Sub-Page 2: الإشعارات (Notifications)
private struct RoomNotificationsSettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@AppStorage("Room.notifEnabled") private var notifEnabled: Bool = false
	@AppStorage("Room.notifNewApp") private var notifNewApp: Bool = true
	@AppStorage("Room.notifUpdateApp") private var notifUpdateApp: Bool = true
	@AppStorage("Room.notifNews") private var notifNews: Bool = true
	@State private var systemStatusText: String = "اضغط لتفعيل إشعارات النظام"

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(alignment: .leading, spacing: 18) {
					Text("إذن النظام")
						.font(.caption.bold())
						.foregroundStyle(.gray)
						.padding(.horizontal, 8)

					VStack(spacing: 0) {
						HStack(spacing: 12) {
							RoundedRectangle(cornerRadius: 10, style: .continuous)
								.fill((notifEnabled ? Color.green : Color.orange).opacity(0.2))
								.frame(width: 38, height: 38)
								.overlay(
									Image(systemName: notifEnabled ? "bell.badge.fill" : "bell.slash.fill")
										.foregroundStyle(notifEnabled ? .green : .orange)
								)

							VStack(alignment: .leading, spacing: 2) {
								Text(notifEnabled ? "الإشعارات مفعلة" : "الإشعارات غير مفعلة")
									.font(.subheadline.bold())
									.foregroundStyle(.white)
								Text(systemStatusText)
									.font(.caption)
									.foregroundStyle(.gray)
							}

							Spacer()
						}
						.padding(.horizontal, 16)
						.padding(.vertical, 12)

						RoomSettingsDivider()

						Toggle(isOn: Binding(
							get: { notifEnabled },
							set: { newValue in
								if newValue {
									requestSystemNotificationPermission()
								} else {
									notifEnabled = false
									systemStatusText = "تم إيقاف الإشعارات"
								}
							}
						)) {
							HStack(spacing: 12) {
								Image(systemName: "bell.fill")
									.foregroundStyle(Color.accentColor)
									.frame(width: 24)
								Text("تفعيل الإشعارات")
									.foregroundStyle(.white)
							}
						}
						.tint(.green)
						.padding(.horizontal, 16)
						.padding(.vertical, 12)
					}
					.background(Color(white: 0.11))
					.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

					Text("أنواع الإشعارات")
						.font(.caption.bold())
						.foregroundStyle(.gray)
						.padding(.horizontal, 8)

					VStack(spacing: 0) {
						Toggle(isOn: $notifNewApp) {
							HStack(spacing: 12) {
								Image(systemName: "plus.app.fill")
									.foregroundStyle(.green)
									.frame(width: 24)
								Text("إشعار عند إضافة تطبيق")
									.foregroundStyle(.white)
							}
						}
						.tint(.green)
						.padding(.horizontal, 16)
						.padding(.vertical, 12)

						RoomSettingsDivider()

						Toggle(isOn: $notifUpdateApp) {
							HStack(spacing: 12) {
								Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
									.foregroundStyle(.green)
									.frame(width: 24)
								Text("إشعار عند تحديث تطبيق")
									.foregroundStyle(.white)
							}
						}
						.tint(.green)
						.padding(.horizontal, 16)
						.padding(.vertical, 12)

						RoomSettingsDivider()

						Toggle(isOn: $notifNews) {
							HStack(spacing: 12) {
								Image(systemName: "newspaper.fill")
									.foregroundStyle(.purple)
									.frame(width: 24)
								Text("إشعار عند إضافة خبر جديد")
									.foregroundStyle(.white)
							}
						}
						.tint(.green)
						.padding(.horizontal, 16)
						.padding(.vertical, 12)
					}
					.disabled(!notifEnabled)
					.opacity(notifEnabled ? 1.0 : 0.5)
					.background(Color(white: 0.11))
					.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

					Text("يمكنك تخصيص أنواع الإشعارات التي تريد استقبالها من متجر Room.")
						.font(.caption)
						.foregroundStyle(.gray)
						.padding(.horizontal, 8)
				}
				.padding(.horizontal, 16)
				.padding(.top, 12)
			}
		}
		.navigationTitle("الإشعارات")
		.navigationBarTitleDisplayMode(.inline)
		.navigationBarBackButtonHidden(true)
		.onAppear {
			refreshSystemStatus()
		}
		.toolbar {
			ToolbarItem(placement: .topBarLeading) {
				Button {
					dismiss()
				} label: {
					Circle()
						.fill(Color(white: 0.16))
						.frame(width: 34, height: 34)
						.overlay(
							Image(systemName: "chevron.right")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						)
				}
			}
		}
		.environment(\.layoutDirection, .rightToLeft)
	}

	private func refreshSystemStatus() {
		UNUserNotificationCenter.current().getNotificationSettings { settings in
			DispatchQueue.main.async {
				switch settings.authorizationStatus {
				case .authorized, .provisional, .ephemeral:
					notifEnabled = true
					systemStatusText = "ستستقبل إشعارات متجر Room فورياً"
				case .denied:
					notifEnabled = false
					systemStatusText = "مرفوضة من إعدادات الآيفون — فعّلها لتصلك"
				default:
					systemStatusText = "اضغط لتفعيل إشعارات النظام"
				}
			}
		}
	}

	private func requestSystemNotificationPermission() {
		let center = UNUserNotificationCenter.current()
		center.getNotificationSettings { settings in
			if settings.authorizationStatus == .denied {
				DispatchQueue.main.async {
					notifEnabled = false
					if let url = URL(string: UIApplication.openSettingsURLString) {
						UIApplication.shared.open(url)
					}
				}
				return
			}

			center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
				DispatchQueue.main.async {
					notifEnabled = granted
					systemStatusText = granted
						? "ستستقبل إشعارات متجر Room فورياً"
						: "تم رفض إذن الإشعارات من النظام"
				}
			}
		}
	}
}

// MARK: - Sub-Page 3: الترجمة (Language Picker)
private struct RoomTranslationSettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@AppStorage("Room.selectedLanguage") private var selectedLang: String = "ar"

	private struct LangOption: Identifiable {
		let id: String
		let name: String
	}

	private let languages: [LangOption] = [
		LangOption(id: "ar", name: "العربية"),
		LangOption(id: "en", name: "الإنجليزية"),
		LangOption(id: "fa", name: "الفارسية"),
		LangOption(id: "zh-Hans", name: "الصينية"),
		LangOption(id: "ku", name: "الكردية"),
		LangOption(id: "ru", name: "الروسية"),
		LangOption(id: "fr", name: "الفرنسية"),
		LangOption(id: "de", name: "الألمانية"),
		LangOption(id: "vi", name: "الفيتنامية")
	]

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(alignment: .leading, spacing: 10) {
					Text("اختر اللغة")
						.font(.caption.bold())
						.foregroundStyle(.gray)
						.padding(.horizontal, 8)

					VStack(spacing: 0) {
						ForEach(Array(languages.enumerated()), id: \.element.id) { index, lang in
							Button {
								selectedLang = lang.id
								UserDefaults.standard.set([lang.id], forKey: "AppleLanguages")
								UIImpactFeedbackGenerator(style: .light).impactOccurred()
							} label: {
								HStack {
									Text(lang.name)
										.font(.body)
										.foregroundStyle(.white)
									Spacer()
									if selectedLang == lang.id {
										Image(systemName: "checkmark")
											.font(.subheadline.bold())
											.foregroundStyle(Color.accentColor)
									}
								}
								.padding(.horizontal, 16)
								.padding(.vertical, 14)
								.contentShape(Rectangle())
							}
							.buttonStyle(.plain)

							if index < languages.count - 1 {
								RoomSettingsDivider()
							}
						}
					}
					.background(Color(white: 0.11))
					.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
				}
				.padding(.horizontal, 16)
				.padding(.top, 12)
				.padding(.bottom, 40)
			}
		}
		.navigationTitle("الترجمة")
		.navigationBarTitleDisplayMode(.inline)
		.navigationBarBackButtonHidden(true)
		.toolbar {
			ToolbarItem(placement: .topBarLeading) {
				Button {
					dismiss()
				} label: {
					Circle()
						.fill(Color(white: 0.16))
						.frame(width: 34, height: 34)
						.overlay(
							Image(systemName: "chevron.right")
								.font(.subheadline.bold())
								.foregroundStyle(.white)
						)
				}
			}
		}
		.environment(\.layoutDirection, .rightToLeft)
	}
}

// MARK: - Reusable Settings UI Rows
private struct RoomSettingsNavRow: View {
	let title: String
	let systemIcon: String

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: systemIcon)
				.font(.system(size: 18, weight: .medium))
				.foregroundStyle(Color.accentColor)
				.frame(width: 26)

			Text(title)
				.font(.body)
				.foregroundStyle(.white)

			Spacer()

			Image(systemName: "chevron.left")
				.font(.caption.bold())
				.foregroundStyle(Color.white.opacity(0.35))
		}
		.padding(.horizontal, 16)
		.padding(.vertical, 14)
		.contentShape(Rectangle())
	}
}

private struct RoomSettingsSocialRow: View {
	enum SocialKind {
		case instagram, tiktok, telegram, whatsapp
	}

	let title: String
	let kind: SocialKind

	var body: some View {
		HStack(spacing: 12) {
			Group {
				switch kind {
				case .instagram:
					ZStack {
						RoundedRectangle(cornerRadius: 5, style: .continuous)
							.stroke(Color.accentColor, lineWidth: 1.7)
							.frame(width: 18, height: 18)
						Circle()
							.stroke(Color.accentColor, lineWidth: 1.6)
							.frame(width: 8, height: 8)
						Circle()
							.fill(Color.accentColor)
							.frame(width: 2.3, height: 2.3)
							.offset(x: 4.8, y: -4.8)
					}
				case .tiktok:
					Image(systemName: "music.note")
						.font(.system(size: 17, weight: .bold))
						.foregroundStyle(Color.accentColor)
				case .telegram:
					Image(systemName: "paperplane")
						.font(.system(size: 17, weight: .medium))
						.foregroundStyle(Color.accentColor)
				case .whatsapp:
					Image(systemName: "phone")
						.font(.system(size: 17, weight: .medium))
						.foregroundStyle(Color.accentColor)
				}
			}
			.frame(width: 26, height: 24)

			Text(title)
				.font(.body)
				.foregroundStyle(.white)

			Spacer()

			Image(systemName: "chevron.left")
				.font(.caption.bold())
				.foregroundStyle(Color.white.opacity(0.35))
		}
		.padding(.horizontal, 16)
		.padding(.vertical, 14)
		.contentShape(Rectangle())
	}
}

private struct RoomSettingsDivider: View {
	var body: some View {
		Divider()
			.background(Color.white.opacity(0.08))
			.padding(.leading, 54)
	}
}
