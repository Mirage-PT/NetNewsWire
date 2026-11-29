//
//  TranslationLanguageSettingsView.swift
//  NetNewsWire-iOS
//
//  Created by Cursor on 11/29/26.
//

import SwiftUI

struct TranslationLanguageSettingsView: View {

	@State private var languages: [Locale.Language] = []
	@State private var selectedID = AppDefaults.translationTargetLanguageID

	var body: some View {
		List {
			languageButton(title: String(localized: "System Language", comment: "Translation target follows the system language"), identifier: "")
			if languages.isEmpty {
				Text("Languages appear on a device that supports translation.", comment: "Shown when the system has no translation languages to list")
					.foregroundStyle(.secondary)
			} else {
				Section {
					ForEach(languages, id: \.minimalIdentifier) { language in
						languageButton(title: ArticleTranslationLanguages.displayName(for: language), identifier: language.minimalIdentifier)
					}
				}
			}
		}
		.navigationTitle(String(localized: "Language", comment: "Translation target language"))
		.task {
			languages = await ArticleTranslationLanguages.supported()
		}
	}

	private func languageButton(title: String, identifier: String) -> some View {
		Button {
			AppDefaults.translationTargetLanguageID = identifier
			selectedID = identifier
		} label: {
			HStack {
				Text(title)
					.foregroundStyle(.primary)
				Spacer()
				if selectedID == identifier {
					Image(systemName: "checkmark")
						.foregroundStyle(Color(uiColor: Assets.Colors.primaryAccent))
				}
			}
		}
	}
}
