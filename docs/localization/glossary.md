# Glossary

This glossary is the **single source of truth** when translating. If a term is listed here, the same translation is used on every screen and in every sentence.
When a new term comes up, it is added here first, then translated.

- **Apple terms**: taken from macOS's own translations, never invented. Source: `scripts/apple-terms.py "<English term>"` (scans the translation tables of the Mac's system apps). Values were taken from macOS 27.
- **App terms**: decided once. English is the source text; the other languages are translated from English and from Turkish (for context).

## 1. Apple terms

| English (macOS) | Turkish (tr) | German (de) | French (fr) | Spanish (es) | Japanese (ja) | Simplified Chinese (zh-Hans) |
|---|---|---|---|---|---|---|
| System Settings | Sistem Ayarları | Systemeinstellungen | Réglages Système | Ajustes del Sistema | システム設定 | 系统设置 |
| Privacy & Security | Gizlilik ve Güvenlik | Datenschutz & Sicherheit | Confidentialité et sécurité | Privacidad y seguridad | プライバシーとセキュリティ | 隐私与安全 |
| Screen & System Audio Recording | Ekran ve Sistem Sesi Kaydı | Aufnahme von Bildschirm & Systemaudio | Enregistrement de l’écran et des sons du système | Grabación de pantalla y del audio del sistema | 画面収録とシステムオーディオ録音 | 录屏与系统录音 |
| Screen Recording | Ekran Kaydı | Bildschirmaufnahme | Enregistrement de l’écran | Grabación de pantalla | 画面収録 | 录屏 |
| Accessibility | Erişilebilirlik | Bedienungshilfen | Accessibilité | Accesibilidad | アクセシビリティ | 无障碍 |
| Input Monitoring | Giriş İzleme | Eingabeüberwachung | Surveillance de l’entrée | Monitorización de los dispositivos de entrada | 入力監視 | 输入监控 |
| Automation | Otomasyon | Automation | Automatisation | Automatización | オートメーション | 自动化 |
| Full Disk Access | Tam Disk Erişimi | Festplattenvollzugriff | Accès complet au disque | Acceso total al disco | フルディスクアクセス | 完全磁盘访问权限 |
| Location Services | Konum Servisleri | Ortungsdienste | Service de localisation | Localización | 位置情報サービス | 定位服务 |
| Login Items | Oturum Açma Öğeleri | Anmeldeobjekte | Ouverture | Ítems de inicio | ログイン項目 | 登录项 |
| Menu Bar / menu bar | Menü Çubuğu / menü çubuğu | Menüleiste | Barre des menus | Barra de menús | メニューバー | 菜单栏 |
| Dock | Dock | Dock | Dock | Dock | Dock | 程序坞 |
| Desktop | Masaüstü | Schreibtisch | Bureau | Escritorio | デスクトップ | 桌面 |
| Notification Center | Bildirim Merkezi | Mitteilungszentrale | Centre de notifications | Centro de notificaciones | 通知センター | 通知中心 |
| Control Center | Denetim Merkezi | Kontrollzentrum | Centre de contrôle | Centro de control | コントロールセンター | 控制中心 |
| Focus | Odak | Fokus | Concentration | Concentración | 集中モード | 专注模式 |
| Do Not Disturb | Rahatsız Etme | Nicht stören | Ne pas déranger | No molestar | おやすみモード | 勿扰模式 |
| Live Activities | Canlı Etkinlikler | Live-Aktivitäten | Activités en direct | Actividades en directo | ライブアクティビティ | 实时活动 |
| Lock Screen (the screen) | Kilitli Ekran | Sperrbildschirm | Écran verrouillé | Pantalla de bloqueo | ロック画面 | 锁屏 |
| Clipboard | Pano | Zwischenablage | Presse-papiers | Portapapeles | クリップボード | 剪贴板 |
| Calendar | Takvim | Kalender | Calendrier | Calendario | カレンダー | 日历 |
| Reminders | Anımsatıcılar | Erinnerungen | Rappels | Recordatorios | リマインダー | 提醒事项 |
| Notes | Notlar | Notizen | Notes | Notas | メモ | 备忘录 |
| Camera | Kamera | Kamera | Caméra | Cámara | カメラ | 摄像头 (the Mac's camera; this is how the macOS privacy list names it) |
| Bluetooth | Bluetooth | Bluetooth | Bluetooth | Bluetooth | Bluetooth | 蓝牙 |
| Now Playing | Şu An Çalınan | Jetzt läuft | À l’écoute | En reproducción | 再生中 | 播放中 |
| Stopwatch | Kronometre | Stoppuhr | Chronomètre | Cronómetro | ストップウォッチ | 秒表 |
| Timer | Sayaç | Timer | Minuteur | Temporizador | タイマー | 计时器 |

> Note: The app's Turkish currently differs from Apple's in some places (e.g. "Zamanlayıcı" ↔ Apple "Sayaç", "Kilit ekranı" ↔ Apple "Kilitli Ekran"). The Turkish strings were not touched during the infrastructure step; these differences will be decided separately in the Turkish review.

## 2. App terms

The equivalents in the other languages were chosen once per language (rationale and style rules: `style-<language>.md`). If one needs to change, it is changed in all strings together.

| Turkish (tr) | English (en) | German (de) | French (fr) | Spanish (es) | Japanese (ja) | Simplified Chinese (zh-Hans) | Meaning |
|---|---|---|---|---|---|---|---|
| çentik | notch | Notch (die) | encoche | muesca | ノッチ | 刘海 | The area at the top of the screen where the app lives (the camera notch on a Mac with a notch, the top center of the screen on a Mac without one). This is the main term in the UI. |
| yüzen ada | floating island | Schwebende Insel | îlot flottant | isla flotante | フローティング | 悬浮岛 | The notch style that appears as a floating pill, detached from the screen edge. |
| hap | pill | Kapsel | capsule | cápsula | カプセル | 胶囊 | Name of an appearance style. |
| modül | module | Modul (pl. Module) | module | módulo | モジュール | 模块 | A group of features that can be switched on and off (Notifications, Clipboard, Shelf…). |
| sekme | tab | Tab (der, pl. Tabs) | onglet | pestaña | タブ | 标签页 | One of the pages in the open notch. |
| ana sayfa | Home | Start | Accueil | Inicio | ホーム | 主页 | The first tab of the open notch (music and calendar). |
| raf | Shelf | Dateiablage | Étagère | Estante | シェルフ | 中转站 | A temporary area where you drag and drop files. |
| pano (geçmişi) | Clipboard (history) | Zwischenablage / Zwischenablageverlauf | Presse-papiers / historique du presse-papiers | Portapapeles / historial del portapapeles | クリップボード（履歴）／クリップボード履歴 | 剪贴板（历史记录） | History of what was copied. |
| hızlı not | Quick Note | Schnellnotiz | Note rapide | Nota rápida | クイックメモ | 速记 | A short note typed from the notch. |
| evcil hayvan | pet | Haustier | animal | mascota | ペット | 宠物 | The small animal that roams the screen. |
| hayvan paketi | pet pack | Haustierpaket | pack d’animal (pl. packs d’animaux) | paquete de mascotas | ペットパック | 宠物包 | An animal folder added by the user. |
| Ekranı görme | Screen Vision | Bildschirmsicht | Vision de l’écran | Visión de pantalla | 画面認識 | 屏幕视觉 | The feature that lets the pet look at lines on the screen and perch on them. |
| tanıtım | tour / welcome tour | Einführung | visite guidée | recorrido / recorrido de bienvenida | ツアー／ようこそツアー | 导览 / 欢迎导览 | The step-by-step setup on first launch. |
| rehber | guide | Anleitung | guide | guía | ガイド | 指南 | Step-by-step help. |
| ajan | agent | Agent (pl. Agenten); Coding-Agenten | agent (agent de codage) | agente | エージェント | 智能体 | AI coding agents such as Claude Code and Codex. |
| ajan onayı | approval request | Anfrage (Berechtigungsanfrage) | demande d’autorisation | solicitud de aprobación | 承認リクエスト | 批准请求 | The moment an agent asks for permission. |
| görüşme / toplantı | call / meeting | Anruf / Meeting | appel / réunion | llamada / reunión | 通話／ミーティング | 通话 / 会议 | Zoom, Meet, and Teams calls. |
| Yapay Zekâ | AI | KI | IA | IA | AI | AI | Module name. |
| kota | usage limit | Nutzungslimit; window names: 5-Stunden-Limit, Wochenlimit, Tageslimit, %lld-Stunden-Limit | limite d’utilisation | límite de uso | 使用量の上限（短く: 上限） | 用量限额 | The usage limit of AI services. |
| harcama | spending | Ausgaben | dépenses | gasto | コスト | 费用 | AI cost. |
| zamanlayıcı | timer | Timer | minuteur | temporizador | タイマー | 计时器 | (The app's module name is "Timer".) |
| ayna | Mirror | Spiegel | Miroir | Espejo | ミラー | 镜子 | The mirror feature that uses the camera. |
| şarkı sözleri | lyrics | Liedtext | paroles | letra | 歌詞 | 歌词 |  |
| görselleştirici | visualizer | Visualizer | visualiseur | visualizador | ビジュアライザ | 可视化效果 | Bars that react to the music. |
| doğrulama kodu | verification code | Bestätigungscode | code de validation | código de verificación | 確認コード | 验证码 | One-time codes captured from notifications. |
| sabitle | pin | anpinnen / Anpinnen, unpin = Loslösen, pinned = Angepinnt | épingler / détacher | fijar | ピン留め（する／を解除） | 置顶（项目）/ 固定（刘海保持打开） | Keeping the open notch open, or pinning an item. |
| üzerine gelince aç | open on hover | beim Überfahren öffnen (Zeilenlabel: „Beim Überfahren“) | ouvrir au survol | abrir al pasar el puntero | ポインタを重ねると開く | 悬停时展开 |  |
| hareket (hayvanın) | animation | Animation | animation | animación | 動き | 动画（动作） | Pet movements such as walking and sleeping. |
| kare | frame | Einzelbild | image | fotograma | フレーム | 帧 | Animation frame. |
| çizim | drawing | Zeichnung | dessin | dibujo | イラスト | 图片 | The image file the user provides when adding a pet. |
| fare | pointer | Zeiger | pointeur | puntero | ポインタ | 指针 | The cursor on screen (Apple: "pointer"). |
| sağ tıkla | right-click | Rechtsklick (noun); „klicke mit der rechten Maustaste“ in sentences | clic droit / cliquer avec le bouton droit | clic derecho / hacer clic derecho | 右クリック | 右键点按 |  |
| üst çubuk | top bar | obere Leiste | barre supérieure | barra superior | 上部バー | 顶栏 | The row of buttons above the open notch. |
| ızgara düğmesi | grid button | Rastersymbol | bouton Grille | botón de cuadrícula | グリッドボタン | 网格按钮 | The button that switches modules on and off. |
| anahtar zinciri | keychain | Schlüsselbund | trousseau | llavero | キーチェーン | 钥匙串 | Lowercase, following Apple's spelling. |
| İzin ver / Verildi | Allow / Allowed | Erlauben / Erlaubt | Autoriser / Autorisé | Permitir / Permitido | 許可／許可済み | 允许 / 已允许 | The permission button and its state. |
| Ayarlar sayfaları: Genel, Modüller, Görünüm, Canlı Etkinlikler, Medya, Ses ve Parlaklık, Araçlar, Evcil Hayvan, İzinler, Hakkında | General, Modules, Appearance, Live Activities, Media, Sound & Brightness, Tools, Pet, Permissions, About | Allgemein, Module, Erscheinungsbild, Live-Aktivitäten, Medien, Ton & Helligkeit, Werkzeuge, Haustier, Berechtigungen, Info | Général, Modules, Apparence, Activités en direct, Multimédia, Son et luminosité, Outils, Animal, Autorisations, À propos | General, Módulos, Aspecto, Actividades en directo, Multimedia, Sonido y brillo, Herramientas, Mascota, Permisos, Acerca de | 一般, モジュール, 外観, ライブアクティビティ, メディア, サウンドと明るさ, ツール, ペット, アクセス権, 情報 | 通用, 模块, 外观, 实时活动, 媒体, 声音与亮度, 工具, 宠物, 权限, 关于 |  |

## 3. Style

### English (source language)
- Talk like macOS: short, warm, clear. Address the user as "you"; do not use "we". Contractions (you’re, don’t) are fine.
- Capitalization: buttons, menu items, window and page titles, and tab names use **Title Case** ("Open System Settings"). Toggle labels, descriptions, and captions use **Sentence case** ("Show icon in menu bar").
- Typographic quotes and apostrophe: “ ” ’. Ellipsis: the single character "…".
- Avoid AI-sounding patterns: "seamlessly", "effortlessly", "Unlock", "Elevate", "Dive into", needless exclamation marks, "Please note that…".

### Turkish
- Today's strings are kept: informal "sen" address, short and natural sentences.

### German, French, Spanish, Japanese, Chinese
Each language's style rules are in its own file, derived from Apple's macOS text in that language: [style-de.md](style-de.md), [style-fr.md](style-fr.md), [style-es.md](style-es.md), [style-ja.md](style-ja.md), [style-zh-Hans.md](style-zh-Hans.md).
