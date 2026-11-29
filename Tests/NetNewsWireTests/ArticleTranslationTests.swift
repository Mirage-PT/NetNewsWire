//
//  ArticleTranslationTests.swift
//  NetNewsWireTests
//
//  Created by Cursor on 11/29/26.
//

import Foundation
import Testing

@testable import NetNewsWire

@Suite struct ArticleTranslationTests {

	@Test func batchesSplitOnBlockCountAndCharacterCap() {
		let blocks = (0..<30).map { index in
			ArticleTranslationBlock(id: "nnw-b-\(index)", text: String(repeating: "a", count: 100))
		}
		let batches = ArticleTranslationBatching.batches(from: blocks)
		#expect(batches.count == 2)
		#expect(batches[0].count == ArticleTranslationBatching.maxBlocksPerBatch)
		#expect(batches[1].count == 5)

		let long = ArticleTranslationBlock(id: "long", text: String(repeating: "b", count: 4_000))
		let short = ArticleTranslationBlock(id: "short", text: "cd")
		let characterBatches = ArticleTranslationBatching.batches(from: [long, long, short])
		#expect(characterBatches.count == 2)
		#expect(characterBatches[0].count == 1)
		#expect(characterBatches[1].map(\.id) == ["long", "short"])
	}

	@Test func pairingConsumesDuplicateSourceOnceAndSkipsEmptyTranslations() {
		let collected = [
			ArticleTranslationBlock(id: "nnw-b-0", text: "Hello"),
			ArticleTranslationBlock(id: "nnw-b-1", text: "Hello"),
			ArticleTranslationBlock(id: "nnw-b-2", text: "Gone")
		]
		let cached = [
			ArticleTranslationCachedBlock(source: "Hello", translation: "你好"),
			ArticleTranslationCachedBlock(source: "Hello", translation: "您好"),
			ArticleTranslationCachedBlock(source: "Gone", translation: "")
		]
		let paired = ArticleTranslationPairing.pair(collected: collected, cached: cached)
		#expect(paired == [
			ArticleTranslationInsertItem(id: "nnw-b-0", text: "你好"),
			ArticleTranslationInsertItem(id: "nnw-b-1", text: "您好")
		])
	}

	@Test func sameLanguageTreatsScriptAsSignificant() {
		let english = Locale.Language(identifier: "en")
		let british = Locale.Language(identifier: "en-GB")
		let simplified = Locale.Language(identifier: "zh-Hans")
		let traditional = Locale.Language(identifier: "zh-Hant")
		#expect(ArticleTranslationLanguage.sameLanguage(english, british))
		#expect(!ArticleTranslationLanguage.sameLanguage(simplified, traditional))
		#expect(ArticleTranslationLanguage.sameLanguage(simplified, Locale.Language(identifier: "zh-Hans-CN")))
	}
}
