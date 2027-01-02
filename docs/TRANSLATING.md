# Translating the menus

TapGloss's own text is written in English in the code and translated into the
languages that `scripts/check-translations --languages` lists. All translations
are in three files in [Resources](../OnscreenTranslator/Resources), which Xcode
opens as tables:

| File | What's in it |
| --- | --- |
| `Localizable.xcstrings` | Everything in the app, the share screen and the Shortcuts action |
| `AppShortcuts.xcstrings` | The phrases for Siri |
| `InfoPlist.xcstrings` | The reasons iOS shows when it asks for access to Photos |

## Add or change text

1. Write the English text in the code. Views such as `Text("…")` and
   `Button("…")` translate it by themselves. Anywhere else, write
   `String(localized: "…")`.
2. In `Localizable.xcstrings`, add the English text with every translation, and
   delete the old entry if you changed a text. Inserted values are `%@` for text
   and `%lld` for whole numbers. Use `%1$@` and `%2$@` if their order changes.
3. Run `scripts/check-translations`. It works on any computer and names every
   text that is missing. The build runs it too, with Xcode's own list, and fails
   if anything would show up in English.

Write whole sentences, never pieces that the code puts together, because the
order of words differs. Put a language's name into a sentence with
`AppleLanguage.nameInSentence`.

## Write good translations

- Translate what a button does, not the English word.
- Use Apple's words for Apple's things, such as Settings, Shortcuts, Action
  Button, Back Tap and the names of actions in Shortcuts. People have to find
  them on their iPhone.
- Use the same word for the same thing everywhere. "Translate from" in an error
  message has to match the heading in Settings.
- Be as formal as Apple is: German "du", French "vous", Spanish "tú".
- Keep the title of a screen under about 20 letters. iOS cuts off longer ones.
- To see whether everything fits, start **Run workflow** on the
  [screenshots](https://github.com/laz-/tapgloss/actions/workflows/screenshots.yml)
  page. It photographs every screen in every language.

## Add a language

Translate every entry of the three files into it. Once one entry has the
language, `scripts/check-translations` lists the rest.
