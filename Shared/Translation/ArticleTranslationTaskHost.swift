//
//  ArticleTranslationTaskHost.swift
//  NetNewsWire
//
//  Created by Cursor on 11/29/26.
//

import SwiftUI
import Translation

/// Zero-height host for `.translationTask`. It stays in the window so the system can present a language download.
/// Do not set `isHidden` on this view: a hidden host can prevent that sheet from appearing.
struct ArticleTranslationTaskHost: View {

	var controller: ArticleTranslationController

	var body: some View {
		Color.clear
			.frame(maxWidth: .infinity, minHeight: 0, maxHeight: 0)
			.accessibilityHidden(true)
			.translationTask(controller.configuration) { session in
				await controller.perform(session)
			}
	}
}

#if os(macOS)
import AppKit

@MainActor enum ArticleTranslationHost {

	@discardableResult
	static func install(controller: ArticleTranslationController, in parent: NSView) -> NSView {
		let hostingView = NSHostingView(rootView: ArticleTranslationTaskHost(controller: controller))
		hostingView.sizingOptions = []
		hostingView.translatesAutoresizingMaskIntoConstraints = false
		parent.addSubview(hostingView)
		NSLayoutConstraint.activate([
			hostingView.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
			hostingView.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
			hostingView.topAnchor.constraint(equalTo: parent.topAnchor),
			hostingView.heightAnchor.constraint(equalToConstant: 0)
		])
		return hostingView
	}
}
#else
import UIKit

@MainActor enum ArticleTranslationHost {

	static func install(controller: ArticleTranslationController, in parent: UIViewController) {
		let hostingController = UIHostingController(rootView: ArticleTranslationTaskHost(controller: controller))
		hostingController.safeAreaRegions = []
		hostingController.sizingOptions = []
		hostingController.view.backgroundColor = .clear
		hostingController.view.isUserInteractionEnabled = false
		hostingController.view.translatesAutoresizingMaskIntoConstraints = false
		parent.addChild(hostingController)
		parent.view.addSubview(hostingController.view)
		NSLayoutConstraint.activate([
			hostingController.view.leadingAnchor.constraint(equalTo: parent.view.leadingAnchor),
			hostingController.view.trailingAnchor.constraint(equalTo: parent.view.trailingAnchor),
			hostingController.view.topAnchor.constraint(equalTo: parent.view.topAnchor),
			hostingController.view.heightAnchor.constraint(equalToConstant: 0)
		])
		hostingController.didMove(toParent: parent)
	}
}
#endif
