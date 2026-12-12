<p align="center"><img src="docs/benek-icon.png" width="128" alt="Benek ikonu"></p>

# Benek

Benek, Mac ekranının üstündeki çentiği işe yarar hale getirir: müzik, bildirimler, zamanlayıcılar, kodlama ajanların ve masaüstünde yaşayan küçük bir evcil hayvan. Çentiği olmayan Mac'lerde kendi çentiğini ya da yüzen bir ada çizer.

<p align="center"><img src="docs/readme-hero.png" width="840" alt="Ana sekmede açılmış çentik: çalan şarkı, tarih ve hava durumu"></p>

English: [README.md](README.md)

## Neler yapar

**Açık çentikte**

- **Ana sayfa**: çalan şarkı, sözleri ve görselleştiricisiyle; yanında günün etkinlikleri.
- **Bildirimler**: geçmiş, hızlı yanıt ve doğrulama kodlarını tek tıkla kopyalama.
- **Pano**: kopyaladıklarının geçmişi.
- **Notlar**: hızlı not ve Anımsatıcılar.
- **Raf**: dosyaları bırak, sonra AirDrop ile gönder ya da dönüştür.
- **Takvim** ve **Zamanlayıcı** (zamanlayıcı, Pomodoro, kronometre).
- **Sistem**: işlemci, bellek, ağ, disk, uygulama başına ses ve ekran parlaklığı.
- **Yapay Zekâ**: Claude, Codex, Gemini ve diğerleri için kota ve harcama.

**Kapalı çentikte (Canlı Etkinlikler)**

Çalan müzik, ses ve parlaklık, pil, Bluetooth cihazları, görüşmeler (Zoom, Meet, Teams, Slack, FaceTime), indirmeler, ekran görüntüleri, Odak ve yaklaşan etkinlikler. Müzik ve bilgiler kilit ekranında da görünür.

**Kodlama ajanları**

Claude Code, Codex ya da OpenCode bir komut çalıştırmak veya dosya düzenlemek için izin istediğinde İzin ver ve Reddet çentikte belirir. Ajan çalışırken çentikte görünür; arka plandaki ajanlar dahil iş tamamen bitince tek bir "Bitti" gelir.

Benek ayrıca Claude Code, Codex, OpenCode, Antigravity ve MCP destekleyen diğer uygulamalar için bir MCP sunucusudur. Bağlı ajanlar çentikte ilerleme çubuğu ve kısa notlar gösterebilir, sana oradan çoktan seçmeli soru sorabilir, ürettikleri dosyaları Raf'a koyabilir, zamanlayıcı kurabilir, müziği yönetebilir, Mac'i neyin yavaşlattığına bakabilir, Benek'in ayarlarını değiştirebilir ya da sana bir evcil hayvan tasarlayabilir. Takvimini, pano geçmişini ve bildirimlerini okumak ayrı bir izin ister. Ayarlar › Yapay Zekâ Ajanları bölümünden kurabilirsin.

**Evcil hayvan**

Dock'un ve pencerelerin üstünde dolaşan, tırmanan, uyuyan ve sürükleyip taşıyabildiğin bir piksel hayvan. Yedi tanesi hazır gelir; kendininkini içe aktarabilir ya da bir yapay zekâ aracına çizdirebilirsin.

## Kurulum

**Homebrew**

```bash
brew install --cask autumnnus/benek/benek
```

**Doğrudan indirme**

[Sürümler sayfasından](https://github.com/Autumnnus/benek/releases/latest) en son `Benek-<sürüm>.dmg` dosyasını indir, aç ve Benek'i Uygulamalar klasörüne sürükle.

Sürümler Developer ID ile imzalı ve Apple tarafından onaylıdır; macOS uyarı göstermeden açar. İlk açılışta modülleri ve izinleri anlatan bir karşılama turu başlar.

Benek kendini günceller. Günde bir kez yeni sürüme bakar ve onu arka planda indirir; hazır olunca çentikte bir **Güncelle** düğmesi çıkar, tek tıkla kurar ve Benek'i yeniden başlatır (Benek'ten önce çıkarsan güncelleme çıkarken kurulur). Güncellemeler kurulmadan önce imzaları doğrulanır. Bu 1.0.2 sürümünden itibaren geçerli; daha eski kopyalar bir kez elle güncellenir (`brew upgrade --cask benek` ya da yeni disk görüntüsü).

