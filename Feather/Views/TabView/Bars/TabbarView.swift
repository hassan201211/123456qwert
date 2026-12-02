private var similarApps: [RoomStoreApp] {
		Array(viewModel.allApps.filter { $0.id != app.id }.prefix(10))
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
		ZStack(alignment: .bottom) {
			Color.black.ignoresSafeArea()

			ScrollView(showsIndicators: false) {
				VStack(spacing: 18) {
					ZStack(alignment: .bottom) {
						AsyncImage(url: URL(string: app.bannerURL ?? app.iconURL)) { image in
							image.resizable().scaledToFill()
						} placeholder: {
							LinearGradient(
								colors: [Color(white: 0.16), Color.black],
								startPoint: .top,
								endPoint: .bottom
							)
						}
						.frame(height: 210)
						.frame(maxWidth: .infinity)
						.blur(radius: 18)
						.opacity(0.45)
						.overlay(
							LinearGradient(
								colors: [.clear, .black.opacity(0.85), .black],
								startPoint: .top,
								endPoint: .bottom
							)
						)
						.clipped()

						VStack(spacing: 10) {
							RoomAppIconView(urlString: app.iconURL, size: 88, radius: 20)
								.shadow(color: .black.opacity(0.5), radius: 12, y: 6)

							Text(app.name)
								.font(.system(size: 28, weight: .bold))
								.foregroundStyle(.white)

							Text(app.subtitle)
								.font(.subheadline)
								.foregroundStyle(.gray)

							HStack(spacing: 8) {
								Text("v\(app.version)")
								Text("•")
								Text("\(app.safeDownloads) تحميل")
							}
							.font(.caption)
							.foregroundStyle(.gray)
						}
						.padding(.bottom, 6)
					}

					VStack(alignment: .leading, spacing: 18) {
						HStack(spacing: 0) {
							RoomPillButton(title: "نظرة عامة", isSelected: selectedTab == 0) {
								withAnimation(.easeInOut(duration: 0.2)) { selectedTab = 0 }
							}
							RoomPillButton(title: "التقييمات", isSelected: selectedTab == 1) {
								withAnimation(.easeInOut(duration: 0.2)) { selectedTab = 1 }
							}
						}
						.padding(4)
						.background(Color(white: 0.11))
						.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

						HStack(spacing: 8) {
							Image(systemName: "checkmark.shield")
								.font(.subheadline.bold())
							Text(viewModel.deviceCompatibilityText)
								.font(.caption.bold())
								.lineLimit(1)
							Spacer()
						}
						.foregroundStyle(Color(red: 0.25, green: 0.85, blue: 0.45))
						.padding(.horizontal, 14)
						.padding(.vertical, 12)
						.background(Color.green.opacity(0.14))
						.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

						if selectedTab == 0 {
							if !displayScreenshots.isEmpty {
								VStack(alignment: .leading, spacing: 10) {
									Text("معاينة التطبيق")
										.font(.title3.bold())
										.foregroundStyle(.white)

									ScrollView(.horizontal, showsIndicators: false) {
										HStack(spacing: 12) {
											ForEach(displayScreenshots, id: \.self) { shotURL in
												Button {
													selectedScreenshotURL = shotURL
												} label: {
													AsyncImage(url: URL(string: shotURL)) { phase in
														switch phase {
														case .success(let image):
															image
																.resizable()
																.scaledToFill()
														default:
															RoundedRectangle(cornerRadius: 18, style: .continuous)
																.fill(Color(white: 0.14))
																.overlay(
																	ProgressView()
																		.tint(.white)
																)
														}
													}
													.frame(width: 195, height: 390)
													.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
													.overlay(
														RoundedRectangle(cornerRadius: 18, style: .continuous)
															.stroke(Color.white.opacity(0.14), lineWidth: 0.8)
													)
												}
												.buttonStyle(.plain)
											}
										}
									}
								}
							}

							VStack(alignment: .leading, spacing: 8) {
								Text("عن التطبيق")
									.font(.title3.bold())
									.foregroundStyle(.white)

								Text(app.safeDescription)
									.font(.subheadline)
									.foregroundStyle(Color.white.opacity(0.85))
									.lineSpacing(6)
							}
							.padding(14)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(Color(white: 0.11))
							.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

							VStack(alignment: .leading, spacing: 10) {
								Text("المواصفات")
									.font(.title3.bold())
									.foregroundStyle(.white)

								VStack(spacing: 0) {
									HStack(spacing: 0) {
										RoomSpecCell(title: "الإصدار", value: app.version)
										Divider().background(Color.white.opacity(0.1))
										RoomSpecCell(title: "الحجم", value: app.size)
										Divider().background(Color.white.opacity(0.1))
										RoomSpecCell(title: "يتطلب", value: app.safeMinIOS)
									}
									Divider().background(Color.white.opacity(0.1))
									HStack(spacing: 0) {
										RoomSpecCell(title: "التحديث", value: app.safeUpdatedAt)
										Divider().background(Color.white.opacity(0.1))
										RoomSpecCell(title: "التحميلات", value: app.safeDownloads)
										Divider().background(Color.white.opacity(0.1))
										RoomSpecCell(title: "اللغات", value: app.safeLanguages)
									}
								}
								.background(Color(white: 0.11))
								.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
							}

							HStack(spacing: 12) {
								Text("المعرف")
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
									HStack(spacing: 4) {
										Image(systemName: copiedBundle ? "checkmark" : "doc.on.doc")
										Text(copiedBundle ? "تم" : "نسخ")
									}
									.font(.caption.bold())
									.padding(.horizontal, 12)
									.padding(.vertical, 7)
									.background(Color.accentColor.opacity(0.22))
									.foregroundStyle(Color.accentColor)
									.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
								}
							}
							.padding(.horizontal, 14)
							.padding(.vertical, 10)
							.background(Color(white: 0.11))
							.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

							if !similarApps.isEmpty {
								VStack(alignment: .leading, spacing: 12) {
									Text("تطبيقات مشابهة")
										.font(.title3.bold())
										.foregroundStyle(.white)

									ScrollView(.horizontal, showsIndicators: false) {
										HStack(spacing: 14) {
											ForEach(similarApps) { item in
												Button {
													selectedSimilarApp = item
												} label: {
													VStack(spacing: 6) {
														RoomAppIconView(urlString: item.iconURL, size: 64, radius: 15)
														Text(item.name)
															.font(.caption2)
															.foregroundStyle(.white)
															.lineLimit(1)
															.frame(width: 68)
													}
												}
												.buttonStyle(.plain)
											}
										}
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
						} else {
							VStack(spacing: 12) {
								Image(systemName: "star.leadinghalf.filled")
									.font(.largeTitle)
									.foregroundStyle(.yellow)
								Text("4.9 من 5")
									.font(.title2.bold())
									.foregroundStyle(.white)
								Text("تقييم المستخدمين لهذه النسخة المعدلة")
									.font(.caption)
									.foregroundStyle(.gray)
							}
							.frame(maxWidth: .infinity)
							.padding(.vertical, 40)
							.background(Color(white: 0.11))
							.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
						}
					}
					.padding(.horizontal)
				}
				.padding(.bottom, viewModel.installStage != .idle ? 165 : 105)
			}
			.ignoresSafeArea(edges: .top)

			VStack {
				HStack {
					Button { dismiss() } label: {
						Circle()
							.fill(Color.black.opacity(0.6))
							.frame(width: 36, height: 36)
							.overlay(
								Image(systemName: "chevron.right")
									.font(.subheadline.bold())
									.foregroundStyle(.white)
							)
					}
					Spacer()
					if let shareURL = URL(string: app.downloadURL), !app.downloadURL.isEmpty {
						ShareLink(item: shareURL) {
							Circle()
								.fill(Color.black.opacity(0.6))
								.frame(width: 36, height: 36)
								.overlay(
									Image(systemName: "square.and.arrow.up")
										.font(.subheadline)
										.foregroundStyle(.white)
								)
						}
					}
				}
				.padding(.horizontal)
				.padding(.top, 8)
				Spacer()
			}

			VStack(spacing: 10) {
				if viewModel.installStage != .idle, let activeItem = viewModel.activeApp {
					RoomFloatingInstallBar(
						app: activeItem,
						viewModel: viewModel,
						onTap: {
							showQueueSheet = true
						},
						onActionTap: {
							viewModel.reopenNativeInstallPrompt()
						}
					)
					.padding(.horizontal)
					.transition(.move(edge: .bottom).combined(with: .opacity))
				}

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
						ZStack(alignment: .leading) {
							if isThisAppActive && (viewModel.installStage == .downloading || viewModel.installStage == .signing) {
								GeometryReader { geo in
									Color.accentColor.opacity(0.32)
										.frame(width: geo.size.width * viewModel.progressValue)
										.animation(.easeOut(duration: 0.25), value: viewModel.progressValue)
								}
							}

							HStack(spacing: 8) {
								if isThisAppActive && viewModel.installStage == .downloading {
									Text("جارِ التحميل \(percentInt)%")
										.font(.headline)
								} else if isThisAppActive && viewModel.installStage == .signing {
									Text("جارِ التوقيع \(percentInt)%")
										.font(.headline)
								} else if isThisAppActive && viewModel.installStage == .installing {
									ProgressView()
										.tint(.white)
									Text("جارِ تثبيت التطبيق...")
										.font(.headline)
								} else if isThisAppActive && viewModel.installStage == .installed {
									Image(systemName: "checkmark.circle.fill")
										.font(.headline)
									Text("تم التثبيت ✓")
										.font(.headline)
								} else if isThisAppQueued {
									Image(systemName: "clock.fill")
										.font(.headline)
									Text("في طابور التثبيت")
										.font(.headline)
								} else {
									Image(systemName: "arrow.down.to.line")
										.font(.headline)
									Text(viewModel.isAppOwned(app) ? "تثبيت مجدداً • \(app.size)" : "تثبيت • \(app.size)")
										.font(.headline)
								}
							}
							.foregroundStyle(.white)
							.frame(maxWidth: .infinity, maxHeight: .infinity)
						}
						.frame(maxWidth: .infinity)
						.frame(height: 50)
						.background(
							app.downloadURL.isEmpty
								? Color.gray
								: (isThisAppActive && viewModel.installStage == .installed
									? Color.green
									: (isThisAppActive && viewModel.installStage != .installing ? Color(white: 0.16) : Color.accentColor))
						)
						.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
					}
					.disabled(
						app.downloadURL.isEmpty
							|| isThisAppQueued
							|| (isThisAppActive && (viewModel.installStage == .downloading || viewModel.installStage == .signing))
					)

					Button {
						UIPasteboard.general.string = app.downloadURL
					} label: {
						RoundedRectangle(cornerRadius: 14, style: .continuous)
							.fill(Color(white: 0.14))
							.frame(width: 50, height: 50)
							.overlay(Image(systemName: "square.on.square").foregroundStyle(.white))
					}

					Button {
						viewModel.toggleFavorite(app)
					} label: {
						let isFav = viewModel.favoriteIDs.contains(app.id)
						RoundedRectangle(cornerRadius: 14, style: .continuous)
							.fill(Color(white: 0.14))
							.frame(width: 50, height: 50)
							.overlay(
								Image(systemName: isFav ? "heart.fill" : "heart")
									.foregroundStyle(isFav ? .pink : .pink.opacity(0.8))
							)
					}
				}
				.padding(.horizontal)
			}
			.padding(.vertical, 10)
			.background(Color.black.opacity(0.94))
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
				if let urlStr = selectedScreenshotURL, let url = URL(string: urlStr) {
					AsyncImage(url: url) { image in
						image
							.resizable()
							.scaledToFit()
							.frame(maxWidth: .infinity, maxHeight: .infinity)
					} placeholder: {
						ProgressView().tint(.white)
					}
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

// MARK: - 7. طابور التثبيت + الشريط العائم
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
										Text("جارِ تثبيت التطبيق...")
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
					RoomAppIconView(urlString: app.iconURL, size: 42, radius: 11)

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
								Text("تم التوقيع ✓")
									.foregroundStyle(.green)
								Text("• جارِ تثبيت التطبيق...")
									.foregroundStyle(.gray)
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
									.frame(height: 3.5)
								Capsule()
									.fill(viewModel.installStage == .installed || viewModel.installStage == .installing ? Color.green : Color.accentColor)
									.frame(width: max(8, geo.size.width * viewModel.progressValue), height: 3.5)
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
						.padding(.horizontal, 12)
						.padding(.vertical, 6)
						.background(Color.accentColor)
						.foregroundStyle(.white)
						.clipShape(Capsule())
				}
			}

			Button {
				viewModel.cancelSilentInstall()
			} label: {
				Circle()
					.fill(Color.white.opacity(0.12))
					.frame(width: 28, height: 28)
					.overlay(
						Image(systemName: "xmark")
							.font(.caption2.bold())
							.foregroundStyle(.white.opacity(0.8))
					)
			}
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 10)
		.background(Color(white: 0.13).opacity(0.98))
		.overlay(
			RoundedRectangle(cornerRadius: 18, style: .continuous)
				.stroke(Color.white.opacity(0.1), lineWidth: 1)
		)
		.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
		.shadow(color: .black.opacity(0.55), radius: 14, y: 6)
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
			} else if viewModel.isAppOwned(app) {
				Text("ممتلك")
					.font(.subheadline.bold())
					.padding(.horizontal, 16)
					.padding(.vertical, 6)
					.background(lightStyle ? Color.white.opacity(0.18) : Color.white.opacity(0.1))
					.foregroundStyle(lightStyle ? .white.opacity(0.9) : .gray)
					.clipShape(Capsule())
			} else {
				Text("حصول")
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
					Text(app.subtitle)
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

	var body: some View {
		AsyncImage(url: URL(string: urlString)) { image in
			image.resizable().scaledToFill()
		} placeholder: {
			RoundedRectangle(cornerRadius: radius, style: .continuous)
				.fill(
					LinearGradient(
						colors: [Color(white: 0.22), Color(white: 0.12)],
						startPoint: .topLeading,
						endPoint: .bottomTrailing
					)
				)
				.overlay(
					Image(systemName: "app.fill")
						.font(.system(size: size * 0.42))
						.foregroundStyle(.white.opacity(0.85))
				)
		}
		.frame(width: size, height: size)
		.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
	}
}

private struct RoomPillButton: View {
	let title: String
	let isSelected: Bool
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Text(title)
				.font(.subheadline.bold())
				.foregroundStyle(isSelected ? .white : .gray)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 9)
				.background(isSelected ? Color(white: 0.22) : Color.clear)
				.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
		}
	}
}

private struct RoomSpecCell: View {
	let title: String
	let value: String

	var body: some View {
		VStack(spacing: 6) {
			Text(title)
				.font(.caption2)
				.foregroundStyle(.gray)
			Text(value)
				.font(.system(.subheadline, design: .monospaced).bold())
				.foregroundStyle(.white)
				.lineLimit(1)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 14)
	}
}
