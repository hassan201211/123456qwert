//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import CoreData
import NimbleViews
import UIKit
import Darwin
import IDeviceSwift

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
						// القائمة الرئيسية (الحساب، الشهادات، الإشعارات، المظهر، الترجمة، وحسابات التواصل)
						VStack(spacing: 0) {
							NavigationLink {
								RoomAccountDetailView(certificate: selectedCertificate)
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

							// حسابات التواصل الخاصة بك
							Button {
								UIApplication.shared.open(instagramURL)
							} label: {
								RoomSettingsSocialRow(title: "انستغرام", subtitle: "@doom_rom", kind: .instagram)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(tiktokURL)
							} label: {
								RoomSettingsSocialRow(title: "تيك توك", subtitle: "@doom_rom", kind: .tiktok)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(telegramURL)
							} label: {
								RoomSettingsSocialRow(title: "تيليجرام", subtitle: "@doom_plass", kind: .telegram)
							}
							.buttonStyle(.plain)

							RoomSettingsDivider()

							Button {
								UIApplication.shared.open(whatsappURL)
							} label: {
								RoomSettingsSocialRow(title: "واتساب", subtitle: "+964 787 471 7754", kind: .whatsapp)
							}
							.buttonStyle(.plain)
						}
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

						// بطاقة نوع التثبيت (تثبيت من السيرفر / تنزيل من الجهاز)
						HStack(spacing: 12) {
							Image(systemName: "desktopcomputer")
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
									if _serverMethod == 1 {
										Label("تثبيت من السيرفر", systemImage: "checkmark")
									} else {
										Text("تثبيت من السيرفر")
									}
								}

								Button {
									_serverMethod = 0
									UserDefaults.standard.set(0, forKey: "Feather.serverMethod")
								} label: {
									if _serverMethod == 0 {
										Label("تنزيل من الجهاز", systemImage: "checkmark")
									} else {
										Text("تنزيل من الجهاز")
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

						// بطاقة إعادة التعيين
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

// MARK: - Sub-Page 1: الحساب (Account & Subscription)
private struct RoomAccountDetailView: View {
	let certificate: CertificatePair?
	@Environment(\.dismiss) private var dismiss
	@State private var copiedUDID = false
	@State private var isChecking = false

	private var deviceIdentifier: String {
		if let stored = UserDefaults.standard.string(forKey: "Feather.udid"), !stored.isEmpty {
			return stored
		}
		return UIDevice.current.identifierForVendor?.uuidString ?? "00008120-00064942198201E"
	}

	private var certDisplayName: String {
		guard let cert = certificate else { return "لا توجد شهادة" }
		let mirror = Mirror(reflecting: cert)
		for child in mirror.children {
			if (child.label == "nickname" || child.label == "name"),
			   let val = child.value as? String, !val.isEmpty {
				return val
			}
		}
		return "شهادة توقيع Room"
	}

	private var registrationDateText: String {
		guard let date = certificate?.date else { return "—" }
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd"
		return f.string(from: date)
	}

	private var expirationDateText: String {
		guard let regDate = certificate?.date else { return "—" }
		let expDate = Calendar.current.date(byAdding: .year, value: 1, to: regDate) ?? regDate
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd"
		return f.string(from: expDate)
	}

	private var remainingDays: Int {
		guard let regDate = certificate?.date else { return 0 }
		let expDate = Calendar.current.date(byAdding: .year, value: 1, to: regDate) ?? regDate
		let days = Calendar.current.dateComponents([.day], from: Date(), to: expDate).day ?? 0
		return max(0, days)
	}

	var body: some View {
		ZStack {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(spacing: 20) {
					// رأس الصفحة (الأيقونة + اسم الجهاز + شارة التفعيل)
					VStack(spacing: 10) {
						Circle()
							.fill(Color.accentColor.opacity(0.18))
							.frame(width: 78, height: 78)
							.overlay(
								Image(systemName: "person.crop.circle.fill")
									.font(.system(size: 56))
									.foregroundStyle(Color.accentColor)
							)

						Text(UIDevice.current.name)
							.font(.title2.bold())
							.foregroundStyle(.white)

						HStack(spacing: 6) {
							Image(systemName: certificate != nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
								.font(.caption.bold())
							Text(certificate != nil ? "تم تفعيل الاشتراك" : "يرجى إضافة شهادة")
								.font(.caption.bold())
						}
						.foregroundStyle(certificate != nil ? Color.green : Color.orange)
						.padding(.horizontal, 14)
						.padding(.vertical, 6)
						.background((certificate != nil ? Color.green : Color.orange).opacity(0.16))
						.clipShape(Capsule())
					}
					.padding(.top, 8)

					// قسم معلومات الجهاز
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

					// قسم الاشتراك والشهادة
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
									Image(systemName: certificate != nil ? "checkmark.circle.fill" : "xmark.circle.fill")
										.font(.caption)
									Text(certificate != nil ? "نشط ومفعل" : "غير مفعل")
										.font(.subheadline.bold())
								}
								.foregroundStyle(certificate != nil ? .green : .red)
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
								Text(certificate != nil ? "متبقي \(remainingDays) يوم" : "—")
									.font(.subheadline.bold())
									.foregroundStyle(certificate != nil ? .green : .gray)
							}
							.padding(.horizontal, 16)
							.padding(.vertical, 14)
						}
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
					}

					// زر التحقق من الاشتراك
					Button {
						withAnimation { isChecking = true }
						UIImpactFeedbackGenerator(style: .light).impactOccurred()
						DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
							withAnimation { isChecking = false }
						}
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

// MARK: - Sub-Page 2: الإشعارات (Notifications)
private struct RoomNotificationsSettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@AppStorage("Room.notifEnabled") private var notifEnabled: Bool = true
	@AppStorage("Room.notifNewApp") private var notifNewApp: Bool = true
	@AppStorage("Room.notifUpdateApp") private var notifUpdateApp: Bool = true
	@AppStorage("Room.notifNews") private var notifNews: Bool = true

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
								.fill(Color.green.opacity(0.2))
								.frame(width: 38, height: 38)
								.overlay(
									Image(systemName: "bell.badge.fill")
										.foregroundStyle(.green)
								)

							VStack(alignment: .leading, spacing: 2) {
								Text(notifEnabled ? "الإشعارات مفعلة" : "الإشعارات متوقفة")
									.font(.subheadline.bold())
									.foregroundStyle(.white)
								Text("ستستقبل إشعارات متجر Room فورياً")
									.font(.caption)
									.foregroundStyle(.gray)
							}

							Spacer()
						}
						.padding(.horizontal, 16)
						.padding(.vertical, 12)

						RoomSettingsDivider()

						Toggle(isOn: $notifEnabled) {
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
	let subtitle: String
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

			Text(subtitle)
				.font(.caption)
				.foregroundStyle(.gray)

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
