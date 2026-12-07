# German (de) style guide

Goal: Benek must read like a built-in macOS app localized by Apple's German team. Terms: [glossary.md](glossary.md) section 1 (mandatory Apple terms) and the app-term list used for German. When in doubt, search macOS's own German with `apple_find.py de "<English>"`.

## Address and tone
- Informal **du**, lowercase (du, dein, dich), as macOS does since Big Sur: „Überprüfe deine Netzwerkverbindung und versuche es erneut.“ Never „Sie“.
- Calm, plain, friendly. No marketing („nahtlos“, „mühelos“, „entdecke“, „im Handumdrehen“), no „bitte beachte“, no „Ich“/„wir“. Exclamation marks only where the English has one and German would too (one per screen at most).
- Prefer active verbs and short main clauses over noun chains. Write what a German Mac user would say, not a calque of the English word order.

## Capitalization
- German has no Title Case. Buttons, menu items, window and tab titles follow normal German grammar: nouns capitalized, everything else lowercase: „Systemeinstellungen öffnen“, „Verlauf löschen“, „Später einrichten“.
- Status words and labels that start a line are capitalized: „Verbunden“, „Gesperrt“, „Ganztägig“.
- All-caps only where the English is all-caps by design (badges, eyebrows): „LIVE“, „MODULE“.

## Punctuation and typography
- Quotes: „…“ (low-high). Nested: ‚…‘. Use them for UI names inside sentences: Klicke auf „Erlauben“. Apple quotes app names that are ordinary words when used as the subject: „Notizen“, „Erinnerungen“.
- Ellipsis: no-break space + single „…“ character, exactly as macOS: „Einstellungen …“, „Laden …“, „Suchen …“ (U+00A0 before U+2026).
- Settings paths: quote each step, keep Benek's own separator: „Einstellungen“ › „Werkzeuge“. macOS paths: „Systemeinstellungen“ › „Datenschutz & Sicherheit“ › „Automation“.
- Numbers and units: no-break space between number and unit or percent sign: „80 %“, „15 Min.“, „2 Std.“, „30 Sek.“; compact token counts „1,2 Tsd.“, „Mio.“, „Mrd.“.
- Dash in running text: spaced en dash „ – “ (not the English em dash). Keep „ · “ separators as in English.
- Compounds with multi-word product names follow Apple: „Claude Code-Anmeldung“, „Game Center-Profil“. Otherwise write compounds closed or with a hyphen („KI-Tools“, „Coding-Agenten“); never leave them as two words („KI Tools“ is wrong).
- „Mac“ is not inflected: „dieses Mac“, „deines Mac“.

## How to phrase each element
- **Buttons / menu items**: object + infinitive at the end. „Link öffnen“, „Alle zurücksetzen“, „Bluetooth aktivieren“. Turn On / Turn Off = „Aktivieren“ / „Deaktivieren“ (or „%@ deaktivieren“). Standard words: Fortfahren (Continue in dialogs; use „Weiter“ for wizard Next), Zurück, Fertig, Abbrechen, Später, Überspringen, Erlauben / Nicht erlauben, Ablehnen (Deny), Widerrufen (Undo), Sichern (Save), Löschen, Entfernen, Einsetzen (Paste), Kopieren, Anpinnen / Loslösen.
- **Toggles**: infinitive phrase or plain noun phrase, no verb in imperative: „In Menüleiste anzeigen“, „Symbol in der Menüleiste“, „Bei der Anmeldung öffnen“.
- **Captions / descriptions under a control**: full sentences in present tense, 3rd person or du, with a period: „Die Notch ist direkt nach der Anmeldung da.“ Summaries without a period in English stay without one.
- **Tooltips**: action tooltips like menu items („Kamera ausschalten“); explanatory tooltips as a short 3rd-person sentence („Schließt den Tab „Meet““).
- **Instructions**: imperative du with -e where Apple uses it: „Klicke“, „Wähle“, „Öffne“, „Bewege den Zeiger …“.
- **Permission prompts (InfoPlist)**: one or two neutral sentences, passive allowed: „Wird verwendet, um …“, „… wird analysiert, damit …“. Example (macOS): „„Kurzbefehle“ benötigt Zugriff auf deine Kontakte, um Vorschläge während der Eingabe einblenden zu können.“
- **Errors**: say what failed, then what to do. Full: „Die Daten konnten nicht gelesen werden.“ Tight: „Verbindung fehlgeschlagen“, „Zugriff verweigert“, „Zu viele Anfragen“, „Serverfehler (%lld)“.
- **Empty states**: title „Keine …“ („Keine anstehenden Ereignisse“, „Keine Treffer“); caption as a short sentence that says what will appear.
- **Progress**: verb noun + „ …“: „Laden …“, „Suchen …“, „Aktualisieren …“, „Sichern …“. Finished state: participle („Gesichert“, „Ausgeworfen“).
- **Agent activity** (present participle in English): short verb-first phrase without subject: „Führt Tests aus“, „Bearbeitet Code“, „Denkt nach“.
- **Durations / time**: „Bis %@“, „Vor %@“, „In %@“, „Morgen %@“, „Ganztägig“, „Jetzt“.
- **Agent requests** (subject is the agent shown at the left): „Möchte einen Befehl ausführen“, „Stellt eine Frage“.
- **On-screen buttons in running text**: „Taste“ plus the quoted label, as macOS does: „mit der Taste „+““, „mit der Taste „Widerrufen““. Icon buttons: „Rastersymbol“, „Nadel“.
- **AI usage windows**: nouns ending in „-limit“: „5-Stunden-Limit“, „Wochenlimit“, „Tageslimit“; alerts „Claude · Wochenlimit: 82 % genutzt“.

## Length habits
- German runs 30–40 % longer than English. In closed-notch wings, pills, chips and tab names, pick the shortest natural word („Strom“, „Getrennt“, „Geladen“) and drop articles. Use only Apple's own abbreviations („Min.“, „Std.“, „Sek.“, „Tg.“, „Tsd.“, „Mio.“), never invent new ones. In the closed notch, „Tier“ may stand for „Haustier“ („Neues Tier“).
- Onboarding headlines: one line; rephrase rather than squeeze.

## Avoid
- „Sie“, „bitte“ in UI labels, „Benachrichtigung“ (macOS says „Mitteilung“), „Konto“ for sign-in accounts (macOS says „Account“), „speichern“ (macOS says „sichern“), „Programm“ (say „App“), „Maus“ for the pointer (say „Zeiger“), „Popup“, „klicken Sie“, English Title Case, English straight quotes, „...“ three dots.
