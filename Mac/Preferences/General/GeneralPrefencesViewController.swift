//
//  GeneralPrefencesViewController.swift
//  NetNewsWire
//
//  Created by Brent Simmons on 9/3/18.
//  Copyright © 2018 Ranchero Software. All rights reserved.
//

import AppKit
import RSCore
import RSWeb
import UserNotifications
import UniformTypeIdentifiers

final class GeneralPreferencesViewController: NSViewController {
	@IBOutlet var defaultBrowserPopup: NSPopUpButton!
	@IBOutlet var showUnreadCountsButton: NSButton?
	@IBOutlet var showUnreadCountDotButton: NSButton?
	@IBOutlet var hideUnreadCountsButton: NSButton?

	private var translationLanguagePopup: NSPopUpButton?
	private var translationLayoutPopup: NSPopUpButton?

	convenience init() {
		self.init(nibName: "GeneralPreferencesView", bundle: nil)
	}

	public override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
		super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
		commonInit()
	}

	public required init?(coder: NSCoder) {
		super.init(coder: coder)
		commonInit()
	}

	override func viewDidLoad() {
		super.viewDidLoad()
		installTranslationControls()
		view.sizeToFittingSize()
	}

	override func viewWillAppear() {
		super.viewWillAppear()
		updateUI()
		updateNotificationSettings()
		reloadTranslationLanguages()
	}

	// MARK: - Notifications

	@objc func applicationWillBecomeActive(_ note: Notification) {
		updateUI()
	}

	@objc func handleUnreadCountDisplaySettingDidChange(_ notification: Notification) {
		updateUnreadCountDisplayButtons()
	}

	// MARK: - Actions

	@IBAction func unreadCountDisplaySettingDidChange(_ sender: NSButton) {
		guard let unreadCountDisplay = UnreadCountDisplay(rawValue: sender.tag) else {
			return
		}
		AppDefaults.unreadCountDisplay = unreadCountDisplay
	}

	@IBAction func translationLanguageDidChange(_ sender: NSPopUpButton) {
		AppDefaults.translationTargetLanguageID = sender.selectedItem?.representedObject as? String ?? ""
	}

	@IBAction func translationLayoutDidChange(_ sender: NSPopUpButton) {
		guard let rawValue = sender.selectedItem?.representedObject as? String, let layout = ArticleTranslationLayout(rawValue: rawValue) else {
			return
		}
		AppDefaults.translationLayout = layout
	}

	@IBAction func browserPopUpDidChangeValue(_ sender: Any?) {
		guard let menuItem = defaultBrowserPopup.selectedItem else {
			return
		}

		let bundleID = menuItem.representedObject as? String
		AppDefaults.defaultBrowserID = bundleID
		updateBrowserPopup()
	}

}

// MARK: - Private

private extension GeneralPreferencesViewController {

