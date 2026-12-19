# Word catalogs

One flat UTF-8 JSON object per language, `cp-<tag>.json` (for example `cp-zh-Hant-HK.json`):
each key is an exact English string passed to `tr(...)` in `Sources`, each value its
translation. English needs no file; a missing or empty entry shows the English.

Messages with values keep the English placeholders `{0}`, `{1}` (they may move). A translation
whose placeholders differ from the English is not used.

The tags are those in `L10n.tags` (Sources/Localization.swift) and `CFBundleLocalizations` in
Info.plist. The permission prompts are in `Resources/<tag>.lproj/InfoPlist.strings`.
