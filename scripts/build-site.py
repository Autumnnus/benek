#!/usr/bin/env python3
"""Generates the promo site: site/index.html (English) and site/tr/index.html (Turkish).

The design language is the same as the app's onboarding tour ("Scene"): a plain Mac look, real images
of the notch on a desktop strip, system lists. The images are the app's own output:
notch images come from Benek/Resources/OnboardingShots (produced by scripts/onboarding-shots.py),
pets come from the artwork in scripts/pet-art.

Usage: python3 scripts/build-site.py        (needs Pillow)
When text changes, only the TEXT dictionary below is edited; every text is written in both languages.
"""
from __future__ import annotations

import html
import importlib
import json
import re
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "Benek/Resources/OnboardingShots"
OUT = ROOT / "site"
REPO = "https://github.com/Autumnnus/benek"
SITE = "https://benek.autumnnus.dev/"            # where the site is served (Coolify on the personal VPS)
BREW = "brew install --cask autumnnus/benek/benek"

# Tabs in the open notch and live activities in the closed notch: (image name, text key)
TABS = [("tab-notifications", "notifications"), ("tab-clipboard", "clipboard"), ("tab-notes", "notes"),
        ("tab-shelf", "shelf"), ("tab-calendar", "calendar"), ("tab-timer", "timer"),
        ("tab-system", "system"), ("tab-ai", "ai")]
LIVE = [("media", "media"), ("volume", "volume"), ("battery", "battery"), ("bluetooth", "bluetooth"),
        ("call", "call"), ("download", "download"), ("screenshot", "screenshot")]
PETS = ["cat", "dog", "bunny", "penguin"]
OPEN = [("open-home", "home")] + TABS                      # tabs in the open notch, left to right
HERO_SEQUENCE = ["idle", "media", "idle", "battery", "idle", "bluetooth", "idle", "download",
                 "idle", "screenshot", "idle", "call", "idle", "volume"]
PET_ACTIONS = {"walk": 9, "dragged": 4, "fall": 1, "sit": 3}   # action: frames per second
PET_SPEED = {"cat": 46, "dog": 58, "bunny": 38, "penguin": 26}  # walking speed (pixels/second)
PET_SCALE = 4

