# Windows VM Evidence Gate — Son Doğrulama Durumu

Bu belge, MERGEN Bilge'nin en son **başarılı Windows VM evidence gate** koşumunu ve bu koşumun neyi kanıtlayıp neyi kanıtlamadığını kaydeder. Çalıştırma prosedürü ve sorun giderme için kanonik kaynak [`../RUNBOOK.md`](../RUNBOOK.md) olmaya devam eder.

## Son başarılı koşum

- **Tarih:** 12 Aralık 2026
- **Ortam:** MERGEN Bilge'yi çalıştıran gerçek Windows VM
- **Profil (istenen/etkin):** `vm/vm`
- **Giriş noktası ve kip:** `tests/scripts/run_vm_evidence_gate.R`, `--full`
- **Sonuç:** `Toplam: 13 passed, 0 failed, 0 skipped`
- **Artifact dizini:** `artifacts/vm-evidence/20261212-125639`
- **Konsolun bildirdiği makine-okunur kanıt:** `artifacts/vm-evidence/20261212-125639/evidence.json`
- **Browser UX topolojisi:** normal **0.0.0.0:8009** uygulama topolojisi + onaylı reverse-proxy/SSO origin + ayrı Edge profili
- **Kayıt kaynağı:** Operatörün sağladığı ekran görüntüsünde görünen VM konsol çıktısı

Koşum sonunda `OK: VM kanıt kapısı başarıyla tamamlandı.` mesajı görüldü. `evidence.json` dosyasının içeriği incelenmedi. Ekran görüntüsü tam Git SHA'sını, çalışma ağacının temizliğini, kaynak ağacının Git checkout'u mu yoksa açılmış bir kaynak ZIP'i mi olduğunu ve artifact'ın Git atıf alanlarını doğrulamaya yetmez. Operasyonel kanıt 12 Aralık'ta VM'de çalıştırılan kodla sınırlıdır.

Commit'e atfedilebilir yeni kanıt için aşağıdaki koşullarla VM koşumu tekrarlanmalıdır. Koşum öncesinde beklenen tam Git HEAD doğrulanmalı, Window 1 uygulama başlangıcı ve gate başlangıcı temiz checkout üzerinde yapılmalı, koşum sonunda aynı SHA ve temiz ağaç yeniden doğrulanmalıdır. Yeni artifact içinde `git.sha` beklenen tam SHA olmalı, `git.dirty` `false`, `git.commit_attributed` `true` olmalı; `git.before` ve `git.after` aynı temiz checkout kimliğini doğrulamalıdır. `--full` bu koşulları sağlayamazsa başarısız olur. `git.commit_attributed` yalnız `--full` ve doğrulanmış temiz/eşleşen checkout birlikteyken `true` olur; filtreli/geliştirici koşumlarında `false` kalır. Filtreli/geliştirici koşumunda `overall_status = "passed"` tek başına commit atfı değildir; Git inceleme hatası da temiz checkout sayılmaz.

**Kaynak ZIP koşumu:** `.git` içermeyen GitHub kaynak ZIP'i desteklenen VM test girdisidir. Bu durumda Git çalıştırılmaz; `--full` dahil tüm adımlar normal biçimde koşar ve sonuç yalnız adımların kendi PASS/FAIL durumuna bağlıdır. `vm` profilinin `renv_status` adımı açılmış ağaçta VM'de üretilip onaylanmış `renv.lock` dosyasını yine ister. Artifact `git.metadata_available = false`, `git.commit_attributed = false`, boş `git.sha` taşır; SHA uydurulmaz. Böyle bir PASS, çalışan runtime/browser adımlarının kanıtıdır ama tam Git commit'ine atfedilemez. `.git` varsa yukarıdaki temiz/eşleşen checkout koşulları aynen geçerlidir.

## Yeni bağımlılık tabanının doğrulama durumu

