<p align="center">
  <img src="Resources/icon.svg" width="96" alt="alview simgesi">
</p>

<h1 align="center">alview</h1>

<p align="center"><a href="README.md">English</a> · <b>Türkçe</b></p>

<p align="center">
  macOS için hızlı ve sade bir görsel görüntüleyici; yıldız ve renkli etiketlerle.<br>
  Görsellerin bilgisayarından çıkmaz.
</p>

<p align="center">
  <img src="docs/images/viewer-tr.png" width="860" alt="alview'da açık bir görsel; kenar çubuğunda Tatil etiketli görseller">
</p>

## Özellikler

- JPEG, PNG, GIF (hareketli), WebP, HEIC, AVIF, TIFF, BMP, ICO, SVG ve macOS'in tanıdığı diğer görselleri açar; video açmaz
- Kenar çubuğunda aynı klasördeki bütün görsellerin önizlemesi, başka klasöre geçmek için bir düğme
- Farklı klasörlerdeki görselleri bir araya getiren **yıldız** ve **renkli etiketler**
- Etiket klasör gibi açılır: bütün görselleri yan yana görünür, birine girince ok tuşları o etiketin içinde kalır
- Izgarayı ada, tarihe ya da dosya boyutuna göre sırala; ok tuşları da aynı sırayı izler
- Sağ tık menüsü: yeniden adlandır, çöpe taşı, kopyala, yolu kopyala, yıldızla, etiketle, döndür, bilgi al
- Döndürmek yalnızca alview'un görseli nasıl gösterdiğini değiştirir; dosya olduğu gibi kalır
- Bilgi Al; boyutları, dosya boyutunu, tarihleri, kamerayı, objektifi, pozlamayı ve konumu gösterir
- Sistemine uyan açık ve koyu tema, Türkçe ve İngilizce

<p align="center">
  <img src="docs/images/label-tr.png" width="860" alt="Tatil etiketli bütün görseller yan yana">
</p>

## Kurulum

`.dmg` dosyasını [son sürümden](https://github.com/alorak/alview/releases/latest) indir, aç ve alview simgesini Uygulamalar'a sürükle. macOS 14 veya üstü ve Apple Silicon gerekir.

Uygulama Apple onaylı değildir. macOS ilk açılışı engellerse: **Sistem Ayarları → Gizlilik ve Güvenlik → Yine de Aç**.

## Tuşlar

| İşlem | Tuş |
| --- | --- |
| Önceki / sonraki görsel | <kbd>←</kbd> / <kbd>→</kbd> ya da yana kaydırma |
| Listenin bütün görselleri / geri | <kbd>Esc</kbd> ya da <kbd>⌘G</kbd> |
| Yıldızla | <kbd>S</kbd> |
| Etiketler | <kbd>L</kbd>; ilk dokuzu için <kbd>1</kbd>–<kbd>9</kbd> |
| Yeniden adlandır | <kbd>R</kbd> |
| Çöpe taşı | <kbd>⌘⌫</kbd> |
| Sağa / sola döndür | <kbd>⌘R</kbd> / <kbd>⇧⌘R</kbd> |
| Bilgi al (herhangi bir tuş kapatır) | <kbd>⌘I</kbd> |
| Finder'da göster | <kbd>⌥⌘R</kbd> |
| Yeniden adlandırmayı ya da çöpe taşımayı geri al | <kbd>⌘Z</kbd> |
| Kopyala / yolu kopyala | <kbd>⌘C</kbd> / <kbd>⌥⌘C</kbd> |
| Yakınlaştır | <kbd>⌘+</kbd> ya da <kbd>⌘=</kbd> / <kbd>⌘-</kbd>, iki parmak ya da çift tık |
| Pencereye sığdır / gerçek boyut | <kbd>⌘0</kbd> / <kbd>⌘1</kbd> |
| Kenar çubuğu | <kbd>B</kbd> |
| Tam ekran | <kbd>⌃⌘F</kbd> |

## Yıldız ve etiketler nerede durur?

`~/Library/Application Support/alview/library.json` dosyasında. Görsellerin kendisi değişmez. Finder'da taşıdığın ya da adını değiştirdiğin görsel yıldızını ve etiketlerini korur.

## Klasör izinleri

alview Masaüstü, Belgeler ve İndirilenler gibi klasörleri okumadan önce macOS bir kez sorar. İzin vermezsen yalnızca açtığın görsel görünür. Kararını **Yardım → Klasör İzinleri…** bölümünden değiştirebilirsin. Uygulamanın henüz Developer ID imzası olmadığı için macOS güncellemeden sonra yeniden sorar.

## Derleme

macOS 14 veya üstü, Apple Silicon ve Xcode gerekir.

```bash
./scripts/build.sh          # out/alview.app
./scripts/build.sh --dmg    # ayrıca .dmg
swift test
```

## Lisans

[MIT](LICENSE) © 2026 Ali Orhun Akkirman