TEXT = {
    "en": {
        "lang_name": "English", "other_lang": "Türkçe", "other_href": "tr/", "home_href": "./", "assets": "assets/",
        "title": "Benek: your Mac's notch, put to work",
        "description": "Benek turns the notch at the top of your Mac's screen into something useful: music, notifications, timers, your coding agents, and a small desktop pet. Free and open source.",
        "menu_github": "GitHub", "menu_install": "Install",
        "hero_title": "Your Mac's notch, put to work.",
        "h1": ("Your Mac's notch,", "put to work."),
        "open_h": ("Open it.", "Everything is there."),
        "live_h": ("It shows up", "when something happens."),
        "agents_h": ("Answer your coding agents", "from the notch."),
        "pet_h": ("And a pet", "that lives on your desktop."),
        "privacy_h": ("No account.", "No analytics."),
        "cta_h": ("Give your notch", "a job."),
        "cta_sub": "Free and open source. macOS 15 or later, Apple silicon and Intel.",
        "nav_download": "Download", "nav_features": "Features", "nav_privacy": "Privacy",
        "free_title": "Free software",
        "free_text": "Released under the GNU GPL v3.0. Read the code, change it, share it.",
        "hero_sub": "Music, notifications, timers, your coding agents, and a small pet, all in the notch at the top of your screen. No notch on your Mac? Benek draws one.",
        "download_button": "Download for Mac", "source": "Source code on GitHub",
        "hero_note": "Free and open source · macOS 15 or later · Apple silicon and Intel",
        "hero_alt": "The notch opened on the Home tab: the song that is playing with playback controls, next to the date and the weather.",
        "home": ("Home", "Now playing and your day"),
        "hint_hover": "Hover over the notch", "hint_touch": "Tap the notch",
        "hint_tabs": "click an icon to switch tabs", "hint_next": "tap again for the next tab",
        "notch_label": "Demo of the notch. Activate to open it.",
        "allow": "Allow", "deny": "Deny",
        "allowed": "Allowed. The agent carries on.", "denied": "Denied.",
        "pet_hint": "Pick one up and let go.",
        "open_title": "Open it, and everything is there",
        "open_sub": "Hover over the notch or click it. Each tab is one thing you would otherwise open an app for.",
        "notifications": ("Notifications", "History, quick reply, and one-click copy for codes"),
        "clipboard": ("Clipboard", "Everything you copied, searchable"),
        "notes": ("Notes", "Quick Note and your Reminders"),
        "shelf": ("Shelf", "Drop files, then AirDrop or convert them"),
        "calendar": ("Calendar", "Today's events at a glance"),
        "timer": ("Timer", "Timer, Pomodoro, and stopwatch"),
        "system": ("System", "Processor, memory, network, and per-app volume"),
        "ai": ("AI", "Usage limits and spending for your AI tools"),
        "live_title": "It shows up when something happens",
        "live_sub": "Live Activities appear in the closed notch, then get out of the way.",
        "media": ("Now playing", "Song, artwork, and a visualizer"),
        "volume": ("Volume and brightness", "Replaces the system indicator"),
        "battery": ("Battery", "Charging, low battery, and Low Power Mode"),
        "bluetooth": ("Bluetooth", "AirPods, keyboards, and other devices"),
        "call": ("Calls", "Mute or leave in Zoom, Meet, and others"),
        "download": ("Downloads", "Progress of browser downloads"),
        "screenshot": ("Screenshots", "The shot you just took, ready to drag"),
        "agents_title": "Answer your coding agents from the notch",
        "agents_sub": "When Claude Code or Codex wants to run a command or edit a file, Allow and Deny appear in the notch. You don't have to switch windows.",
        "agents_alt": "A card in the notch: Claude Code wants to run a command, with Deny and Allow buttons.",
        "agents_points": ["If you answer in the agent's own window, the card goes away by itself.",
                          "Nothing is connected until you turn it on, and you can disconnect at any time."],
        "pet_title": "And a pet that lives on your desktop",
        "pet_sub": "A pixel pet walks along the Dock and your windows, climbs, naps, and can be dragged around. Several are built in, and you can import your own or have an AI tool draw one.",
        "pet_alt": "Pixel pets from the app: a cat, a dog, a bunny, and a penguin.",
        "install_title": "Install",
        "install_sub": "Releases are signed with a Developer ID and notarized by Apple, so macOS opens them without a warning.",
        "brew_label": "With Homebrew", "copy": "Copy", "copied": "Copied",
        "dmg_label": "Or download the disk image", "dmg_text": "Open it and drag Benek to Applications.",
        "req": [("macOS", "15 or later"), ("Mac", "Apple silicon or Intel, with or without a notch"), ("Languages", "English, Turkish, German, French, Spanish, Japanese, Chinese")],
        "privacy_title": "No account, no analytics",
        "privacy_sub": "Benek goes online only for these. Nothing else leaves your Mac.",
        "privacy": [("Weather", "Your approximate location is sent to Open-Meteo."),
                    ("Artwork and lyrics", "The song's name is sent to iTunes and lrclib.net."),
                    ("AI usage limits", "Your own sign-ins are sent to their own providers to read your limits."),
                    ("Updates", "Once a day Benek checks GitHub for a new version and installs it with one click. You can turn this off.")],
        "footer": "Benek is free software under the GNU General Public License v3.0. It is not affiliated with Apple.",
        "footer_releases": "Releases", "footer_issue": "Report a problem",
    },
    "tr": {
        "lang_name": "Türkçe", "other_lang": "English", "other_href": "../", "home_href": "./", "assets": "../assets/",
        "title": "Benek: Mac'inin çentiği işe yarasın",
        "description": "Benek, Mac ekranının üstündeki çentiği işe yarar hâle getirir: müzik, bildirimler, zamanlayıcı, kodlama ajanların ve küçük bir masaüstü hayvanı. Ücretsiz ve açık kaynak.",
        "menu_github": "GitHub", "menu_install": "Kurulum",
        "hero_title": "Mac'inin çentiği işe yarasın.",
        "h1": ("Mac'inin çentiği", "işe yarasın."),
        "open_h": ("Aç.", "Her şey orada."),
        "live_h": ("Bir şey olduğunda", "kendiliğinden belirir."),
        "agents_h": ("Ajanlarına", "çentikten cevap ver."),
        "pet_h": ("Bir de masaüstünde yaşayan", "bir hayvan."),
        "privacy_h": ("Hesap yok.", "Takip yok."),
        "cta_h": ("Çentiğine", "bir iş ver."),
        "cta_sub": "Ücretsiz ve açık kaynak. macOS 15 veya üstü, Apple silicon ve Intel.",
        "nav_download": "İndir", "nav_features": "Özellikler", "nav_privacy": "Gizlilik",
        "free_title": "Özgür yazılım",
        "free_text": "GNU GPL v3.0 ile yayımlanır. Kodu oku, değiştir, paylaş.",
        "hero_sub": "Müzik, bildirimler, zamanlayıcı, kodlama ajanların ve küçük bir hayvan; hepsi ekranının üstündeki çentikte. Mac'inde çentik yoksa Benek kendisi çizer.",
        "download_button": "Mac için indir", "source": "GitHub'da kaynak kodu",
        "hero_note": "Ücretsiz ve açık kaynak · macOS 15 veya üstü · Apple silicon ve Intel",
        "hero_alt": "Ana sekmesi açık çentik: çalan şarkı ve oynatma düğmeleri, yanında tarih ve hava durumu.",
        "home": ("Ana sayfa", "Çalan müzik ve günün"),
        "hint_hover": "Çentiğin üzerine gel", "hint_touch": "Çentiğe dokun",
        "hint_tabs": "sekme değiştirmek için ikonlara tıkla", "hint_next": "sonraki sekme için yeniden dokun",
        "notch_label": "Çentiğin canlı örneği. Açmak için etkinleştir.",
        "allow": "İzin ver", "deny": "Reddet",
        "allowed": "İzin verildi. Ajan devam ediyor.", "denied": "Reddedildi.",
        "pet_hint": "Birini tut ve bırak.",
        "open_title": "Açınca her şey orada",
        "open_sub": "Çentiğin üzerine gel ya da tıkla. Her sekme, normalde bir uygulama açmanı gerektiren bir iş.",
        "notifications": ("Bildirimler", "Bildirim geçmişi, yanıtlama ve kod kopyalama"),
        "clipboard": ("Pano", "Kopyaladıklarının geçmişi, aranabilir"),
        "notes": ("Notlar", "Hızlı not ve anımsatıcılar"),
        "shelf": ("Raf", "Dosyaları bırak, AirDrop ile gönder ya da dönüştür"),
        "calendar": ("Takvim", "Günün etkinlikleri"),
        "timer": ("Zamanlayıcı", "Zamanlayıcı, Pomodoro ve kronometre"),
        "system": ("Sistem", "İşlemci, bellek, ağ ve uygulama sesleri"),
        "ai": ("Yapay Zekâ", "Yapay zekâ kotaları ve harcama"),
        "live_title": "Bir şey olduğunda kendiliğinden belirir",
        "live_sub": "Canlı Etkinlikler kapalı çentikte belirir, sonra çekilir.",
        "media": ("Çalan müzik", "Şarkı, kapak ve görselleştirici"),
        "volume": ("Ses ve parlaklık", "Sistem göstergesinin yerini alır"),
        "battery": ("Pil", "Şarj, düşük pil ve Düşük Güç Modu"),
        "bluetooth": ("Bluetooth", "AirPods, klavye ve diğer cihazlar"),
        "call": ("Görüşmeler", "Zoom, Meet ve diğerlerinde sessize al, ayrıl"),
        "download": ("İndirmeler", "Tarayıcı indirmelerinin ilerlemesi"),
        "screenshot": ("Ekran görüntüleri", "Az önce aldığın görüntü, sürüklemeye hazır"),
        "agents_title": "Ajanlarına çentikten cevap ver",
        "agents_sub": "Claude Code ya da Codex bir komut çalıştırmak veya dosya düzenlemek istediğinde İzin ver ve Reddet çentikte belirir. Pencere değiştirmen gerekmez.",
        "agents_alt": "Çentikte bir kart: Claude Code bir komut çalıştırmak istiyor; Reddet ve İzin ver düğmeleri.",
        "agents_points": ["Soruyu ajanın kendi penceresinde cevaplarsan kart kendiliğinden kalkar.",
                          "Sen açana kadar hiçbir şey bağlanmaz; bağlantıyı istediğin zaman kesebilirsin."],
        "pet_title": "Bir de masaüstünde yaşayan bir hayvan",
        "pet_sub": "Piksel bir hayvan Dock'un ve pencerelerinin üzerinde yürür, tırmanır, uyur; tutup sürükleyebilirsin. Birkaçı hazır gelir; kendi çizimini ekleyebilir ya da bir yapay zekâ aracına çizdirebilirsin.",
        "pet_alt": "Uygulamadaki piksel hayvanlar: kedi, köpek, tavşan ve penguen.",
        "install_title": "Kurulum",
        "install_sub": "Sürümler Developer ID ile imzalı ve Apple tarafından onaylıdır; macOS uyarı göstermeden açar.",
        "brew_label": "Homebrew ile", "copy": "Kopyala", "copied": "Kopyalandı",
        "dmg_label": "Ya da disk görüntüsünü indir", "dmg_text": "Aç ve Benek'i Uygulamalar klasörüne sürükle.",
        "req": [("macOS", "15 veya üstü"), ("Mac", "Apple silicon ya da Intel; çentikli ya da çentiksiz"), ("Diller", "İngilizce, Türkçe, Almanca, Fransızca, İspanyolca, Japonca, Çince")],
        "privacy_title": "Hesap yok, takip yok",
        "privacy_sub": "Benek yalnızca bunlar için internete çıkar. Başka hiçbir şey Mac'inden çıkmaz.",
        "privacy": [("Hava durumu", "Yaklaşık konumun Open-Meteo'ya gönderilir."),
                    ("Kapak ve şarkı sözü", "Şarkının adı iTunes ve lrclib.net'e gönderilir."),
                    ("Yapay zekâ kotaları", "Kotalarını okumak için kendi oturumların kendi sağlayıcılarına gönderilir."),
                    ("Güncellemeler", "Benek günde bir kez GitHub'da yeni sürüme bakar ve tek tıkla kurar. Bunu kapatabilirsin.")],
        "footer": "Benek, GNU Genel Kamu Lisansı v3.0 ile yayımlanan özgür bir yazılımdır. Apple ile bir bağı yoktur.",
        "footer_releases": "Sürümler", "footer_issue": "Sorun bildir",
    },
}