Operatör ekran görüntüleri, gerçek Windows VM'de mevcut kütüphaneden yeni
`renv.lock` dosyasının yazıldığını gösteriyor. [Kilit durum belgesi](../RENV_LOCK_STATUS.md)
sürüm farkını, paket sayılarını ve Git durumunu kaydeder.

Temiz ortamda geri yükleme, geri yüklenen ortamda otomatik testler, bu kilitle
Windows VM'de uygulama çalıştırma ve tarayıcı UX smoke doğrulaması ile gerçek
kilidin Git'e işlenip yayımlanması bekliyor. 12 Aralık koşumu, o gün çalıştırılan
ortama ilişkin tarihsel bir kayıttır. Yeni kilitle tam VM doğrulaması için
aşağıdaki kaynak ve kilit koşulları geçerlidir.

## Kaynak SHA ve üretim kilidi sınırı

GitHub `main` kaynak ağacında `renv.lock` bulunmuyor. 12 Aralık'ta geçen `renv_status` adımı, yalnızca o koşumun kaynak ağacındaki kilit denetimini kaydeder. `vm` profilinin `renv_status` adımı gerçek kilidi ister. Kilidi bu checkout'a kopyalamak izlenmeyen/değişmiş dosya üretir ve temiz-checkout kapısını düşürür. Gate ayrıca kullanılan `renv.lock` dosyasının `HEAD` içinde izlendiğini doğrular; yerel exclude/global ignore ile gizlenip `git status` çıktısını temiz gösteren kilit atıf almaz ve Git checkout'undaki `--full` koşumunu `checkout_identity` ile düşürür. Mevcut akış, dışarıdan sağlanan kilidi kaynak SHA korunurken ayrıca tasdik eden bir mekanizma sunmaz. Dolayısıyla kilit içermeyen bir PR SHA'sı için **tam, commit'e atfedilebilir VM PASS elde edilemez**; yalnız koşumu tekrarlamak bu eksikliği gidermez.

Commit'e atfedilebilir tam VM doğrulaması için onaylı Windows VM üretim checkout'unda hem incelenen düzeltmeler hem de VM'de üretilip gözden geçirilmiş, commit edilmiş `renv.lock` bulunmalıdır. Window 1'i başlatmadan önce `git cat-file -e HEAD:renv.lock`, `git rev-parse HEAD` ve `git status --porcelain` ile kilidin commit'te olduğunu, tam SHA'yı ve temizliği doğrulayın. Sonra iki-pencere prosedürünü ve aşağıdaki tam gate komutunu **aynı checkout'ta** uygulayın. `evidence.json` o üretim commit'inin SHA'sını taşımalıdır; kilit eklenmesi farklı commit oluşturursa bu sonuç PR'ın kilitsiz SHA'sına atfedilemez. İncelenen kaynak SHA ile üretim SHA'sının ilişkisini ve kilidin VM kökenini ayrıca kaydedin. Bu bilgilerden geçmiş koşumlara SHA çıkarsamayın.

Kilit Linux/cloud ortamında üretilmez. Kopyalanan kilidi Git exclude/ignore ile gizlemek, temizliği veya `renv_status` adımını gevşetmek desteklenen bir kanıt yöntemi değildir. Kilit üretimi ve commit politikası için [`dependency-locking.md`](dependency-locking.md) ve [`../RENV_LOCK_STATUS.md`](../RENV_LOCK_STATUS.md) geçerlidir. Kilitsiz checkout'ta başarılı hızlı browser kontrolü, tam 13 adımlı VM gate sonucu değildir.

## Geçen 13 adım

