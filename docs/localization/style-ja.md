# Japanese (ja) style guide

Goal: read like a built-in macOS app localized by Apple Japan. Fixed terms: `glossary.md` §1 (Apple, mandatory) and the ja app-term list (`glossary-ja`). Look up phrasing with `scripts/apple-terms.py` / `apple_find.py ja`.

## Politeness
- Full sentences (captions, explanations, tooltips that are sentences, permission prompts, errors, empty-state captions): です/ます. Neutral and calm, never 〜でございます, never casual だ/である.
- Buttons, menu items, toggles, tab and section names, step names: noun or dictionary form, no ます. Apple: Open System Settings → システム設定を開く, Show in Finder → Finderに表示, Turn On → オンにする.
- Requests: 〜してください. Apple: “Please try again later” → あとでやり直してください。 Never two ください in one sentence.
- Status lines in the notch: short noun forms (接続済み, ダウンロード中, 共有中) or 〜しました.

## Punctuation and spacing (exact characters)
- Sentence end 。 and comma 、 (full width). No 。 on buttons, labels, toggles, titles, or one-line notch text unless the English sentence is a full sentence in a caption.
- Question mark and exclamation mark: half-width `?` `!` as Apple does (“%@”を削除しますか?). Avoid ! entirely unless it is unavoidable.
- Names of apps, windows, settings, buttons and menu items quoted inside a sentence: curly double quotes “ ” (Apple: “システム設定”を開き、“アクセシビリティ”＞“リーダーと読み上げ”と選択). Use 「 」 only for spoken words or example requests the user types (「歌詞をノッチに表示して」).
- Menu/settings paths: “設定”＞“ツール”＞“AIツール” (full-width ＞, each item quoted). Apple names whose Japanese is an ordinary word get quotes even in buttons and tooltips: “カレンダー”を開く, “メモ”に保存 (so メモ reads as the app). Latin names stay bare: Finderに表示, ChatGPTを開く.
- Parentheses: full width （ ） around Japanese text and numbers: 不明なエラー（%ld）, %@（任意）.
- Colon: half-width `:` + one space, as Apple does (例: , 前回: ). Ellipsis: single “…”. Slash between alternatives: “ / ” with spaces, or ・ for short noun pairs (消音・退出).
- No space between Japanese and Latin words or numbers: Claude Codeにサインイン, 5時間, Macのマイク. Keep the space inside Latin names (Claude Code).
- Numbers and units: half-width digits, unit directly after: 15秒, 30分, 2時間, 7日間, 80%. Counters: 1枚, 2本指, 1回.
- No em dash “—”. Split into two sentences with 。 or use （ ）: “Connected — applies to new sessions” → 接続済み（新しいセッションから有効）.

## Element types
- Buttons/menu items: verb dictionary form or noun. Apple: Not Now → 今はしない, Try Again → やり直す, Don’t Allow → 許可しない, Always Allow → 常に許可, Cancel → キャンセル, Paste → ペースト.
- Toggles: describe the thing, noun phrase or 〜を表示: Show Battery Percentage → バッテリー残量を表示, Open at Login → ログイン時に開く.
- Captions/explanations: one or two short です/ます sentences. Lead with the purpose: 〜するために使用します。
- Permission prompts (InfoPlist): state what is used and why, passive です/ます, e.g. 位置情報は、現在地の天気を表示するためだけに使用されます。 Apple: “Siriは…ために位置情報を使用します。”
- Errors: 〜できませんでした (Couldn’t Connect → 接続できませんでした), 〜できません for ongoing states, then a fix with 〜してください.
- Empty states: title 〜はありません / 〜なし (No Items → 項目がありません, 今後の予定なし); caption explains in です/ます.
- Progress: 〜中… (読み込み中…, 保存中…). Agent activity lines: 〜中 (テストを実行中, 考え中).
- Headlines (onboarding): short noun phrase or 〜しましょう; one line. Apple: Welcome to %@ → ようこそ%@へ.

## Length
- Japanese characters are about 1.8× the width of Latin ones. A “~10 characters” slot holds about 5 Japanese characters.
- Closed notch, pills, chips, tiles: 2–6 characters. Prefer kanji compounds over katakana: 電池 not バッテリー in the notch wing, 共有中, 消音中, 未接続, 許可済み.
- Drop the subject and possessives (あなたの, その) — context already says who. Drop 「〜することができます」 → 〜できます.

## Katakana
- Follow Apple’s long-vowel rule: ポインタ, イコライザ, ビジュアライザ, インジケータ, サーバ, プロバイダ, ブラウザ (no final ー). But: ウインドウ, メニューバー, プレーヤー, アイコン as Apple writes them.
- Use kanji where Apple does: 消音 (Mute), 取り出す (Eject), 繰り返し (Repeat), 予定 (calendar event), 実行済みにする (complete a reminder).

## Avoid (machine-translation tells)
- あなた/あなたの (only when truly needed for contrast), 〜することができます, 〜してくれます, ご〜ください stacked keigo, 私たち.
- Literal English order (“〜のための”, “〜するために使われるもの”), English punctuation (", ", "!", "—"), unnatural katakana (ヘルプフル, クイックリー).
- Marketing words: シームレス, 革命的, ぜひ, さあ, 手軽に楽しめる. Exclamation marks on success messages.
- Mixing terms: one word per concept, from the glossary (e.g. always ピン留め, never 固定 for pin).