CSS = r"""
:root {
  --bg: #000; --tile: #161617; --tile-2: #1d1d1f; --text: #f5f5f7; --muted: #86868b; --soft: #a1a1a6;
  --hairline: rgba(255,255,255,.12); --accent: #f0573c; --accent-press: #d94a31;
  /* Screens' wallpaper: a flat transition from the icon's coral to plum (only inside the screen frames). */
  --wall: linear-gradient(158deg, #ffc49b 0%, #f7835a 24%, #f0573c 44%, #b23c63 70%, #4b2f73 100%);
  --mono: ui-monospace, "SF Mono", Menlo, monospace;
}
* { box-sizing: border-box; }
html { -webkit-text-size-adjust: 100%; scroll-behavior: smooth; }
body { margin: 0; background: var(--bg); color: var(--text);
  font: 17px/1.47 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", system-ui, sans-serif;
  -webkit-font-smoothing: antialiased; }
a { color: inherit; }
img { display: block; max-width: 100%; height: auto; }
.wrap { max-width: 1028px; margin: 0 auto; padding: 0 24px; }
:focus-visible { outline: 3px solid var(--accent); outline-offset: 3px; border-radius: 8px; }

/* Top bar */
.nav { position: fixed; inset: 0 0 auto 0; z-index: 20; height: 48px; background: rgba(22,22,23,.72);
  -webkit-backdrop-filter: saturate(1.8) blur(20px); backdrop-filter: saturate(1.8) blur(20px); border-bottom: 1px solid var(--hairline); }
.nav .wrap { height: 100%; display: flex; align-items: center; gap: 26px; font-size: 13px; }
.nav .brand { display: flex; align-items: center; gap: 9px; font-size: 17px; font-weight: 600; letter-spacing: -.01em; text-decoration: none; }
.nav .brand img { width: 24px; height: 24px; }
.nav .spacer { flex: 1; }
.nav a.link { color: var(--soft); text-decoration: none; }
.nav a.link:hover { color: var(--text); }

/* Buttons */
.button { display: inline-flex; align-items: center; justify-content: center; min-height: 46px; padding: 0 24px; border-radius: 999px;
  font: 600 17px/1 inherit; font-family: inherit; text-decoration: none; border: 0; cursor: pointer; background: var(--tile-2); color: var(--text);
  transition: background-color .15s ease, transform .15s ease; }
.button:hover { background: #2a2a2d; }
.button:active { transform: scale(.98); }
.button.primary { background: var(--accent); color: #fff; }
.button.primary:hover { background: var(--accent-press); }
.button.small { min-height: 30px; padding: 0 14px; font-size: 13px; }
.brew { display: inline-flex; align-items: center; gap: 10px; max-width: 100%; background: var(--tile); border-radius: 999px;
  padding: 6px 6px 6px 18px; color: var(--soft); }
.brew code { font: 13px/1.4 var(--mono); overflow-wrap: anywhere; text-align: left; }
.brew code::before { content: "$ "; color: var(--muted); }
.brew .button { min-height: 32px; padding: 0 14px; font-size: 13px; background: var(--tile-2); }

/* Headings: two-tone, tight spacing */
h1, h2 { margin: 0; font-weight: 600; text-wrap: balance; }
h1 { font-size: clamp(44px, 7.4vw, 88px); line-height: 1.04; letter-spacing: -.035em; }
h2 { font-size: clamp(34px, 5.2vw, 60px); line-height: 1.06; letter-spacing: -.03em; }
h1 span, h2 span { color: var(--muted); }
p.lead { font-size: clamp(19px, 2vw, 21px); line-height: 1.38; color: var(--soft); margin: 18px 0 0; max-width: 620px; text-wrap: pretty; }
.center { text-align: center; }
.center p.lead { margin-left: auto; margin-right: auto; }

/* Intro */
.hero { padding: 132px 0 0; text-align: center; }
.hero .icon { width: 84px; height: 84px; margin: 0 auto 26px; }
.hero p.lead { margin: 22px auto 0; max-width: 640px; }
.actions { display: flex; gap: 12px; justify-content: center; flex-wrap: wrap; margin-top: 34px; }
.hero .brew { margin-top: 18px; }
.note { margin: 18px 0 0; font-size: 14px; color: var(--muted); }

/* Screen: framed like a Mac display; wallpaper, menu bar and a notch hanging from the top inside. */
.stage { position: relative; overflow: hidden; background: var(--wall); border: 10px solid #0a0a0b; border-radius: 28px;
  box-shadow: 0 0 0 1px rgba(255,255,255,.16); }
.stage::before { content: ""; position: absolute; inset: 0 0 auto 0; height: 26px; background: rgba(255,255,255,.2); }
.stage .notch { position: relative; margin: 0 auto; }
.hero-stage { height: 452px; margin-top: 64px; }
.panel-stage.tall { height: 300px; }
.panel-stage.medium { height: 240px; }

/* Live notch: the clipping box changes size, and the real images inside cross-fade. */
.live { position: relative; z-index: 3; }
.live .clip { position: relative; margin: 0 auto; overflow: hidden; border-radius: 0 0 var(--r, 10px) var(--r, 10px);
  transition: width .46s cubic-bezier(.2,.9,.25,1), height .46s cubic-bezier(.2,.9,.25,1), border-radius .3s ease; cursor: pointer; }
.live .clip img { position: absolute; top: 0; left: 50%; transform: translateX(-50%); max-width: none; opacity: 0;
  transition: opacity .2s ease; user-select: none; -webkit-user-drag: none; }
.live .clip img.on { opacity: 1; }
.live .hits { position: absolute; top: 0; left: 50%; transform: translateX(-50%); }
.live .hits button { position: absolute; background: none; border: 0; padding: 0; cursor: pointer; border-radius: 8px; }
.live .hits button:hover { background: rgba(255,255,255,.08); }
.caption { position: absolute; left: 0; right: 0; margin: 0; padding: 0 16px; text-align: center; font-size: 14px; font-weight: 500;
  color: #fff; text-shadow: 0 1px 3px rgba(0,0,0,.28); pointer-events: none; }
.hero-stage .caption { top: 46px; transition: top .46s cubic-bezier(.2,.9,.25,1); }
.panel-stage.medium .caption { top: 148px; }

section { padding: 150px 0 0; scroll-margin-top: -70px; }
.head { margin-bottom: 44px; }

/* Tab picker: the hovered or selected tab is shown in the notch on screen. */
.chips { display: flex; flex-wrap: wrap; gap: 8px; justify-content: center; margin: 22px 0 0; padding: 0; list-style: none; }
.row { min-height: 38px; padding: 0 17px; border-radius: 999px; border: 0; background: var(--tile-2); color: var(--text);
  font: 500 15px/1 inherit; font-family: inherit; cursor: pointer; transition: background-color .15s ease, color .15s ease; }
.row:hover { background: #2a2a2d; }
.row[aria-pressed="true"] { background: var(--text); color: #000; }
.desc { margin: 18px auto 0; text-align: center; color: var(--soft); font-size: 17px; min-height: 1.5em; }

/* Tile grid: each tile holds the real notch image of that activity. */
.bento { display: grid; grid-template-columns: repeat(6, 1fr); gap: 14px; }
.tile { grid-column: span 2; background: var(--tile); border-radius: 24px; padding: 14px 14px 26px; overflow: hidden; }
.tile.wide { grid-column: span 3; }
.tile .strip { position: relative; height: 96px; border-radius: 14px; overflow: hidden; background: var(--wall); background-size: 220% 260%; }
.tile .strip::before { content: ""; position: absolute; inset: 0 0 auto 0; height: 13px; background: rgba(255,255,255,.2); }
.tile .strip img { position: relative; margin: 0 auto; max-width: calc(100% - 20px); clip-path: inset(0 34% 0 34% round 0 0 10px 10px);
  transition: clip-path .7s cubic-bezier(.2,.9,.25,1) .15s; }
.tile.in .strip img { clip-path: inset(0 0 0 0 round 0 0 10px 10px); }
.tile h3 { margin: 22px 12px 0; font-size: 21px; font-weight: 600; letter-spacing: -.012em; }
.tile p { margin: 6px 12px 0; font-size: 15px; line-height: 1.4; color: var(--muted); }
.tile.text { padding: 26px 26px 28px; }
.tile.text h3 { margin: 0; } .tile.text p { margin: 8px 0 0; }
.tile.text a { color: var(--text); }

/* Two columns */
.split { display: grid; grid-template-columns: 1fr 1.12fr; gap: 56px; align-items: center; }
.points { margin: 24px 0 0; padding: 0; list-style: none; color: var(--muted); font-size: 15px; }
.points li { padding-left: 18px; position: relative; margin-top: 8px; }
.points li::before { content: ""; position: absolute; left: 2px; top: .62em; width: 6px; height: 6px; border-radius: 50%; background: var(--accent); }

/* Pets: walk along the bottom edge of the screen; can be picked up and dropped. */
.pet-stage { height: 260px; touch-action: pan-y; }
.pet-stage::before { display: none; }
.pet-stage .caption { top: 20px; }
.pet { position: absolute; bottom: 0; left: 0; image-rendering: pixelated; background-repeat: no-repeat;
  background-size: auto 100%; cursor: grab; touch-action: none; will-change: transform; z-index: 2;
  animation: pet-step var(--cycle, .6s) steps(var(--frames, 1)) infinite; }
.pet.held { cursor: grabbing; }
@keyframes pet-step { to { background-position: calc(var(--w) * var(--frames) * -1) 0; } }

/* Closing */
.cta { padding: 170px 0 150px; text-align: center; }
.cta .icon { width: 96px; height: 96px; margin: 0 auto 30px; }
.cta .lead { margin: 18px auto 0; }
.cta .brew { margin-top: 18px; }
footer { border-top: 1px solid var(--hairline); padding: 22px 0 40px; color: var(--muted); font-size: 12px; }
footer .wrap { display: flex; gap: 20px; flex-wrap: wrap; align-items: baseline; }
footer .grow { flex: 1 1 320px; }
footer a { color: var(--soft); text-decoration: none; } footer a:hover { color: var(--text); }

/* Reveal on scroll */
[data-reveal] { opacity: 0; transform: translateY(22px); transition: opacity .7s ease, transform .7s cubic-bezier(.2,.8,.2,1); }
[data-reveal].in { opacity: 1; transform: none; }
html.no-js [data-reveal] { opacity: 1; transform: none; }
html.no-js .tile .strip img { clip-path: none; }

@media (prefers-reduced-motion: reduce) {
  html { scroll-behavior: auto; }
  .pet { animation: none; }
  .live .clip, .live .clip img, [data-reveal], .tile .strip img, .hero-stage .caption { transition: none; }
  [data-reveal] { opacity: 1; transform: none; }
}
@media (max-width: 820px) {
  .wrap { padding: 0 16px; }
  .hide-small { display: none; }
  .hero-stage { margin-top: 40px; }
  .hero { padding-top: 104px; }
  .hero .icon { width: 72px; height: 72px; }
  section { padding-top: 104px; }
  .stage { border-width: 6px; border-radius: 20px; }
  .hero-stage { height: calc((100vw - 68px) * .2525 + 128px); }
  .panel-stage.tall { height: calc((100vw - 68px) * .2525 + 52px); }
  .panel-stage.medium { height: calc((100vw - 68px) * .236 + 86px); }
  .panel-stage.medium .caption { top: calc((100vw - 68px) * .236 + 26px); }
  .bento { grid-template-columns: 1fr; }
  .tile, .tile.wide { grid-column: auto; }
  .split { grid-template-columns: 1fr; gap: 36px; }
  .pet-stage { height: 220px; }
  .cta { padding: 120px 0 104px; }
  .head { margin-bottom: 32px; }
}
"""