## Gereksinimler

- macOS 15 veya üstü (macOS 27 üzerinde geliştirildi ve denendi)
- Apple silicon ya da Intel (ikisi için tek bir Universal uygulama)

Intel Mac'lerde harici monitörler, monitörün kendi parlaklık ayarı (DDC) yerine yazılımla karartılır.

Benek çentikli ve çentiksiz Mac'lerde çalışır. Dilleri: İngilizce, Türkçe, Almanca, Fransızca, İspanyolca, Japonca ve Basitleştirilmiş Çince. Son beşi yeni ve henüz ana dili o dil olan biri tarafından okunmadı; tuhaf bir ifade görürsen [docs/localization/review-needed.md](docs/localization/review-needed.md) dosyasına bak ve bir issue aç.

## Kaynaktan derleme

Xcode (proje Xcode 27 ile derleniyor) ve [XcodeGen](https://github.com/yonaskolb/XcodeGen) gerekir.

```bash
brew install xcodegen
./scripts/run.sh
```

`run.sh` projeyi üretir, Release sürümünü derler, imzalar, `/Applications` klasörüne kopyalar ve açar. Developer ID sertifikası yoksa uygulama sertifikasız (ad-hoc) imzalanır ve macOS izinleri her derlemeden sonra yeniden sorar.

## İzinler

macOS her birini ayrı sorar; yalnızca açtığın özellikler için gerekir.

| İzin | Ne için |
|---|---|
| Erişilebilirlik | Ses ve parlaklık göstergesi, klavye temizleme, kısayol gösterimi, çevrimiçi kal |
| Tam Disk Erişimi | Gelen bildirimleri göstermek ve Odak modunu algılamak |
| Takvim, Anımsatıcılar | Etkinlikler ve yapılacaklar |
| Konum | Hava durumu |
| Kamera | Ayna |
| Ekran Kaydı | Ekrandaki QR kodunu okumak; evcil hayvanın ekranı görmesi (isteğe bağlı) |
| Bluetooth, Dosyalar ve Klasörler, Otomasyon, Sistem Sesi Kaydı, Anahtar Zinciri | İlgili özellik ilk kullanıldığında macOS sorar |

## Gizlilik

Benek'te hesap ve kullanım takibi yok. İnternete yalnızca şunlar için bağlanır:

- **Hava durumu**: yaklaşık konumun Open-Meteo'ya gider.
- **Kapak ve şarkı sözü**: şarkının adı iTunes ve lrclib.net'e gider.
- **Yapay zekâ kotası**: kendi oturumların, kotanı okumak için ilgili servislere gider.
- **Güncellemeler**: Benek günde bir kez GitHub'daki son sürüme eklenmiş güncelleme listesini okur, yeni sürümü de GitHub'dan indirir. Ayarlar › Genel'den kapatabilirsin.

Başka hiçbir şey Mac'inden çıkmaz.

## Bilmekte fayda var

- Benek'in Apple ile bir bağı yoktur.
- macOS'in herkese açık olmayan arayüzlerine dayanır (örneğin çalan şarkıyı okumak ve kilit ekranında çizmek için). Bu yüzden Mac App Store'da değildir ve bir macOS güncellemesi, Benek güncellenene kadar bir özelliği bozabilir.

## Lisans

Benek özgür bir yazılımdır ve [GNU Genel Kamu Lisansı v3.0](LICENSE) ile yayınlanır. Kullanabilir, inceleyebilir, paylaşabilir ve değiştirebilirsin; değiştirdiğin sürümü dağıtırsan aynı lisansla kalmalıdır.

Telif hakkı © 2026 Kadir
