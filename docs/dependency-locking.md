# Bağımlılık Kilitleme (renv) — MERGEN Bilge

Bu belge, MERGEN Bilge için `renv` tabanlı bağımlılık kilit mekanizmasını
açıklar. Amaç: üretim/geliştirme Windows VM'indeki **çalışan R 4.6.0 paket
kütüphanesinin** kesin sürümlerini `renv.lock` içinde sabitlemek ve temiz bir
ortamda bu sürümleri geri yükleyebilmek.

> **En önemli kural:** `renv.lock` **ÇALIŞAN Windows VM'inizden** üretilmelidir
> (R 4.6.0 + güncel kütüphane). Linux/bulut/Codex ortamında `renv.lock`
> ÜRETMEYİN; aksi halde kilit, üretim temel hattınız olmayan sürümleri/sistem
> varsayımlarını kodlar.

---

## 1. Tasarım Özeti

- **Tek insan-okunur manifest:** `R/config_packages.R` (`required_packages`).
  Uygulama açılışındaki eksik-paket doğrulaması (`requireNamespace`) KORUNUR.
- **Kesin sürüm kaynağı:** `renv.lock` (Windows VM'de üretilir).
- **Otomatik yükleyici:** kök `.Rprofile`, `renv/activate.R`'yi YALNIZCA kilit
  gerçekten varsa ve renv kuruluysa çağırır (offline/üretim güvenli; ayrıntı §4).
- **CI/önyükleme:** `tests/scripts/ci_install_packages.R`, `renv.lock` varsa
  `renv::restore()` tercih eder; yoksa mevcut RSPM/CRAN akışına geri düşer.

### Commit EDİLEN / EDİLMEYEN dosyalar

| Dosya | Commit? | Not |
|------|---------|-----|
| `renv.lock` | ✅ Evet | Kesin sürümler (VM'de üretilir) |
| `.Rprofile` | ✅ Evet | Koşullu/offline-güvenli yükleyici |
| `renv/activate.R` | ✅ Evet | renv önyükleyici (renv tarafından üretilir) |
| `renv/settings.json` | ✅ Evet (varsa) | renv proje ayarları |
| `renv/.gitignore` | ✅ Evet | Alt klasör yok sayma kuralları |
| `renv/library/` | ❌ Hayır | Yerel paket kütüphanesi |
| `renv/cellar/`, `renv/staging/`, `renv/sandbox/`, `renv/python/`, `renv/local/`, `renv/lock/` | ❌ Hayır | Yerel/önbellek/ara dizinler |

Kök `.gitignore` ve `renv/.gitignore` bu politikayı zaten uygular.

---

## 2. Windows VM'de İlk Kilit Üretimi (R 4.6.0)

Repo kökünde (örn. `...\MERGEN Bilge`), çalışan R 4.6.0 oturumunda:

```r
# 1) renv'i kur (yalnızca bir kez yeterli)
install.packages(c("renv", "callr", "filelock"))

# 2) Kilidi MEVCUT (global) çalışan kütüphaneden üret.
#    Bu betik required_packages + test/CI ekstralarını kapsar, .Rprofile'a DOKUNMAZ.
#    PowerShell/CMD'den:
#       Rscript tools/renv_snapshot.R
#    veya R oturumundan:
source("tools/renv_snapshot.R")
```

> **`renv::init()` ÇAĞIRMAYIN.** `init()`, kök `.Rprofile`'ı koşulsuz sürümle
> EZER ve repo'nun offline/bulut güvenli davranışını bozar. Kilidi yalnızca
> `tools/renv_snapshot.R` (veya doğrudan `renv::snapshot(...)`) ile üretin.

Betik, istenen paketlerden biri eksikse kilidi yazmadan durur. Özellikle
`callr` ve `filelock` çalışan VM kütüphanesinde bulunmalıdır; eksik paketleri
kurduktan sonra betiği yeniden çalıştırın.

`tools/renv_snapshot.R` özetle şunu yapar:

```r
renv::snapshot(
  packages = <required_packages + testthat/withr/processx/callr + renv>,
  prompt   = FALSE,
  lockfile = "renv.lock"
)
```

---

## 3. Temiz Ortamda Doğrulama ve Test

```r
# (İsteğe bağlı, önerilir) Temiz bir proje kütüphanesinde geri yüklemeyi dene:
Rscript -e "renv::restore(prompt = FALSE)"

# MERGEN testlerini çalıştır:
Rscript tests/testthat.R

# Uygulamayı başlat (üretim launcher'ı):
run_mergen_prod.bat
```

Aşağıdaki akış yalnızca ilk kilit üretimi içindir. Mevcut kilitle paket
yükseltirken doğrudan [§5](#5-paketleri-yükselttikten-sonra-kilidi-güncelleme) adımlarını izleyin.

1. Çalışan R 4.6.0 kütüphanesinden başla.
2. `Rscript tools/renv_snapshot.R` → ilk `renv.lock` dosyasını üret.
3. **R oturumunu yeniden başlat** (`.Rprofile` artık kilidi görür ve renv'i etkinleştirir).
4. Mümkünse temiz bir kütüphanede `renv::restore()` ile doğrula.
5. `Rscript tests/testthat.R`.
6. Shiny uygulamasını başlat.
7. `renv.lock` (ve gerekiyorsa `renv/settings.json`) commit et — `renv/library` ASLA.

---

## 4. `.Rprofile` Neden Koşullu?

Standart renv `.Rprofile` (`source("renv/activate.R")`) **koşulsuzdur**:
`renv.lock` henüz yokken bile `.libPaths()`'i boş bir proje kütüphanesine çevirir
ve renv'i internetten indirmeyi dener. Bu davranış:

- bulut/CI önyüklemesini (paketler global kütüphanede) BOZAR,
- çevrimdışı VM'de gereksiz indirme denemesi yapar,
- "kilit henüz üretilmedi" durumunda uygulamayı kullanılamaz hale getirir.

Bu yüzden kök `.Rprofile` renv'i **yalnızca** şu üç koşul birlikte sağlandığında
etkinleştirir:

1. `renv/activate.R` mevcut,
2. `renv.lock` mevcut,
3. `renv` paketi zaten kurulu (asla indirme tetiklenmez).

Aksi halde sessizce atlanır; uygulama global/sistem kütüphanesiyle normal çalışır
ve oturum hiçbir koşulda çökmez.

---

## 5. Paketleri Yükselttikten Sonra Kilidi Güncelleme

14 Aralık 2026 bakımında Windows CP1254 üzerinde highcharter 12.6.0,
yerel Türkçe metni yyjsonr 0.1.22 ile yazarken hata verdi. Geçerli UTF-8
JSON da işaretsiz döndüğünde etiketler yanlış okunabiliyordu.
`R/helpers_chartlab.R` içindeki `mergen_hc_utf8()` grafik verisini yazmadan
önce UTF-8'e dönüştürür, bileşenin kendi yazıcısını çağırır ve doğrulanmış
JSON baytlarını UTF-8 olarak işaretler. Özel yazıcısı olmayan 0.9.5 mevcut
htmlwidgets yolunu kullanır. Windows yerel ayarı, dosya yolları ve çift
eksen sözleşmesi değişmez.

1. Önce çalışan kilidi ve paket kitaplığını geri dönüş için saklayın. DLL
   değişiminden önce diğer RStudio ve R oturumlarını kapatın. Yalnız gerekli
   paketleri onaylı kaynaktan güncelleyin. Yeni oturumda sürümleri ve
   `requireNamespace()` sonuçlarını doğrulayın. Paket listesinde görünmek
   yüklenebilirlik kanıtı değildir.
2. Temiz RStudio oturumunda `find("Encoding")` ile olası maskelemeyi inceleyin.
   Testler işaretleri ve eski dosya adı örneklerini `base::Encoding` ile okur.
   R 4.6.0 üzerinde 4.6.1/4.6.2 derleme uyarılarını gizlemeyin. Uyumlu paket
   derlemeleri veya ayrı bir test ortamında R 4.6.2 ile doğrulama gerekir.
3. VM'de mevcut kilidi koruyarak testleri ayrı süreçte çalıştırın. RStudio'da
   `stopifnot(system2(file.path(R.home("bin"), "Rscript.exe"), "tests/testthat.R") == 0L)`
   kullanın. Testleri `source()` ile çalıştırdıysanız saat dilimi ve işçi ayarları
   oturumda kalır. Uygulamayı açmadan önce R oturumunu yeniden başlatın.
   Temiz oturumda Genel Bakış, ChartLab, mesaj içi Pareto, dosya yükleme, kurtarma
   ve dışa aktarmayı denetleyin. Temiz, mevcut kilidi izleyen çalışma kopyasında
   `MERGEN_EVIDENCE_PROFILE=vm` ile `tests/scripts/run_vm_evidence_gate.R --full`
   adımlarını tamamlayın. Linux denemesi VM kabulü sağlamaz.
4. Yalnız başarılı doğrulama sonrasında VM'de `source("tools/renv_snapshot.R")`
   çalıştırın. Kilit farkını inceleyin, temiz bir kopyada geri yüklemeyi sınayın
   ve yeni kilidi kaydettikten sonra tam kanıtı yeniden alın.

`R/config_packages.R`'ye **yeni bir paket** eklediğinizde: önce paketi VM'de kurun,
sonra kilidi yeniden üretin. `tests/testthat/test-renv-lock-contract.R` testi,
`required_packages` ile `renv.lock` arasında tutarlılığı doğrular (kilit varsa).

---

## 6. CI / AI / Bulut Önyükleme Davranışı

`tests/scripts/ci_install_packages.R`:

- `renv.lock` **varsa** ve renv kullanılabilirse → `renv::restore(prompt = FALSE)`
  (eksik kalırsa klasik akış tamamlar),
- `renv.lock` **yoksa** → mevcut RSPM/CRAN kurulum akışı (değişmeden).

Bu sayede:

- Linux/Codex/AI bootstrap çalışmaya devam eder,
- RSPM→CRAN geri düşüş mantığı korunur,
- çevrimdışı/on-prem varsayımları bozulmaz.

GitHub Actions paket önbelleği `renv.lock`'u da hash anahtarına dahil eder
(`.github/workflows/mergen-ai-validation.yml`), böylece kilit değiştiğinde önbellek
yenilenir.

**Kaçış valfi:** kendi bağımlılıklarını yöneten herhangi bir ortam, renv otomatik
yüklemeyi kapatabilir:

```sh
MERGEN_DISABLE_RENV_AUTOLOAD=true
```

Bu ayar set edildiğinde kök `.Rprofile` renv'i etkinleştirmez (global kütüphane
kullanılır).

**`tests.yml` notu:** `tests.yml` bağımlılıkları `r-lib/actions/setup-r-dependencies@v2`
ile açık bir `packages:` listesinden kurar. `renv.lock` COMMIT EDİLDİKTEN SONRA bu
iş akışını bir kez doğrulayın: `setup-r-dependencies` çoğunlukla `renv.lock`'u
otomatik algılar; sorun çıkarsa ya bu adımdan önce
`MERGEN_DISABLE_RENV_AUTOLOAD=true` set edin ya da adımı `renv::restore()` kullanacak
şekilde güncelleyin. `renv.lock` henüz yokken (mevcut durum) `.Rprofile` no-op
olduğundan `tests.yml` bugünkü davranışıyla çalışmaya devam eder.

---

## 7. Kabul Kontrol Listesi

- [ ] `renv.lock` Windows VM üzerinde doğrulanmış R sürümüyle üretildi.
- [ ] `.Rprofile`, `renv/activate.R`, `renv/.gitignore` repoda mevcut.
- [ ] `renv/library` commit EDİLMEDİ.
- [ ] Temiz ortamda `renv::restore(prompt = FALSE)` çalışıyor.
- [ ] `R/config_packages.R` açılış doğrulaması hâlâ çalışıyor.
- [ ] `Rscript tests/testthat.R` geçiyor.
- [ ] `tests/testthat/test-renv-lock-contract.R` geçiyor.
- [ ] CI/AI bootstrap (`tools/ai_validate.sh`) hâlâ kullanılabilir.
