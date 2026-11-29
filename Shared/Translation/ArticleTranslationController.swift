//
//  ArticleTranslationController.swift
//  NetNewsWire
//
//  Created by Cursor on 11/29/26.
//

import Foundation
import Observation
import os
import Translation
import WebKit

/// One on-demand translation of the article currently on screen.
///
/// The `TranslationSession` is used only inside `perform(_:)`, which runs from the SwiftUI
/// `.translationTask` closure. It is not stored. Article text is never written to the log.
@MainActor @Observable final class ArticleTranslationController {

	private static let logger = Logger(subsystem: Logger.nnwSubsystem, category: "ArticleTranslation")

	var configuration: TranslationSession.Configuration?

	private(set) var uiState = ArticleTranslationUIState.idle

	weak var webView: WKWebView?

	private var context: Context?
	private var pendingJob: Job?
	private var activeKey: ArticleTranslationCacheKey?
	private var runToken = 0
	private var sessionGeneration = 0

	func updateContext(articleID: String, body: String, readerView: Bool) {
		context = Context(articleID: articleID, body: body, readerView: readerView)
	}

	/// Drop in-flight work and hide the translation. Used when the article or reader-view body changes.
	func deactivate() {
		runToken += 1
		pendingJob = nil
		activeKey = nil
		uiState = .idle
		publish()
	}

	func toggle() async {
		guard AppDefaults.isArticleContentJavascriptEnabled else {
			uiState.statusMessage = Self.javascriptRequiredMessage
			uiState.isShowing = false
			uiState.isTranslating = false
			uiState.progressLabel = nil
			publish()
			return
		}

		guard let webView, context != nil else {
			return
		}

		if uiState.isTranslating {
			deactivate()
			await ArticleTranslationDOM.clear(in: webView)
			return
		}

		if uiState.isShowing {
			uiState.isShowing = false
			uiState.statusMessage = nil
			activeKey = nil
			await ArticleTranslationDOM.clear(in: webView)
			publish()
			return
		}

		let key = cacheKey()
		if let key, let entry = ArticleTranslationCache.entry(for: key) {
			activeKey = key
			uiState.isShowing = true
			uiState.statusMessage = nil
			await reinsert(entry, layout: key.layout)
			publish()
			return
		}

		guard let collected = await ArticleTranslationDOM.collect(in: webView) else {
			uiState.statusMessage = Self.couldNotReadMessage
			publish()
			return
		}

		guard !collected.blocks.isEmpty || !collected.title.isEmpty else {
			uiState.statusMessage = Self.nothingToTranslateMessage
			publish()
			return
		}

		guard let key else {
			return
		}

		runToken += 1
		let job = Job(token: runToken, key: key, title: collected.title, blocks: collected.blocks)
		pendingJob = job
		activeKey = key
		uiState.isTranslating = true
		uiState.isShowing = false
		uiState.statusMessage = nil
		uiState.progressLabel = Self.progressLabel(completed: 0, total: job.total)
		publish()
		startSession()
	}

	/// Called from `.translationTask`. Do not keep the session after this method returns.
	func perform(_ session: TranslationSession) async {
		let token = pendingJob?.token ?? runToken
		let generation = sessionGeneration
		defer {
			Task { @MainActor in
				if self.sessionGeneration == generation {
					self.configuration = nil
				}
			}
		}

		guard let job = pendingJob, job.token == token else {
			return
		}

		do {
			var translated: [ArticleTranslationCachedBlock] = []
			let batches = ArticleTranslationBatching.batches(from: job.blocks)
			var completed = 0
			var checkedSourceLanguage = false

			for batch in batches {
				guard pendingJob?.token == token else {
					return
				}
				let requests = batch.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id) }
				let responses = try await session.translations(from: requests)
				if !checkedSourceLanguage {
					checkedSourceLanguage = true
					if !responses.isEmpty && responses.allSatisfy({ ArticleTranslationLanguage.sameLanguage($0.sourceLanguage, $0.targetLanguage) }) {
						await finishSameLanguage(token: token)
						return
					}
				}
				for (block, response) in zip(batch, responses) {
					translated.append(ArticleTranslationCachedBlock(source: block.text, translation: response.targetText))
				}
				completed += batch.count
				uiState.progressLabel = Self.progressLabel(completed: completed, total: job.total)
				publish()
			}

			var titleTranslation: String?
			if !job.title.isEmpty {
				guard pendingJob?.token == token else {
					return
				}
				let responses = try await session.translations(from: [TranslationSession.Request(sourceText: job.title, clientIdentifier: "nnw-title")])
				guard let response = responses.first else {
					throw TranslationError.emptyResponse
				}
				if ArticleTranslationLanguage.sameLanguage(response.sourceLanguage, response.targetLanguage) {
					if translated.isEmpty {
						await finishSameLanguage(token: token)
						return
					}
				} else {
					titleTranslation = response.targetText
				}
				completed += 1
				uiState.progressLabel = Self.progressLabel(completed: completed, total: job.total)
				publish()
			}

