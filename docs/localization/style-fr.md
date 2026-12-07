# French (fr) style guide

Goal: Benek must read like a built-in macOS app localized by Apple's French team. When in doubt, search macOS's own wording: `python3 apple_find.py fr "<English>"`. Terms: `glossary.md` section 1 (mandatory) and the fr app-term list.

## Voice and address
- Address the user as **vous**, always (Apple does: « Vous pouvez quitter et rouvrir Réglages Système »). Never "tu", never "nous/on" for the app.
- Warm, plain, short. No marketing, no exclamation marks unless the English has one and it sounds natural ("Nice!" → « Parfait. » is fine without "!").
- Speak about the app as « Benek » or « l’app » (feminine: « l’app est ouverte »). Write "app", not "application", in running text.

## Capitalization (French sentence case everywhere)
- Only the first word and proper nouns get a capital, even in buttons, menu items, window and page titles: English "Open System Settings" → « Ouvrir Réglages Système », "Allow Notifications" → « Autoriser les notifications ».
- Benek’s own Settings window: « Réglages » in menus and paths (« Réglages › Outils »), « les réglages » in running text (« modifiable plus tard dans les réglages »), so it is not confused with Réglages Système.
- Apple app and settings names keep their capital: Réglages Système, Calendrier, Rappels, Notes, Musique, Finder, Confidentialité et sécurité, Ne pas déranger. App names take no article after verbs like Ouvrir: « Ouvrir Rappels », « Ouvrir Calendrier ».
- Feature names of macOS keep one capital: « mode Économie d’énergie », « Accès complet au disque ».
- All-caps labels (English "MODULES", "LIVE") stay all caps; accented capitals keep their accents (É, À).

## Punctuation and typography (exact characters)
- Apostrophe: always the curly **’** (U+2019): « l’écran », « d’énergie ». Never `'`.
- Quotes: **« … »** with a no-break space (U+00A0) inside each guillemet: « Toujours autoriser ».
- No-break space (U+00A0) before **: ; ? !** and before **»**, after **«**. Apple: « Paroles : %@ – %@ », « … a été publié ; il est possible… ». No space before `.` `,` `…` or `)`. Prefer a period or comma over `;` in short UI text.
- Number + unit or percent: no-break space: `%lld %%`, `%lld min`, `%lld h`, `%lld s`, `30 jours`.
- Ellipsis is the single character **…** (« Réglages… », « Chargement… »).
- Settings paths keep the app's separator: « Réglages › Outils › Outils IA »; macOS paths: « Réglages Système › Confidentialité et sécurité › Automatisation ».
- Keyboard: ⌘ ⌥ ⇧ ⌃ stay; when spelled out, Apple writes "Option + Maj".
- Spelling: Apple's modern forms: « évènement », « e-mail », « Wi-Fi », « Internet ».

## Phrasing by element type
- **Buttons / menu items**: infinitive verb, short. "Allow" → « Autoriser », "Don’t Allow" → « Ne pas autoriser », "Not Now" → « Plus tard », "Turn On %@" → « Activer %@ », "Show in Finder" → « Afficher dans le Finder ». "Undo" → « Annuler », "Done" (button) → « OK », "Try Again" → « Réessayer ».
- **Toggles**: infinitive or noun phrase, no final period: "Show in Menu Bar" → « Afficher dans la barre des menus », "Open at Login" → « Ouvrir avec la session ».
- **Tooltips**: infinitive for actions (« Réinitialiser », « Ouvrir le lien »); third person present when describing what a button does (« Ferme l’onglet %@ »).
- **Captions / explanations**: full sentences with vous, present tense: "When enabled, …" → « Lorsque cette option est activée, … ». Prefer active voice; turn English passives around when French reads better.
- **Permission explanations** (Info.plist, onboarding): state what the access is used for, no "please": Apple « Siri utilise votre position pour… », « Pour fonctionner, ce processus a besoin d’accéder à votre caméra. » Benek's pattern: « Benek utilise… pour… » or « Sert à… ». Short reasons in onboarding start with « Pour… » or « Sert à… ».
- **Errors**: "Couldn’t X" → « Impossible de X » (Apple: « Impossible d’envoyer le lien de vérification. »); "X failed" → « Échec de X ». Fix-it advice in the imperative with vous: « Réessayez plus tard. »
- **Empty states**: « Aucun/Aucune … » title ("No Events" → « Aucun évènement », "No Items" → « Aucun élément »), then one helpful sentence.
- **Statuses** (closed notch, chips): past participle or « En … », agreeing with the implied noun: « Connecté », « En charge », « Téléchargé », « En attente ». Ongoing work: « Mise à jour… », « Chargement… ».
- **Agent activity** ("Running tests", "Thinking"): short noun phrases, like an Apple progress status: « Exécution des tests », « Réflexion », « Modification du code ». Approval banners keep the agent as subject: « Veut modifier un fichier ».
- **Durations**: « 30 minutes », « 1 heure », « Pendant 2 heures »; compact: « 2 j 5 h », « 2 h 15 min », « 45 s ». "Until %@" → « Jusqu’à %@ ».

## Length habits
- French runs 15–30 % longer than English. In the closed notch, chips, tiles and tabs, pick the shortest correct word (« Alim. » is not acceptable; choose a different short word instead of truncating). Abbreviations only where Apple uses them (min, h, s, j).
- Drop articles in tight labels when Apple does (« Effacer l’historique » keeps it; tile labels like « Micro » don't need one).
- Onboarding headlines: one line; rephrase rather than squeeze.

## Avoid
- Calques: « Vous êtes tout prêt », « cliquer sur le bouton de… » when « cliquez sur… » suffices, « faire usage de », « en utilisant » chains, possessive overuse (« votre » on every noun).
- Marketing / filler: « découvrez », « plongez », « sans effort », « en toute fluidité », « n’hésitez pas », « veuillez noter ».
- "Veuillez" in normal instructions (Apple uses plain imperative: « Réessayez plus tard. »).
- English punctuation habits (no space before `:` `;` `?`, straight quotes, three dots).
- Anglicisms when Apple has a word: « Réglages » not « Paramètres », « app » not « appli », « trousseau » not « keychain », « presse-papiers » not « clipboard », « minuteur » not « timer ».
