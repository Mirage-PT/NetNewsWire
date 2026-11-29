//
//  ArticleTranslationDOM.swift
//  NetNewsWire
//
//  Created by Cursor on 11/29/26.
//

import Foundation
import WebKit

/// Calls the article-page helpers in main.js. Translations are written with textContent on the JavaScript side.
@MainActor enum ArticleTranslationDOM {

	struct InsertPayload: Encodable {
		var layout: String
		var items: [ArticleTranslationInsertItem]
		var title: String?
		var stackHeading: String
	}

	static func collect(in webView: WKWebView) async -> ArticleTranslationCollected? {
		let result: Any?
		do {
			result = try await webView.evaluateJavaScript("nnwCollectTranslatableBlocks()")
		} catch {
			return nil
		}

		guard let dictionary = result as? [String: Any] else {
			return nil
		}

		let title = dictionary["title"] as? String ?? ""
		let rawBlocks = dictionary["blocks"] as? [[String: Any]] ?? []
		let blocks = rawBlocks.compactMap { raw -> ArticleTranslationBlock? in
			guard let id = raw["id"] as? String, let text = raw["text"] as? String else {
				return nil
			}
			return ArticleTranslationBlock(id: id, text: text)
		}
		return ArticleTranslationCollected(title: title, blocks: blocks)
	}

	static func insert(_ payload: InsertPayload, in webView: WKWebView) async {
		guard let data = try? JSONEncoder().encode(payload), let json = String(data: data, encoding: .utf8) else {
			return
		}
		_ = try? await webView.evaluateJavaScript("nnwInsertTranslations(\(json))")
	}

	static func clear(in webView: WKWebView) async {
		_ = try? await webView.evaluateJavaScript("nnwClearTranslations()")
	}

	static func showStatus(_ message: String, in webView: WKWebView) async {
		guard let data = try? JSONEncoder().encode(message), let json = String(data: data, encoding: .utf8) else {
			return
		}
		_ = try? await webView.evaluateJavaScript("nnwShowTranslationStatus(\(json))")
	}
}