JS = r"""
(function () {
  var D = JSON.parse(document.getElementById('site-data').textContent);
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var touch = window.matchMedia('(hover: none)').matches;
  function url(name) { return D.base + 'shots/' + name + '_' + D.lang + '.png'; }
  function watch(stage, cb) {
    if (!('IntersectionObserver' in window)) { cb(true); return; }
    new IntersectionObserver(function (entries) { cb(entries[0].isIntersecting); }, { threshold: 0.2 }).observe(stage);
  }

  // Live notch: while the clipping box moves to the new image's size, two real images cross-fade.
  // Clickable areas (tab icons, Allow / Deny) are placed using percentages measured from the images.
  function Live(stage) {
    var root = stage.querySelector('.live'), fallback = root.querySelector('img');
    var clip = document.createElement('div'); clip.className = 'clip';
    var front = new Image(), back = new Image(), hits = document.createElement('div');
    hits.className = 'hits'; front.alt = ''; back.alt = '';
    clip.appendChild(front); clip.appendChild(back); clip.appendChild(hits);
    var current = null, onHit = null;
    function scale(name) { return Math.min(1, (stage.clientWidth - 24) / D.shots[name][0]); }
    function fit(img, name) {
      var k = scale(name), w = D.shots[name][0] * k, h = D.shots[name][1] * k;
      img.style.width = w + 'px'; img.style.height = h + 'px';
      return [w, h, k];
    }
    function show(name) {
      if (!D.shots[name]) return;
      var size;
      if (name !== current) {
        back.src = url(name); back.alt = D.labels[name] || '';
        size = fit(back, name);
        back.classList.add('on'); front.classList.remove('on'); front.alt = '';
        var swap = front; front = back; back = swap;
        current = name;
      } else size = fit(front, name);
      clip.style.width = size[0] + 'px'; clip.style.height = size[1] + 'px';
      clip.style.setProperty('--r', (D.shots[name][1] < 44 ? 10 : Math.round(22 * size[2])) + 'px');
      hits.style.width = size[0] + 'px'; hits.style.height = size[1] + 'px';
      hits.textContent = '';
      (D.hits[name] || []).forEach(function (box) {
        var button = document.createElement('button');
        button.type = 'button'; button.setAttribute('aria-label', box.label);
        button.style.left = box.x + '%'; button.style.top = box.y + '%';
        button.style.width = box.w + '%'; button.style.height = box.h + '%';
        button.addEventListener('click', function (event) { event.stopPropagation(); if (onHit) onHit(box.id); });
        hits.appendChild(button);
      });
    }
    if (fallback) root.removeChild(fallback);
    root.appendChild(clip);
    window.addEventListener('resize', function () { if (current) show(current); });
    return { clip: clip, show: show, current: function () { return current; }, onHit: function (f) { onHit = f; },
             height: function () { return parseFloat(clip.style.height) || 0; } };
  }

  // Top of the page: activities appear in turn in the closed notch; hovering opens it, and the icons switch tabs.
  (function () {
    var stage = document.getElementById('hero-stage');
    if (!stage) return;
    var live = Live(stage), caption = document.getElementById('hero-caption');
    var index = 0, timer = null, closeTimer = null, open = false, onScreen = true, lastTab = D.tabOrder[0], hinted = false;
    function closedCaption(name) { return name === 'idle' ? (touch ? D.t.hint_touch : D.t.hint_hover) : D.labels[name]; }
    function say(text) { caption.textContent = text; caption.style.top = (live.height() + 16) + 'px'; }
    window.addEventListener('resize', function () { caption.style.top = (live.height() + 16) + 'px'; });
    function step() {
      clearTimeout(timer);
      if (open || !onScreen) return;
      var name = D.heroSequence[index % D.heroSequence.length]; index++;
      live.show(name); say(closedCaption(name));
      timer = setTimeout(step, name === 'idle' ? 1500 : 2600);
    }
    function openTab(name) {
      open = true; clearTimeout(timer); clearTimeout(closeTimer); lastTab = name;
      live.show(name);
      say(D.labels[name] + (hinted ? '' : ' · ' + (touch ? D.t.hint_next : D.t.hint_tabs)));
      live.clip.setAttribute('aria-expanded', 'true');
    }
    function close() {
      if (!open) return;
      open = false; hinted = true; clearTimeout(closeTimer);
      live.clip.setAttribute('aria-expanded', 'false');
      live.show('idle'); say(closedCaption('idle'));
      if (!reduce) timer = setTimeout(step, 1400);
    }
    live.onHit(function (id) { hinted = true; openTab(id); });
    live.clip.tabIndex = 0;
    live.clip.setAttribute('role', 'button');
    live.clip.setAttribute('aria-label', D.t.notch_label);
    live.clip.setAttribute('aria-expanded', 'false');
    if (!touch) {
      live.clip.addEventListener('mouseenter', function () { clearTimeout(closeTimer); if (!open) openTab(lastTab); });
      live.clip.addEventListener('mouseleave', function () { clearTimeout(closeTimer); closeTimer = setTimeout(close, 500); });
    }
    live.clip.addEventListener('click', function () {
      if (!open) { openTab(lastTab); return; }
      if (touch) openTab(D.tabOrder[(D.tabOrder.indexOf(lastTab) + 1) % D.tabOrder.length]);
    });
    live.clip.addEventListener('keydown', function (event) {
      if (event.target !== live.clip) return;
      if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); if (open) close(); else openTab(lastTab); }
      if (event.key === 'Escape') close();
    });
    document.addEventListener('click', function (event) { if (touch && open && !live.clip.contains(event.target)) close(); });
    if (reduce) { openTab(lastTab); hinted = true; say(D.labels[lastTab]); }
    else { live.show('idle'); say(closedCaption('idle')); }
    watch(stage, function (visible) { onScreen = visible; if (visible && !open && !reduce) step(); else clearTimeout(timer); });
    window.addEventListener('load', function () {
      D.heroSequence.concat(D.tabOrder).forEach(function (name) { var image = new Image(); image.src = url(name); });
    });
  })();

  // Listed sections: hovering a row shows that feature in the notch on the scene.
  // With data-live="auto", rows are shown in turn on their own as long as nothing is touched.
  document.querySelectorAll('section[data-live]').forEach(function (section) {
    var stage = section.querySelector('.stage'), live = Live(stage);
    var rows = [].slice.call(section.querySelectorAll('.row[data-shot]'));
    var auto = section.dataset.live === 'auto' && !reduce, timer = null, index = 0, busy = false, onScreen = false;
    var desc = section.querySelector('.desc');
    function select(row) {
      rows.forEach(function (r) { r.setAttribute('aria-pressed', r === row ? 'true' : 'false'); });
      if (row) {
        live.show(row.dataset.shot);
        if (desc && row.dataset.desc) desc.textContent = row.dataset.desc;
      }
    }
    function tick() {
      clearTimeout(timer);
      if (!auto || busy || !onScreen) return;
      select(rows[index % rows.length]); index++;
      timer = setTimeout(tick, 2400);
    }
    rows.forEach(function (row, n) {
      function pick() { busy = true; clearTimeout(timer); select(row); }
      row.addEventListener('mouseenter', pick);
      row.addEventListener('focus', pick);
      row.addEventListener('click', pick);
      row.addEventListener('mouseleave', function () { busy = false; index = n + 1; clearTimeout(timer); timer = setTimeout(tick, 2400); });
    });
    live.onHit(function (id) {
      var row = rows.filter(function (r) { return r.dataset.shot === id; })[0];
      busy = true; clearTimeout(timer);
      if (row) select(row); else { select(null); live.show(id); }
    });
    select(rows[0]); index = 1;
    watch(stage, function (visible) { onScreen = visible; if (visible) { clearTimeout(timer); timer = setTimeout(tick, 2400); } else clearTimeout(timer); });
  });

  // Agent approval: the Allow / Deny buttons on the card work; the card closes and comes back shortly after.
  (function () {
    var stage = document.getElementById('agent-stage');
    if (!stage) return;
    var live = Live(stage), caption = stage.querySelector('.caption'), timer = null;
    live.show('approval');
    live.onHit(function (id) {
      clearTimeout(timer);
      live.show('idle'); caption.textContent = id === 'allow' ? D.t.allowed : D.t.denied;
      timer = setTimeout(function () { caption.textContent = ''; live.show('approval'); }, 2600);
    });
  })();

  // Pets: walk along the bottom edge of the strip; can be picked up, fall when dropped and keep walking.
  document.querySelectorAll('[data-pets]').forEach(function (stage) {
    var pets = [].slice.call(stage.querySelectorAll('.pet')).map(function (el, n) {
      return { el: el, name: el.dataset.name, w: +el.dataset.w, h: +el.dataset.h, speed: +el.dataset.speed,
               x: 0, y: 0, vy: 0, dir: n % 2 ? -1 : 1, mode: 'walk' };
    });
    function act(p, name) {
      var a = D.pets[p.name][name];
      p.el.style.backgroundImage = 'url(' + D.base + 'pet-' + p.name + '-' + name + '.png)';
      p.el.style.setProperty('--frames', a.frames);
      p.el.style.setProperty('--cycle', (a.frames / a.fps).toFixed(2) + 's');
    }
    function place(p) { p.el.style.transform = 'translate(' + p.x.toFixed(1) + 'px,' + (-p.y).toFixed(1) + 'px) scaleX(' + p.dir + ')'; }
    var width = stage.clientWidth;
    pets.forEach(function (p, n) { p.x = (n + 0.5) * width / pets.length - p.w / 2; act(p, reduce ? 'sit' : 'walk'); place(p); });
    var last = 0, running = false;
    function frame(time) {
      if (!running) return;
      var dt = Math.min(0.05, (time - last) / 1000 || 0); last = time; width = stage.clientWidth;
      pets.forEach(function (p) {
        if (p.mode === 'walk' && !reduce) {
          p.x += p.dir * p.speed * dt;
          if (p.dir > 0 && p.x > width + 10) p.x = -p.w - 10;
          if (p.dir < 0 && p.x < -p.w - 10) p.x = width + 10;
        } else if (p.mode === 'fall') {
          p.vy += 1900 * dt; p.y -= p.vy * dt;
          if (p.y <= 0) { p.y = 0; p.vy = 0; p.mode = 'walk'; act(p, reduce ? 'sit' : 'walk'); }
        }
        place(p);
      });
      requestAnimationFrame(frame);
    }
    watch(stage, function (visible) {
      if (visible && !running) { running = true; last = performance.now(); requestAnimationFrame(frame); }
      else if (!visible) running = false;
    });
    pets.forEach(function (p) {
      var dx = 0, dy = 0;
      p.el.addEventListener('pointerdown', function (event) {
        event.preventDefault();
        try { p.el.setPointerCapture(event.pointerId); } catch (error) {}
        var box = stage.getBoundingClientRect();
        dx = event.clientX - box.left - p.x; dy = (box.bottom - event.clientY) - p.y;
        p.mode = 'drag'; p.vy = 0; p.el.classList.add('held'); act(p, 'dragged');
      });
      p.el.addEventListener('pointermove', function (event) {
        if (p.mode !== 'drag') return;
        var box = stage.getBoundingClientRect();
        p.x = Math.max(0, Math.min(box.width - p.w, event.clientX - box.left - dx));
        p.y = Math.max(0, Math.min(box.height - p.h, (box.bottom - event.clientY) - dy));
      });
      function drop() {
        if (p.mode !== 'drag') return;
        p.el.classList.remove('held');
        p.mode = p.y > 0 ? 'fall' : 'walk'; act(p, p.y > 0 ? 'fall' : (reduce ? 'sit' : 'walk'));
      }
      p.el.addEventListener('pointerup', drop);
      p.el.addEventListener('pointercancel', drop);
    });
  });

  // Reveal on scroll: a section that comes into view fades in once.
  var reveals = [].slice.call(document.querySelectorAll('[data-reveal]'));
  if (reduce || !('IntersectionObserver' in window)) reveals.forEach(function (el) { el.classList.add('in'); });
  else {
    var revealer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) { if (entry.isIntersecting) { entry.target.classList.add('in'); revealer.unobserve(entry.target); } });
    }, { threshold: 0.15, rootMargin: '0px 0px -6% 0px' });
    reveals.forEach(function (el) { revealer.observe(el); });
  }

  [].slice.call(document.querySelectorAll('.copy')).forEach(function (copy) {
    copy.addEventListener('click', function () {
      var done = function () { copy.textContent = copy.dataset.done; setTimeout(function () { copy.textContent = copy.dataset.label; }, 1600); };
      if (navigator.clipboard) navigator.clipboard.writeText(copy.dataset.text).then(done, function () {});
    });
  });
})();
"""


