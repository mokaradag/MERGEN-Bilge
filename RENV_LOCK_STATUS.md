# renv.lock Durumu (On-Prem / Windows VM)

Bu belge Windows VM'deki kilit üretiminin kanıtını ve doğrulama durumunu
kaydeder. Tam paket envanteri için kaynak, VM'de üretilen `renv.lock` dosyasıdır.

## Son Windows VM snapshot'ı

- **Durum:** Operatörün sağladığı iki ekran görüntüsü, MERGEN Bilge'yi
  çalıştıran Windows VM'de `source("tools/renv_snapshot.R")` komutunun mevcut
  paket kütüphanesindeki sürümlerle `renv.lock` dosyasını yazdığını gösteriyor.
- **Kilit kapsamı:** Betik, özyinelemeli bağımlılıklar hariç 54 paket seçti.
  Yazılan kilitte özyinelemeli bağımlılıklar dahil 123 paket kaydı bildirildi.
- **Sürüm:** Kilide kaydedilen R sürümü 4.6.0'dan **4.6.2**'ye,
  `renv` sürümü 1.2.3'ten **1.3.1**'e geçti.

## Paket farkı

Aşağıdaki sürümler ekran görüntülerindeki kilit farkından alınmıştır.

| Paket | Önceki sürüm | VM snapshot sürümü |
|---|---|---|
| `renv` | 1.2.3 | 1.3.1 |
| `shiny` | 1.13.0 | 1.16.0 |
| `arrow` | 24.0.0 | 26.0.1.1 |
| `duckdb` | 1.5.2 | 2.0.1 |
| `bslib` | 0.11.0 | 0.12.0 |
| `DBI` | 1.3.0 | 1.4.0 |
| `data.table` | 1.18.4 | 1.18.6.1 |
| `highcharter` | 0.9.5 | 12.6.0 |
| `future` | 1.70.0 | 1.83.0 |
| `curl` | 7.1.0 | 8.3.0 |
| `openssl` | 2.4.1 | 3.0.0 |
| `readxl` | 1.5.0 | 1.6.0 |
| `writexl` | 1.5.4 | 2.0.1 |
| `rlang` | 1.2.0 | 1.3.0 |
| `sass` | 0.4.10 | 0.5.0 |
| `xml2` | 1.5.2 | 1.6.0 |

`* → sürüm` biçimi kilide eklenen kayıtları gösterir. Bu biçimde `watcher`
(0.2.3) ve `yyjsonr` (0.1.22) eklendi. `sürüm → *` biçimi kilitten çıkarılan
kayıtları gösterir. Bu biçimde `backports`, `broom`, `igraph`, `Matrix`,
`quantmod`, `rjson`, `rlist`, `TTR`, `XML` ve `xts` yer aldı. Bu çıktı,
paketlerin VM kütüphanesinden kaldırıldığını veya kilitten çıkarılmalarının
uygulama açısından güvenli olduğunu doğrulamaz.

## Git durumu ve doğrulama

- **GitHub `main`:** İzlenen bir `renv.lock` bulunmuyor. VM'nin ürettiği dosyanın
  kendisi inceleme için erişilebilir değildi. Tam içerik karşılaştırması ve
  yeni dosyanın Git'e işlenip yayımlanması bekliyor.
- **Tarihsel kayıt:** Önceki durum belgesi, 9 Haziran 2026'da R 4.6.0 ile
  üretilen 117 paketlik kilidin şirket içi üretim deposunda commit edildiğini
  bildiriyordu. Son çıktıda iki ekleme ve on çıkarma görüldüğü için 117 paket,
  bu farkın başlangıç sayısı olarak kullanılamaz. Karşılaştırılan önceki
  kilit dosyasının kimliği ve içeriği bağımsız olarak doğrulanamadı.
- **Geri yükleme ve test:** Temiz ortamda `Rscript -e 'renv::restore(prompt = FALSE)'`
  ve geri yüklenen ortamda `Rscript tests/testthat.R` bekliyor. Yeni kilitle
  Windows VM uygulama çalışması, VM kanıt kapısı ve tarayıcı UX smoke durumu
  [VM kanıt kaydında](docs/vm-evidence-status.md) izlenir.
- **Commit kapsamı:** Uygun aşamada VM'nin ürettiği gerçek `renv.lock` commit
  edilir. Yerel `renv/library/` hiçbir zaman commit edilmez.

Snapshot yalnızca kilit dosyasını yazar. Proje kütüphanesinin doldurulması
geri yüklemenin işidir. Kök `.Rprofile`, kilit ve kurulu `renv` ile birlikte
dolu bir proje kütüphanesi arar. Kütüphane boşsa global/sistem kütüphanesi
kullanılır. İş akışı için [bağımlılık kilitleme rehberine](docs/dependency-locking.md)
bakın.