			guard pendingJob?.token == token else {
				return
			}

			let entry = ArticleTranslationCacheEntry(titleTranslation: titleTranslation, blocks: translated)
			ArticleTranslationCache.store(entry, for: job.key)
			pendingJob = nil
			uiState.isTranslating = false
			uiState.isShowing = true
			uiState.progressLabel = nil
			uiState.statusMessage = nil
			await reinsert(entry, layout: job.key.layout)
			publish()
		} catch {
			guard pendingJob?.token == token else {
				return
			}
			pendingJob = nil
			uiState.isTranslating = false
			uiState.progressLabel = nil
			if Self.isCancellation(error) {
				uiState.statusMessage = nil
			} else {
				uiState.statusMessage = Self.failedMessage
				Self.logger.error("Article translation failed.")
				if let webView {
					await ArticleTranslationDOM.showStatus(Self.failedMessage, in: webView)
				}
			}
			publish()
		}
	}

	/// Theme and text-size reloads rebuild the page. Put the cached translation back without a new request.
	func pageFinishedLoading() {
		guard uiState.isShowing, !uiState.isTranslating, let key = activeKey, let entry = ArticleTranslationCache.entry(for: key) else {
			return
		}
		let layout = key.layout
		Task { @MainActor in
			await self.reinsert(entry, layout: layout)
		}
	}

	// MARK: - Private

	private struct Context {
		var articleID: String
		var body: String
		var readerView: Bool
	}

	private enum TranslationError: Error {
		case emptyResponse
	}

	private struct Job {
		var token: Int
		var key: ArticleTranslationCacheKey
		var title: String
		var blocks: [ArticleTranslationBlock]

		var total: Int {
			blocks.count + (title.isEmpty ? 0 : 1)
		}
	}

	private func startSession() {
		sessionGeneration += 1
		let target = AppDefaults.translationTargetLanguage
		var configuration = TranslationSession.Configuration(source: nil, target: target)
		configuration.invalidate()
		self.configuration = configuration
	}

	private func cacheKey() -> ArticleTranslationCacheKey? {
		guard let context else {
			return nil
		}
		return ArticleTranslationCache.key(
			articleID: context.articleID,
			body: context.body,
			readerView: context.readerView,
			targetLanguageID: AppDefaults.translationTargetLanguage.minimalIdentifier,
			layout: AppDefaults.translationLayout
		)
	}

	private func reinsert(_ entry: ArticleTranslationCacheEntry, layout: ArticleTranslationLayout) async {
		guard let webView, let collected = await ArticleTranslationDOM.collect(in: webView) else {
			return
		}
		let items = ArticleTranslationPairing.pair(collected: collected.blocks, cached: entry.blocks)
		let payload = ArticleTranslationDOM.InsertPayload(
			layout: layout.rawValue,
			items: items,
			title: entry.titleTranslation,
			stackHeading: String(localized: "Translation", comment: "Heading above a stacked article translation")
		)
		await ArticleTranslationDOM.insert(payload, in: webView)
	}

	private func finishSameLanguage(token: Int) async {
		guard pendingJob?.token == token else {
			return
		}
		pendingJob = nil
		uiState.isTranslating = false
		uiState.isShowing = false
		uiState.progressLabel = nil
		uiState.statusMessage = Self.sameLanguageMessage
		if let webView {
			await ArticleTranslationDOM.showStatus(Self.sameLanguageMessage, in: webView)
		}
		publish()
	}

	private func publish() {
		NotificationCenter.default.post(name: .articleTranslationStateDidChange, object: self)
	}

	private static func progressLabel(completed: Int, total: Int) -> String {
		"\(completed)/\(total)"
	}

	static func isCancellation(_ error: Error) -> Bool {
		if error is CancellationError {
			return true
		}
		let nsError = error as NSError
		if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
			return true
		}
		return nsError.localizedDescription.localizedCaseInsensitiveContains("cancel")
	}

	static let javascriptRequiredMessage = String(localized: "Turn on JavaScript in Settings to translate articles.", comment: "Article translation needs the article web view’s JavaScript")
	static let couldNotReadMessage = String(localized: "The article couldn’t be read for translation.", comment: "Collecting translatable text from the article page failed")
	static let nothingToTranslateMessage = String(localized: "This article has no text to translate.", comment: "The article body has no translatable blocks")
	static let sameLanguageMessage = String(localized: "This article is already in the translation language.", comment: "Source and target languages match, so no translation is shown")
	static let failedMessage = String(localized: "Translation couldn’t be completed.", comment: "On-device translation failed or the language could not be prepared")
}