| Adım | 12 Aralık sonucu | 12 Aralık süresi | 4 Kasım süresi (tarihsel) |
|---|---|---:|---:|
| `browser_ux_smoke` | PASSED | 45.2 sn | 53.9 sn |
| `env_config` | PASSED | 0.0 sn | 0.0 sn |
| `parse_sanity` | PASSED | 23.7 sn | 39.1 sn |
| `app_boot_smoke` | PASSED | 108.4 sn | 70.6 sn |
| `full_testthat` | PASSED | 7387.2 sn | 6989.0 sn |
| `maintainability_report` | PASSED | 11.1 sn | 34.2 sn |
| `frontend_ratchet` | PASSED | 598.9 sn | 566.8 sn |
| `seam_doctor` | PASSED | 0.9 sn | 0.9 sn |
| `source_manifest_contracts` | PASSED | 9.6 sn | 9.2 sn |
| `ui_asset_manifest_contracts` | PASSED | 7.7 sn | 7.1 sn |
| `vm_preflight_real` | PASSED | 167.6 sn | 112.6 sn |
| `db_encoding_preflight` | PASSED | 114.7 sn | 83.1 sn |
| `renv_status` | PASSED | 0.0 sn | 0.0 sn |

Süreler ilgili tarihlerin operatör ekran görüntülerinde görülen ölçümlerdir. Performans hedefi, zaman aşımı ayarı, karmaşıklık bütçesi veya ratchet eşiği olarak kullanılmaz.

### Önceki başarılı koşumlar

- **4 Kasım 2026:** `vm/vm` profiliyle `13 passed, 0 failed, 0 skipped`. `browser_ux_smoke`, normal `0.0.0.0:8009` topolojisi, onaylı reverse-proxy/SSO origin ve ayrı Edge profiliyle 53.9 sn'de geçti. Artifact `artifacts/vm-evidence/20261104-152408/evidence.json`.
- **31 Ekim 2026:** `vm/vm` profiliyle `13 passed, 0 failed, 0 skipped`. `browser_ux_smoke` 35.0 sn'de geçti. Artifact `artifacts/vm-evidence/20261031-121259/evidence.json`.
- **17 Ekim 2026:** `artifacts/vm-evidence/20261017-061049/evidence.json`. Daha eski koşumlara ilişkin kayıtlar [çalıştırma rehberinde](../RUNBOOK.md) ve [değişiklik notlarında](release-notes.md) korunur.

4 Kasım ve 31 Ekim ekran görüntüleri Git commit SHA'sını göstermediği için bu iki tarihsel operasyonel kayıt belirli bir commit'e atfedilmez.

## Browser UX smoke koşumu

12 Aralık koşumunda Shiny normal **0.0.0.0:8009** adresinde çalıştı. Tarayıcı doğrulaması onaylı reverse-proxy/SSO origin üzerinden, repo ve artifact ağacı dışında hazırlanmış ayrı Microsoft Edge profiliyle yürütüldü. Yerel `127.0.0.1:8009` yalnız ön kontroldür; bind gereksinimi değildir.

Gerçek hostname, SSO URL'si, profil yolu, cookie/token veya başka kimlik bilgileri bu belgeye ya da artifact özetine yazılmaz. Güncel hazırlık, çalışma ve temizlik adımları için [VM browser UX smoke](vm-browser-ux-smoke.md) belgesini izleyin.

12 Aralık konsolunda görülen standart tam gate komutu aşağıdadır.

```powershell
& $rscript -e "Sys.setenv(MERGEN_EVIDENCE_PROFILE='vm', MERGEN_RSCRIPT_BIN=file.path(R.home('bin'), 'Rscript.exe')); source('tests/scripts/run_vm_evidence_gate.R', encoding='UTF-8')" --full
```

`--full`, adım filtresini yok sayar ve 13 adımın tamamında PASS ister. `browser_ux_smoke` yalnız HTTP erişilebilirliği, kaynak literal'i, SSO redirect'i, SKIP veya exit 0 ile geçmez; işlenmiş browser sonucu gerçek PASS olmalıdır.

## Bu koşum neyi kanıtlar?

Aynı tam Windows VM koşumunda başarıyla tamamlanan denetimlerin kapsamı şöyledir.