	func commonInit() {
		NotificationCenter.default.addObserver(self, selector: #selector(applicationWillBecomeActive(_:)), name: NSApplication.willBecomeActiveNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(handleUnreadCountDisplaySettingDidChange(_:)), name: .unreadCountDisplaySettingDidChange, object: nil)
	}

	func updateUI() {
		updateBrowserPopup()
		updateUnreadCountDisplayButtons()
	}

	func updateUnreadCountDisplayButtons() {
		let selectedTag = AppDefaults.unreadCountDisplay.rawValue
		for case let button? in [showUnreadCountsButton, showUnreadCountDotButton, hideUnreadCountsButton] {
			button.state = button.tag == selectedTag ? .on : .off
		}
	}

	func updateBrowserPopup() {
		let menu = defaultBrowserPopup.menu!
		let allBrowsers = MacWebBrowser.sortedBrowsers()

		menu.removeAllItems()

		let defaultBrowser = MacWebBrowser.default

		let defaultBrowserFormat = NSLocalizedString("System Default (%@)", comment: "Default browser item title format")
		let defaultBrowserTitle = String(format: defaultBrowserFormat, defaultBrowser.name!)
		let item = NSMenuItem(title: defaultBrowserTitle, action: nil, keyEquivalent: "")
		let icon = defaultBrowser.icon!
		icon.size = NSSize(width: 16.0, height: 16.0)
		item.image = icon

		menu.addItem(item)
		menu.addItem(NSMenuItem.separator())

		let baseFont = NSFont.menuFont(ofSize: 0)
		let smallFont = NSFont.menuFont(ofSize: baseFont.pointSize - 2)

		let duplicates = MacWebBrowser.duplicateBrowserNames(in: allBrowsers)

		for browser in allBrowsers {
			guard let name = browser.name else { continue }

			let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
			item.representedObject = browser.bundlePath

			// override title with attributedTitle if browser name has duplicates
			if duplicates.contains(name) {
				let title = NSMutableAttributedString(
					string: name,
					attributes: [
						.font: NSFont.menuFont(ofSize: 0)
					]
				)

				title.append(NSAttributedString(
					string: " - \(MacWebBrowser.displayPath(of: browser.url))",
					attributes: [
						.font: smallFont,
						.foregroundColor: NSColor.secondaryLabelColor
					]
				))

				item.attributedTitle = title
			}

			let icon = browser.icon ?? NSWorkspace.shared.icon(for: UTType.applicationBundle)
			icon.size = NSSize(width: 16.0, height: 16.0)
			item.image = browser.icon
			menu.addItem(item)
		}

		defaultBrowserPopup.selectItem(at: defaultBrowserPopup.indexOfItem(withRepresentedObject: AppDefaults.defaultBrowserID))
	}

	func updateNotificationSettings() {
		UNUserNotificationCenter.current().getNotificationSettings { (settings) in
			if settings.authorizationStatus == .authorized {
				DispatchQueue.main.async {
					NSApplication.shared.registerForRemoteNotifications()
				}
			}
		}
	}

	func installTranslationControls() {
		guard let content = view.subviews.first(where: { $0.subviews.contains(where: { $0 is NSPopUpButton }) }) else {
			return
		}
		let popups = content.subviews.compactMap { $0 as? NSPopUpButton }
		guard let anchor = popups.min(by: { $0.frame.minY < $1.frame.minY }) else {
			return
		}
		let labelAnchor = content.subviews.compactMap { $0 as? NSTextField }.min(by: { $0.frame.minY < $1.frame.minY })

		for constraint in content.constraints {
			let first = constraint.firstItem as? NSView
			let second = constraint.secondItem as? NSView
			let pinsBottom = (first === content && constraint.firstAttribute == .bottom && second === anchor) || (second === content && constraint.secondAttribute == .bottom && first === anchor)
			if pinsBottom {
				constraint.isActive = false
			}
		}

		let separator = NSBox()
		separator.boxType = .separator
		separator.translatesAutoresizingMaskIntoConstraints = false

		let languageLabel = NSTextField(labelWithString: NSLocalizedString("Translate To:", comment: "Preferences label for the article translation language"))
		languageLabel.alignment = .right
		languageLabel.translatesAutoresizingMaskIntoConstraints = false

		let languagePopup = NSPopUpButton()
		languagePopup.translatesAutoresizingMaskIntoConstraints = false
		languagePopup.target = self
		languagePopup.action = #selector(translationLanguageDidChange(_:))
		translationLanguagePopup = languagePopup

		let layoutLabel = NSTextField(labelWithString: NSLocalizedString("Translation Layout:", comment: "Preferences label for bilingual article layout"))
		layoutLabel.alignment = .right
		layoutLabel.translatesAutoresizingMaskIntoConstraints = false

		let layoutPopup = NSPopUpButton()
		layoutPopup.translatesAutoresizingMaskIntoConstraints = false
		layoutPopup.target = self
		layoutPopup.action = #selector(translationLayoutDidChange(_:))
		for layout in ArticleTranslationLayout.allCases {
			let item = NSMenuItem(title: layout.displayName, action: nil, keyEquivalent: "")
			item.representedObject = layout.rawValue
			layoutPopup.menu?.addItem(item)
		}
		layoutPopup.selectItem(at: ArticleTranslationLayout.allCases.firstIndex(of: AppDefaults.translationLayout) ?? 0)
		translationLayoutPopup = layoutPopup

		let help = NSTextField(wrappingLabelWithString: NSLocalizedString("Translations stay on this device. The first time a language is needed, the system may ask to download it.", comment: "Preferences explanation for on-device article translation"))
		help.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
		help.textColor = .secondaryLabelColor
		help.translatesAutoresizingMaskIntoConstraints = false

		content.addSubview(separator)
		content.addSubview(languageLabel)
		content.addSubview(languagePopup)
		content.addSubview(layoutLabel)
		content.addSubview(layoutPopup)
		content.addSubview(help)

		NSLayoutConstraint.activate([
			separator.topAnchor.constraint(equalTo: anchor.bottomAnchor, constant: 20),
			separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -1),
			languagePopup.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 20),
			languagePopup.leadingAnchor.constraint(equalTo: anchor.leadingAnchor),
			languagePopup.trailingAnchor.constraint(equalTo: anchor.trailingAnchor),
			languageLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor),
			languageLabel.trailingAnchor.constraint(equalTo: labelAnchor?.trailingAnchor ?? content.leadingAnchor, constant: labelAnchor == nil ? 100 : 0),
			languageLabel.firstBaselineAnchor.constraint(equalTo: languagePopup.firstBaselineAnchor),
			layoutPopup.topAnchor.constraint(equalTo: languagePopup.bottomAnchor, constant: 12),
			layoutPopup.leadingAnchor.constraint(equalTo: languagePopup.leadingAnchor),
			layoutPopup.trailingAnchor.constraint(equalTo: languagePopup.trailingAnchor),
			layoutLabel.leadingAnchor.constraint(equalTo: languageLabel.leadingAnchor),
			layoutLabel.trailingAnchor.constraint(equalTo: languageLabel.trailingAnchor),
			layoutLabel.firstBaselineAnchor.constraint(equalTo: layoutPopup.firstBaselineAnchor),
			help.topAnchor.constraint(equalTo: layoutPopup.bottomAnchor, constant: 8),
			help.leadingAnchor.constraint(equalTo: languagePopup.leadingAnchor),
			help.trailingAnchor.constraint(equalTo: content.trailingAnchor),
			content.bottomAnchor.constraint(equalTo: help.bottomAnchor, constant: 4)
		])
	}

	func reloadTranslationLanguages() {
		guard let popup = translationLanguagePopup else {
			return
		}
		Task { @MainActor in
			let languages = await ArticleTranslationLanguages.supported()
			let selectedID = AppDefaults.translationTargetLanguageID
			popup.removeAllItems()

			let systemItem = NSMenuItem(title: NSLocalizedString("System Language", comment: "Translation target follows the system language"), action: nil, keyEquivalent: "")
			systemItem.representedObject = ""
			popup.menu?.addItem(systemItem)

			if languages.isEmpty {
				let unavailable = NSMenuItem(title: NSLocalizedString("Languages appear on a device that supports translation", comment: "Shown when the system has no translation languages to list"), action: nil, keyEquivalent: "")
				unavailable.isEnabled = false
				popup.menu?.addItem(unavailable)
			} else {
				popup.menu?.addItem(NSMenuItem.separator())
				for language in languages {
					let item = NSMenuItem(title: ArticleTranslationLanguages.displayName(for: language), action: nil, keyEquivalent: "")
					item.representedObject = language.minimalIdentifier
					popup.menu?.addItem(item)
				}
			}

			let index = popup.indexOfItem(withRepresentedObject: selectedID)
			popup.selectItem(at: index >= 0 ? index : 0)
		}
	}

	@objc var openFeedsInDefaultNewsReader: Bool {
		get {
			return AppDefaults.subscribeToFeedsInDefaultBrowser
		}
		set {
			AppDefaults.subscribeToFeedsInDefaultBrowser = newValue
		}
	}
}
