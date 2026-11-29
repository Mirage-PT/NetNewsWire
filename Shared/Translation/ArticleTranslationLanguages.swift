//
//  ArticleTranslationLanguages.swift
//  NetNewsWire
//
//  Created by Cursor on 11/29/26.
//

import Foundation
import Translation

enum ArticleTranslationLanguages {

	static func supported() async -> [Locale.Language] {
		let languages = await LanguageAvailability().supportedLanguages
		return languages.sorted { displayName(for: $0).localizedStandardCompare(displayName(for: $1)) == .orderedAscending }
	}

	static func displayName(for language: Locale.Language) -> String {
		let identifier = language.minimalIdentifier
		if let name = Locale.current.localizedString(forIdentifier: identifier), !name.isEmpty {
			return name
		}
		return identifier
	}

	static var currentTargetName: String {
		if AppDefaults.translationTargetLanguageID.isEmpty {
			return String(localized: "System Language", comment: "Translation target follows the system language")
		}
		return displayName(for: AppDefaults.translationTargetLanguage)
	}
}