- `browser_ux_smoke` normal **0.0.0.0:8009** ve onaylı reverse-proxy/SSO yolu üzerinden gerçek Edge oturumunda akış, ses ve dosya adı senaryolarını sınadı. Kapının PASS ölçütü işlenmiş `UX_SMOKE_DONE:PASS` sonucudur.
- `env_config` zorunlu ortam değişkenlerinin varlığını ve VM profiline özgü temel yapılandırma beklentilerini denetledi.
- `parse_sanity` çalışma zamanı R dosyalarının UTF-8 ile ayrıştırılabildiğini doğruladı.
- `app_boot_smoke` adımında `app.R` yüklendi, `validate_boot_state()` geçti ve bir `shiny.appobj` oluşturuldu.
- `full_testthat` çevrimdışı, tam `testthat` paketini yalıtılmış Windows `Rscript.exe` alt süreçlerinde hata ve uyarıları başarısızlık sayarak çalıştırdı.
- `maintainability_report` dosya bütçelerini ve bakım yapılabilirlik skorunun taban çizgisini, `frontend_ratchet` ise ön yüz varlık bütçelerini ve yasak seçici kurallarını denetledi.
- `seam_doctor` sahiplik kaydı, bölge haritası ve manifestlerin yapısal tutarlılığını denetledi.
- `source_manifest_contracts` çalışma zamanı kaynak sırasını ve manifest bütünlüğünü, `ui_asset_manifest_contracts` ise ön yüz varlık sırasını ve sahiplik bölgelerini sınadı.
- `vm_preflight_real` gerçek ortamda uygulama başlangıcını, SSO yapılandırmasını, veritabanı sağlığını, LLM uç noktasının erişilebilirliğini, yazılabilir yolları, File Store yazma/okuma ve kullanıcı yalıtımı kontrollerini kapsadı.
- `db_encoding_preflight` gerçek SQL Server'da Türkçe metin ve kaçış belirteçlerinin yazma/okuma denemesini işlem içinde yaptı ve deneme kayıtlarını geri aldı.
- `renv_status` VM'nin çalıştırılan kaynak ağacında beklenen bağımlılık kilidinin varlığını denetledi ve R sürümünü raporladı.

## Bu koşum neyi tek başına kanıtlamaz?

Bu sonuç aşağıdaki iddiaları doğrulamak için yeterli değildir.

- tüm hata ve güvenlik açıklarının giderilmiş olması,
- uzun süreli operasyonel kararlılık, üretim kapasitesi veya uygulamanın 1.000 gerçek kullanıcıya eşzamanlı hizmet verebilmesi,
- gerçek upstream LLM işlem kapasitesi,
- sürekli tarayıcı ve WebSocket eşzamanlılığı,
- bütün kırılgan kullanıcı akışlarının manuel QA'sı,
- geçmişte oluşmuş legacy mojibake satırlarının temizlenmiş olması,
- ayrı soak, post-deploy smoke veya saha kabul testlerinin başarıyla tamamlanmış olması,
- bağımlılık kilidi içeriğinin çalışan paket kütüphanesiyle bire bir eşleşmesi,
- belirli bir Git commit'inin, PR'ın, sonraki değişikliklerin veya GitHub'daki güncel HEAD'in Windows VM'de doğrulanmış olması.

Yük ve dayanıklılık kanıtı için [`operational-soak-gate.md`](operational-soak-gate.md), operasyonel çalışma adımları için [`../RUNBOOK.md`](../RUNBOOK.md) izlenmelidir.

## Kanıt disiplini

`artifacts/vm-evidence/<timestamp>/evidence.json` yerel/on-prem doğrulama artifact'ıdır. Dokümantasyonda artifact yolu ve sonucu kaydedilebilir; gerçek secret, API anahtarı, token, parola, DSN veya özel endpoint değeri repoya eklenmez. Yeni bir tam VM evidence gate koşumu `13 passed, 0 failed, 0 skipped` ile başarıyla tamamlandığında bu belge güncellenmeli; README ve RUNBOOK içindeki son başarılı koşum referansları da bu kanonik kayıtla uyumlu tutulmalıdır.