def esc(text: str) -> str:
    return html.escape(text, quote=True)


def shot_sizes(lang: str) -> dict[str, tuple[int, int]]:
    """Images are drawn at 2x; they are shown at half size on the page."""
    sizes = {}
    for path in SHOTS.glob(f"onbshot-*_{lang}.png"):
        name = path.name[len("onbshot-"):-len(f"_{lang}.png")]
        with Image.open(path) as image:
            sizes[name] = (round(image.width / 2), round(image.height / 2))
    return sizes


def tab_boxes(lang: str, t: dict) -> dict[str, list[dict]]:
    """Measures where the tab icons are in the open-notch images (for the clickable areas).

    Finds the clusters of bright columns in the tab bar; the first nine clusters from the left are the tabs, in order.
    If the count does not match, the build stops: the notch's look has changed and the measurement must be reviewed.
    """
    hits = {}
    for shot, _ in OPEN:
        with Image.open(SHOTS / f"onbshot-{shot}_{lang}.png") as source:
            image = source.convert("RGBA")
        width, height = image.size
        pixels = image.load()
        lit = [any(pixels[x, y][3] > 200 and max(pixels[x, y][:3]) > 36 for y in range(12, 46)) for x in range(width)]
        runs, start = [], None
        for x, on in enumerate(lit + [False]):
            if on and start is None:
                start = x
            if not on and start is not None:
                if runs and start - runs[-1][1] <= 16:
                    runs[-1][1] = x - 1
                else:
                    runs.append([start, x - 1])
                start = None
        runs = [run for run in runs if run[1] - run[0] >= 10]
        if len(runs) < len(OPEN) + 1 or runs[len(OPEN)][0] - runs[len(OPEN) - 1][1] < 150:
            sys.exit(f"{shot}_{lang}: tab icons not found ({len(runs)} clusters). The notch's look may have changed.")
        hits[shot] = [{"id": target, "label": t[key][0],
                       "x": round((run[0] - 10) / width * 100, 2), "w": round((run[1] - run[0] + 20) / width * 100, 2),
                       "y": 0, "h": round(60 / height * 100, 2)}
                      for (target, key), run in zip(OPEN, runs)]
    return hits


