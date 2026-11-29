//
//  ArticleTranslationModels.swift
//  NetNewsWire
//
//  Created by Cursor on 11/29/26.
//

import Foundation

/// How the translation sits next to the original article. There is no side-by-side layout.
enum ArticleTranslationLayout: String, Sendable, CaseIterable {
	case interleaved
	case stacked

	var displayName: String {
		switch self {
		case .interleaved:
			String(localized: "After each paragraph", comment: "Bilingual layout: translation follows each original block")
		case .stacked:
			String(localized: "After the article", comment: "Bilingual layout: full translation follows the original article")
		}
	}
}

struct ArticleTranslationBlock: Sendable, Equatable {
	var id: String
	var text: String
}

struct ArticleTranslationCollected: Sendable, Equatable {
	var title: String
	var blocks: [ArticleTranslationBlock]
}

struct ArticleTranslationCachedBlock: Sendable, Equatable {
	var source: String
	var translation: String
}

struct ArticleTranslationCacheEntry: Sendable, Equatable {
	var titleTranslation: String?
	var blocks: [ArticleTranslationCachedBlock]
}

struct ArticleTranslationCacheKey: Hashable, Sendable {
	var articleID: String
	var bodyHash: Int
	var readerView: Bool
	var targetLanguageID: String
	var layout: ArticleTranslationLayout
}

struct ArticleTranslationInsertItem: Sendable, Equatable, Codable {
	var id: String
	var text: String
}

struct ArticleTranslationUIState: Equatable {
	var isShowing: Bool = false
	var isTranslating: Bool = false
	var progressLabel: String?
	var statusMessage: String?

	static let idle = ArticleTranslationUIState()
}

enum ArticleTranslationBatching {

	static let maxBlocksPerBatch = 25
	static let maxCharactersPerBatch = 6_000

	static func batches(from blocks: [ArticleTranslationBlock]) -> [[ArticleTranslationBlock]] {
		var batches: [[ArticleTranslationBlock]] = []
		var current: [ArticleTranslationBlock] = []
		var characters = 0

		for block in blocks {
			let count = block.text.count
			let overflows = !current.isEmpty && (current.count >= maxBlocksPerBatch || characters + count > maxCharactersPerBatch)
			if overflows {
				batches.append(current)
				current = []
				characters = 0
			}
			current.append(block)
			characters += count
		}

		if !current.isEmpty {
			batches.append(current)
		}
		return batches
	}
}

enum ArticleTranslationLanguage {

	/// Region-only differences (`en` and `en-GB`) match. Script differences (`zh-Hans` and `zh-Hant`) do not.
	static func sameLanguage(_ source: Locale.Language, _ target: Locale.Language) -> Bool {
		guard let sourceCode = source.languageCode, let targetCode = target.languageCode, sourceCode == targetCode else {
			return false
		}
		return source.script == target.script
	}
}

enum ArticleTranslationPairing {

	/// Match cached translations back onto a freshly collected DOM. Order is preferred; duplicate source text is consumed once.
	static func pair(collected: [ArticleTranslationBlock], cached: [ArticleTranslationCachedBlock]) -> [ArticleTranslationInsertItem] {
		var remaining = cached
		var items: [ArticleTranslationInsertItem] = []

		for block in collected {
			guard let index = remaining.firstIndex(where: { $0.source == block.text }) else {
				continue
			}
			let match = remaining.remove(at: index)
			guard !match.translation.isEmpty else {
				continue
			}
			items.append(ArticleTranslationInsertItem(id: block.id, text: match.translation))
		}

		return items
	}
}

@MainActor enum ArticleTranslationCache {

	private static let limit = 20
	private static var storage: [ArticleTranslationCacheKey: ArticleTranslationCacheEntry] = [:]
	private static var order: [ArticleTranslationCacheKey] = []

	static func entry(for key: ArticleTranslationCacheKey) -> ArticleTranslationCacheEntry? {
		storage[key]
	}

	static func store(_ entry: ArticleTranslationCacheEntry, for key: ArticleTranslationCacheKey) {
		if storage[key] == nil {
			order.append(key)
		}
		storage[key] = entry
		while order.count > limit {
			let expired = order.removeFirst()
			storage[expired] = nil
		}
	}

	static func key(articleID: String, body: String, readerView: Bool, targetLanguageID: String, layout: ArticleTranslationLayout) -> ArticleTranslationCacheKey {
		var hasher = Hasher()
		hasher.combine(body)
		return ArticleTranslationCacheKey(articleID: articleID, bodyHash: hasher.finalize(), readerView: readerView, targetLanguageID: targetLanguageID, layout: layout)
	}
}