def approval_boxes(lang: str, t: dict) -> list[dict]:
    """Finds the green (Allow) and red (Deny) buttons on the approval card by their colors."""
    with Image.open(SHOTS / f"onbshot-approval_{lang}.png") as source:
        image = source.convert("RGBA")
    width, height = image.size
    pixels = image.load()
    def box(match, ident, label):
        points = [(x, y) for x in range(width) for y in range(height) if pixels[x, y][3] > 200 and match(*pixels[x, y][:3])]
        if len(points) < 800:
            sys.exit(f"approval_{lang}: {ident} button not found. The card's look may have changed.")
        xs, ys = [q[0] for q in points], [q[1] for q in points]
        return {"id": ident, "label": label,
                "x": round((min(xs) - 4) / width * 100, 2), "w": round((max(xs) - min(xs) + 8) / width * 100, 2),
                "y": round((min(ys) - 4) / height * 100, 2), "h": round((max(ys) - min(ys) + 8) / height * 100, 2)}
    return [box(lambda r, g, b: r > 95 and g < 60 and b < 60, "deny", t["deny"]),
            box(lambda r, g, b: g > 140 and r < 110 and b < 130, "allow", t["allow"])]


def export_pets(target: Path) -> dict[str, dict]:
    """Writes the built-in pets' frames as transparent strips (1 pixel = 1 artwork pixel)."""
    sys.path.insert(0, str(ROOT / "scripts/pet-art"))
    info = {}
    for name in PETS:
        module = importlib.import_module(name)
        palette = module.P
        width = max(len(line) for action in PET_ACTIONS for frame in module.A[action] for line in frame)
        height = max(len(frame) for action in PET_ACTIONS for frame in module.A[action])
        info[name] = {"w": width, "h": height}
        for action, fps in PET_ACTIONS.items():
            frames = module.A[action]
            strip = Image.new("RGBA", (width * len(frames), height), (0, 0, 0, 0))
            for index, frame in enumerate(frames):
                offset = height - len(frame)
                for y, line in enumerate(frame):
                    for x, char in enumerate(line):
                        if char in palette:
                            strip.putpixel((index * width + x, y + offset), tuple(int(v * 255) for v in palette[char]) + (255,))
            strip.save(target / f"pet-{name}-{action}.png")
            info[name][action] = {"frames": len(frames), "fps": fps}
    return info


def site_data(lang: str, t: dict, sizes: dict, pets: dict) -> str:
    """Data read by the script on the page: image sizes, clickable areas, labels."""
    labels = {"idle": "", "approval": t["agents_alt"]}
    labels.update({shot: t[key][0] for shot, key in OPEN + LIVE})
    hits = tab_boxes(lang, t)
    hits["approval"] = approval_boxes(lang, t)
    data = {
        "lang": lang, "base": t["assets"], "shots": sizes, "labels": labels, "hits": hits,
        "tabOrder": [shot for shot, _ in OPEN], "heroSequence": HERO_SEQUENCE,
        "pets": {name: {action: pets[name][action] for action in PET_ACTIONS} for name in pets},
        "t": {key: t[key] for key in ("hint_hover", "hint_touch", "hint_tabs", "hint_next", "notch_label", "allowed", "denied")},
    }
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


def chips(items, t) -> str:
    out = []
    for index, (shot, key) in enumerate(items):
        title, summary = t[key]
        out.append(f'<li><button type="button" class="row" aria-pressed="{"true" if index == 0 else "false"}" '
                   f'data-shot="{shot}" data-desc="{esc(summary)}">{esc(title)}</button></li>')
    return "".join(out)


def two_tone(pair) -> str:
    return f'{esc(pair[0])} <span>{esc(pair[1])}</span>'


def pet_divs(pets: dict, names, assets: str) -> str:
    return "".join(
        f'<div class="pet" data-name="{name}" data-w="{pets[name]["w"] * PET_SCALE}" data-h="{pets[name]["h"] * PET_SCALE}" '
        f'data-speed="{PET_SPEED[name]}" style="width:{pets[name]["w"] * PET_SCALE}px;height:{pets[name]["h"] * PET_SCALE}px;'
        f'--w:{pets[name]["w"] * PET_SCALE}px;background-image:url({assets}pet-{name}-walk.png)"></div>'
        for name in names)


def page(lang: str, pets: dict) -> str:
    t = TEXT[lang]
    a = t["assets"]
    sizes = shot_sizes(lang)
    hw, hh = sizes["open-home"]
    tw, th = sizes[TABS[0][0]]
    aw, ah = sizes["approval"]
    alt_lang = "tr" if lang == "en" else "en"
    canonical = SITE + ("" if lang == "en" else "tr/")
    alternate = SITE + ("tr/" if lang == "en" else "")
    wide = {"media", "volume", "download", "screenshot"}
    tiles = "".join(
        f'<div class="tile{" wide" if shot in wide else ""}" data-reveal>'
        f'<div class="strip"><img src="{a}shots/{shot}_{lang}.png" width="{sizes[shot][0]}" height="{sizes[shot][1]}" alt="" loading="lazy"></div>'
        f'<h3>{esc(t[key][0])}</h3><p>{esc(t[key][1])}</p></div>'
        for shot, key in LIVE)
    privacy = "".join(f'<div class="tile wide text" data-reveal><h3>{esc(k)}</h3><p>{esc(v)}</p></div>' for k, v in t["privacy"])
    brew = (f'<span class="brew"><code>{esc(BREW)}</code><button type="button" class="button copy" data-text="{esc(BREW)}" '
            f'data-label="{esc(t["copy"])}" data-done="{esc(t["copied"])}">{esc(t["copy"])}</button></span>')
    buttons = (f'<a class="button primary" href="{REPO}/releases/latest">{esc(t["download_button"])}</a>'
               f'<a class="button" href="{REPO}">{esc(t["source"])}</a>')
    return f"""<!doctype html>
<html lang="{lang}" class="no-js">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(t["title"])}</title>
<meta name="description" content="{esc(t["description"])}">
<meta name="color-scheme" content="dark">
<meta name="theme-color" content="#000000">
<meta property="og:title" content="{esc(t["title"])}">
<meta property="og:description" content="{esc(t["description"])}">
<meta property="og:image" content="{SITE}assets/og.png">
<meta property="og:url" content="{canonical}">
<meta property="og:type" content="website">
<link rel="icon" type="image/png" href="{a}icon-64.png">
<link rel="alternate" hreflang="{lang}" href="{canonical}">
<link rel="alternate" hreflang="{alt_lang}" href="{alternate}">
<link rel="canonical" href="{canonical}">
<script>document.documentElement.classList.remove('no-js')</script>
<style>{CSS}</style>
</head>
<body>
<nav class="nav" aria-label="Benek"><div class="wrap">
  <a class="brand" href="{esc(t["home_href"])}"><img src="{a}icon-64.png" width="24" height="24" alt="">Benek</a>
  <span class="spacer"></span>
  <a class="link hide-small" href="#features">{esc(t["nav_features"])}</a>
  <a class="link hide-small" href="#privacy">{esc(t["nav_privacy"])}</a>
  <a class="link hide-small" href="{REPO}">GitHub</a>
  <a class="link" href="{esc(t["other_href"])}" lang="{alt_lang}" hreflang="{alt_lang}">{esc(t["other_lang"])}</a>
  <a class="button primary small" href="{REPO}/releases/latest">{esc(t["nav_download"])}</a>
</div></nav>

<main>
<header class="hero"><div class="wrap">
  <img class="icon" src="{a}icon-256.png" width="84" height="84" alt="">
  <h1>{two_tone(t["h1"])}</h1>
  <p class="lead">{esc(t["hero_sub"])}</p>
  <div class="actions">{buttons}</div>
  <div class="hide-small">{brew}</div>
  <p class="note">{esc(t["hero_note"])}</p>
  <div class="stage hero-stage" id="hero-stage" data-pets>
    <div class="live"><img class="notch" src="{a}shots/open-home_{lang}.png" width="{hw}" height="{hh}" alt="{esc(t["hero_alt"])}"></div>
    <p class="caption" id="hero-caption" aria-live="polite"></p>
    {pet_divs(pets, ["cat"], a)}
  </div>
</div></header>

<section id="features" data-live="rows"><div class="wrap">
  <div class="head center" data-reveal><h2>{two_tone(t["open_h"])}</h2><p class="lead">{esc(t["open_sub"])}</p></div>
  <div class="stage panel-stage tall" data-reveal>
    <div class="live"><img class="notch" src="{a}shots/{TABS[0][0]}_{lang}.png" width="{tw}" height="{th}" alt="{esc(t[TABS[0][1]][0])}: {esc(t[TABS[0][1]][1])}"></div>
  </div>
  <ul class="chips">{chips(TABS, t)}</ul>
  <p class="desc" aria-live="polite">{esc(t[TABS[0][1]][1])}</p>
</div></section>

<section><div class="wrap">
  <div class="head" data-reveal><h2>{two_tone(t["live_h"])}</h2><p class="lead">{esc(t["live_sub"])}</p></div>
  <div class="bento">{tiles}</div>
</div></section>

<section><div class="wrap split">
  <div data-reveal>
    <h2>{two_tone(t["agents_h"])}</h2>
    <p class="lead">{esc(t["agents_sub"])}</p>
    <ul class="points">{"".join(f"<li>{esc(point)}</li>" for point in t["agents_points"])}</ul>
  </div>
  <div class="stage panel-stage medium" id="agent-stage" data-reveal>
    <div class="live"><img class="notch" src="{a}shots/approval_{lang}.png" width="{aw}" height="{ah}" alt="{esc(t["agents_alt"])}" loading="lazy"></div>
    <p class="caption" aria-live="polite"></p>
  </div>
</div></section>

<section><div class="wrap">
  <div class="head center" data-reveal><h2>{two_tone(t["pet_h"])}</h2><p class="lead">{esc(t["pet_sub"])}</p></div>
  <div class="stage pet-stage" id="pet-stage" data-pets data-reveal role="img" aria-label="{esc(t["pet_alt"])}">
    <p class="caption">{esc(t["pet_hint"])}</p>
    {pet_divs(pets, PETS, a)}
  </div>
</div></section>

<section id="privacy"><div class="wrap">
  <div class="head" data-reveal><h2>{two_tone(t["privacy_h"])}</h2><p class="lead">{esc(t["privacy_sub"])}</p></div>
  <div class="bento">{privacy}
    <div class="tile text" style="grid-column:1/-1" data-reveal><h3>{esc(t["free_title"])}</h3><p>{esc(t["free_text"])} <a href="{REPO}">{esc(t["source"])}</a></p></div>
  </div>
</div></section>

<section class="cta" id="install"><div class="wrap" data-reveal>
  <img class="icon" src="{a}icon-256.png" width="96" height="96" alt="">
  <h2>{two_tone(t["cta_h"])}</h2>
  <p class="lead">{esc(t["cta_sub"])}</p>
  <div class="actions">{buttons}</div>
  <div>{brew}</div>
  <p class="note">{esc(t["install_sub"])}</p>
</div></section>
</main>

<footer><div class="wrap">
  <span class="grow">{esc(t["footer"])}</span>
  <a href="{REPO}">GitHub</a>
  <a href="{REPO}/releases">{esc(t["footer_releases"])}</a>
  <a href="{REPO}/issues/new">{esc(t["footer_issue"])}</a>
  <a href="{esc(t["other_href"])}" lang="{alt_lang}" hreflang="{alt_lang}">{esc(t["other_lang"])}</a>
</div></footer>
<script type="application/json" id="site-data">{site_data(lang, t, sizes, pets)}</script>
<script>{JS}</script>
</body>
</html>
"""


def main() -> None:
    # Is every text present in both languages?
    missing = set(TEXT["en"]) ^ set(TEXT["tr"])
    if missing:
        sys.exit(f"Texts missing in one of the languages: {sorted(missing)}")
    if OUT.exists():
        shutil.rmtree(OUT)
    assets = OUT / "assets"
    (assets / "shots").mkdir(parents=True)
    (OUT / "tr").mkdir()
    needed = {"open-home", "approval", "idle"} | {name for name, _ in TABS + LIVE}
    for lang in TEXT:
        for name in needed:
            shutil.copy(SHOTS / f"onbshot-{name}_{lang}.png", assets / "shots" / f"{name}_{lang}.png")
    with Image.open(ROOT / "docs/benek-icon.png") as icon:
        icon.resize((64, 64), Image.LANCZOS).save(assets / "icon-64.png")
        icon.resize((256, 256), Image.LANCZOS).save(assets / "icon-256.png")
    shutil.copy(ROOT / "docs/readme-hero.png", assets / "og.png")
    pets = export_pets(assets)
    (OUT / "index.html").write_text(page("en", pets), encoding="utf-8")
    (OUT / "tr" / "index.html").write_text(page("tr", pets), encoding="utf-8")
    # Make GitHub Pages serve the files as they are (no Jekyll processing).
    (OUT / ".nojekyll").write_text("")
    size = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"site/ ready: {sum(1 for f in OUT.rglob('*') if f.is_file())} files, {size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
