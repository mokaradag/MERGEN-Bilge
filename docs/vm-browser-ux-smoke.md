# Windows VM browser UX smoke

Shiny normal topolojide **0.0.0.0:8009** üzerinde kalır; Edge, kullanıcıların normalde kullandığı onaylı reverse-proxy/SSO URL'sine gider. Yerel `127.0.0.1:8009` yalnız ön kontroldür, bind zorunluluğu değildir. SSO, JWT/state, Keycloak ve tarayıcı güvenlik ayarları değişmez.

Harness `tests/smoke/` altında kalır. Normal başlatmada hiçbir smoke yolu açılmaz. Ağda yalnız `MERGEN_ENABLE_UX_SMOKE=true`, `MERGEN_ALLOW_NETWORK_UX_SMOKE=true` ve `MERGEN_UX_SMOKE_PATH` birlikte geçerliyken kaynak kaydedilir. Önek tam olarak `__mergen_ux_` + 48 küçük hex karakteridir; koşucu bunu işletim sisteminin güvenli rastgele kaynağından 24 bayt (192 bit) ile üretir. Sabit `/smoke/` yalnız loopback yerel test uyumluluğudur. Rastgele yol yetkilendirme yerine geçmez: uygulamanın mevcut SSO/oturumu ve yetkileri kullanılmaya devam eder.

## Son başarılı Windows VM doğrulaması

12 Aralık 2026 tarihinde MERGEN Bilge'yi çalıştıran gerçek Windows VM'de bu iki-pencere akışı normal **0.0.0.0:8009** topolojisi, onaylı reverse-proxy/SSO origin ve ayrı Edge profiliyle uygulandı. Tam koşumun sonucu **`13 passed, 0 failed, 0 skipped`**, tarayıcı adımının sonucu **`browser_ux_smoke PASSED` (45.2 sn)** oldu. Operatör ekran görüntüsündeki konsol `artifacts/vm-evidence/20261212-125639/evidence.json` yolunu bildirdi. Bu kayıt için Git commit SHA'sı doğrulanamadı. Yeni `renv.lock` ile tarayıcı UX smoke doğrulaması bekliyor. Tam aşama dökümü, 4 Kasım ve 31 Ekim kayıtları ve kanıt sınırları [kanonik durum belgesinde](vm-evidence-status.md) yer alır.

**Yaşam süresi:** Window 2 ortamı çalışan Window 1 sürecini değiştiremez. Bu nedenle aşağıdaki ön kontroller başarılı olduktan sonra normal uygulamayı durdurup geçici smoke başlatmasını aynı `0.0.0.0:8009` üzerinde yapın. Koşucu `source('app.R')` sonrasında opt-in değerlerini uygular; `.Renviron` dosyasına hiçbir şey yazmaz. Önek yalnız kullanıcıya ait `%LOCALAPPDATA%\MERGEN\BrowserUxSmokeRun\prefix` dosyasında paylaşılır; URL veya kimlik bilgisi içermez. Aynı Windows hesabını kullanın. Süreç sona erince HTTP yolu kaybolur; normal çıkış/Ctrl+C yerel dosyayı da temizler. Zorla öldürmede kalan dizini, o smoke sürecinin durduğunu doğruladıktan sonra silin. Her yeni `--start-app` yeni önek üretir. Tek başlatma boyunca hızlı smoke ve tam gate aynı öneki kullanabilir.

## Window 1 — geçici smoke uygulaması

**Kaynak ZIP desteklenir.** GitHub'dan indirilen kaynak ZIP'i VM'ye aktarılıp açıldığında `.git` dizini yoktur; açılmış kaynak ağacı desteklenen VM test girdisidir. Uygulama başlangıcı, browser UX smoke ve evidence gate `.git`, `git.exe` veya temiz checkout gerektirmez; Git metadatası yalnız tam commit atfı için kullanılır. `.git` yoksa koşucu Git çalıştırmaz, el sıkışması `unattributed` taşır ve `evidence.json` içinde `git.metadata_available = false`, `git.commit_attributed = false` yazılır. Böyle bir koşum, çalışan adımlar için geçerli PASS/FAIL kanıtıdır ama tam Git SHA'sına atfedilemez. Git metadatasının yokluğu tek başına browser/evidence hatası değildir. ZIP ağacında `--full` de koşar; ancak `vm` profilinin `renv_status` adımı açılmış ağaçta VM'de üretilip onaylanmış `renv.lock` dosyasını ister ([`dependency-locking.md`](dependency-locking.md)). Kilit yoksa `--full`, Git'ten bağımsız olarak `renv_status` adımında başarısız olur; kilit varsa sonuç yine atıfsızdır. Aşağıdaki `git rev-parse` / `git status` denetimleri yalnız Git checkout'undan commit atfı istenirken uygulanır.

Commit'e atfedilebilir tam 13 adımlı gate için checkout'un `HEAD` ağacında commit edilmiş `renv.lock` bulunmalıdır (`git cat-file -e HEAD:renv.lock`). GitHub `main` kaynak ağacında kilit bulunmuyor. Tam koşum, düzeltmeleri ve onaylı VM kilidini içeren temiz üretim checkout'unun gerçek SHA'sını doğrular. Kilit kopyalamak checkout'u kirletir; exclude/ignore ile gizlemeyin. Ayrıntılar: [kaynak SHA ve üretim kilidi sınırı](vm-evidence-status.md#kaynak-sha-ve-üretim-kilidi-sınırı).

Git checkout'undan commit atfı isteniyorsa normal 8009 uygulamasını durdurmadan önce beklenen tam `git rev-parse HEAD` değerini doğrulayın ve `git status --porcelain` çıktısının boş olduğunu kontrol edin. Her durumda ardından aşağıdaki Rscript/Edge seçimini, SSO ve Edge ilke ön kontrollerini çalıştırın. Edge bulunamazsa veya zorunlu `UserDataDir` ilkesi varsa normal uygulamayı çalışır durumda bırakın. İlke kontrolü Window 2'de Edge açılmadan hemen önce tekrar yapılır. El sıkışması Window 1 başlangıcındaki kimliği (doğrulanmış tam SHA veya `unattributed`) taşır; Window 2 farklı kimlik görürse durur. `.git` varken `--full` temiz başlangıç ister ve gate sonunda SHA ile temizliği yeniden doğrular; kirli veya incelenemeyen Git checkout'u atıflı PASS'e dönüşmez. Repo `.Renviron` dosyasında `SSO_ENABLED=TRUE` bulunmalıdır; eksikse normal SSO yapılandırmasını önce düzeltin. Ön kontrol başarısızken çalışan uygulamayı durdurmayın. Mevcut proxy/SSO yapılandırmasını değiştirmeyin.

```powershell
Set-Location "<repo>"
# run_mergen_prod.bat ile aynı seçim: override, en yeni kurulu R, PATH.
$rscript = $env:MERGEN_RSCRIPT
if (!$rscript -or !(Test-Path -LiteralPath $rscript -PathType Leaf)) {
    $rscript = Get-ChildItem 'C:\Program Files\R' -Directory -Filter 'R-*' -ErrorAction SilentlyContinue |
        ForEach-Object {
            try {
                $version = [version]($_.Name -replace '^R-', '')
                $exe = Join-Path $_.FullName 'bin\Rscript.exe'
                if (Test-Path -LiteralPath $exe -PathType Leaf) { [pscustomobject]@{ Version = $version; Path = $exe } }
            } catch {}
        } | Sort-Object Version -Descending | Select-Object -First 1 -ExpandProperty Path
}
if (!$rscript) { $rscript = (Get-Command Rscript.exe -ErrorAction SilentlyContinue).Source }
if (!$rscript) { throw "Rscript.exe bulunamadi." }
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { $edge = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" }
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { $edge = "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe" }
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { throw "Microsoft Edge bulunamadi." }
& $rscript -e "if (file.exists('.Renviron') && !isTRUE(readRenviron('.Renviron'))) stop('Cannot load .Renviron'); if (!tolower(trimws(Sys.getenv('SSO_ENABLED', ''))) %in% c('true','t','1','yes','on')) stop('SSO_ENABLED=TRUE is required before stopping the app'); cat('OK: SSO configuration enabled.\n')"
if ($LASTEXITCODE -ne 0) { throw "SSO pre-stop check FAILED; keep the normal app running." }
$env:MERGEN_BROWSER_UX_PROFILE_DIR = Join-Path $env:LOCALAPPDATA "MERGEN\BrowserUxSmoke"
New-Item -ItemType Directory -Force -Path $env:MERGEN_BROWSER_UX_PROFILE_DIR | Out-Null
& $rscript -e "source('tests/scripts/helpers_browser_ux_profile.R'); invisible(ux_smoke_profile_path(Sys.getenv('MERGEN_BROWSER_UX_PROFILE_DIR'), c('.', 'artifacts/ai-validation', Sys.getenv('MERGEN_EVIDENCE_ARTIFACT_DIR', '')))); ux_smoke_check_edge_policy()"
$profileCheck = $LASTEXITCODE
Remove-Item Env:MERGEN_BROWSER_UX_PROFILE_DIR
if ($profileCheck -ne 0) { throw "Edge profile location/policy pre-stop check FAILED; keep the normal app running." }
& $rscript -e "source('tests/scripts/helpers_owned_browser.R'); ux_smoke_owned_browser_preflight()"
if ($LASTEXITCODE -ne 0) { throw "Owned browser adapter pre-stop check FAILED; keep the normal app running." }
& $rscript -e "source('tests/scripts/helpers_browser_ux_profile.R'); source('tests/scripts/helpers_owned_browser.R'); ux_smoke_owned_browser_edge_preflight()"
if ($LASTEXITCODE -ne 0) { throw "Owned Edge lifecycle pre-stop check FAILED; keep the normal app running." }
```

Bu blok normal uygulama çalışırken belirleyici tüm önkoşulları doğrular: SSO yapılandırması, Edge yolu, ayrılmış profil dizininin repo/artifact kökleri dışında olması (dizin önce oluşturulur; konum kontrolü `mustWork = TRUE` kullanır), zorunlu `UserDataDir` ilkesi ve tarayıcı sahiplik adaptörü. Adaptör kontrolü tarayıcı açmadan zararsız bir R alt sürecini aynı PowerShell/özel Job Object yolundan geçirir; PowerShell dil modu, C# derlemesi, job atama/devam ettirme, stdout yakalama veya temizlik doğrulaması bu VM'de engelliyse burada durur. Son kontrol gerçek Edge'i aynı özel job içinde, geçici bir profil ve yerel bir dosya sayfasıyla headless çalıştırır; ağ, SSO veya hazırlanan `BrowserUxSmoke` profili kullanılmaz. DOM yakalanmalı, job'daki tüm Edge süreçlerinin kapandığı doğrulanmalı ve geçici profil silinebilmelidir. Temizlik başarısızsa hata ham tanı bilgisi sızdırmadan sabit aşama adını bildirir: adaptörün kendi temizlik doğrulaması zaman aşımına uğrarsa kalan süreç sayısı ve süre de eklenir (`stage=cleanup_wait, active=<n>, ms=<n>`); adaptör hiç yanıt vermeden dış denetleyici durursa yalnız süre bulunur (`stage=cleanup_watchdog, ms=<n>`). Profil/ilke kontrolü Window 2'de Edge açılmadan hemen önce tekrar yapılır.

Ön kontrol başarılı olduktan sonra normal uygulamayı kendi konsolundan/normal işletim yöntemiyle durdurun. Aynı Window 1'de:

```powershell
& $rscript tests/scripts/run_vm_browser_ux_smoke.R --start-app
```

Komutu repo kökünden, normal launcher gibi `.Renviron` ve `.Rprofile` yüklemesi açık olarak çalıştırın; `--vanilla` / `--no-init-file` kullanmayın. Böylece projenin hazır `renv` kitaplığı ve normal paket yolları korunur. Koşucu ayrıca normal üretim R launcher'ı gibi repo `.Renviron` dosyasını `app.R` öncesinde yükler; `SSO_ENABLED=TRUE` yoksa veya uygulama SSO'yu etkinleştiremezse ağ dinleyicisini açmadan durur. Eksik SSO yapılandırmasını düzeltin; yerel kimlik doğrulamasına geçmeyin.

Bu komut ön planda bekler; uygulama **0.0.0.0:8009** dinler. Window 1'i test süresince açık bırakın. Test başlatmadan uygulamanın boot işlemini bitirmesini bekleyin.

Windows koşucusu tarayıcıyı çalışmaya başlamadan özel Windows Job Object içine alır. Kök doğal olarak çıksa bile aynı job içindeki çocuk/torun ve arka plan süreçleri kapatılır; aktif süreç sayısının sıfır olduğu doğrulanmadan PASS verilmez. PID ile `taskkill` kullanılmaz. Windows'un yerleşik PowerShell/.NET bileşenleri kullanılır; VM'ye Node kurulması gerekmez. Job oluşturma/atama veya temizlik doğrulaması engellenirse koşum başarısız olur; hazırlanan SSO profili ve bu job dışında kalan süreçler korunur.

## Window 2 — SSO için ayrı Edge profili

Gerçek hostname/URL repoya veya artifact'a yazılmaz. Her zaman çalışma anında alın; belge/test örneği yalnız `https://app.example.invalid/base` biçimindedir. Alt yol varsa base URL'ye ekleyin; sorgu/fragment eklemeyin. Ağ URL'si HTTPS olmalıdır; HTTP yalnız `localhost` ve `127.0.0.1` yerel testlerinde kabul edilir. IPv6 literal proxy adresleri bu VM prosedürünün desteklenen girdileri değildir.

`MERGEN_BROWSER_UX_BASE_URL`, `MERGEN_BROWSER_UX_PROFILE_DIR` ve `MERGEN_BROWSER_BIN` yalnız Window 2 ortamında tanımlanır; `.Renviron` / `Renviron.site` dosyalarında bunların eski tanımlarını kaldırın. R başlangıcında ortam dosyaları shell değerlerini ezebilir; aksi halde Read-Host ile seçilen origin yerine eski origin test edilir. Normal uygulama/SSO ayarlarını koruyun.

```powershell
Set-Location "<repo>"
# run_mergen_prod.bat ile aynı seçim: override, en yeni kurulu R, PATH.
$rscript = $env:MERGEN_RSCRIPT
if (!$rscript -or !(Test-Path -LiteralPath $rscript -PathType Leaf)) {
    $rscript = Get-ChildItem 'C:\Program Files\R' -Directory -Filter 'R-*' -ErrorAction SilentlyContinue |
        ForEach-Object {
            try {
                $version = [version]($_.Name -replace '^R-', '')
                $exe = Join-Path $_.FullName 'bin\Rscript.exe'
                if (Test-Path -LiteralPath $exe -PathType Leaf) { [pscustomobject]@{ Version = $version; Path = $exe } }
            } catch {}
        } | Sort-Object Version -Descending | Select-Object -First 1 -ExpandProperty Path
}
if (!$rscript) { $rscript = (Get-Command Rscript.exe -ErrorAction SilentlyContinue).Source }
if (!$rscript) { throw "Rscript.exe bulunamadi." }
$env:MERGEN_BROWSER_UX_BASE_URL = Read-Host "Approved MERGEN base URL"
$env:MERGEN_BROWSER_UX_PROFILE_DIR = Join-Path $env:LOCALAPPDATA "MERGEN\BrowserUxSmoke"
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { $edge = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" }
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { $edge = "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe" }
if (!(Test-Path -LiteralPath $edge -PathType Leaf)) { throw "Microsoft Edge bulunamadi." }
$env:MERGEN_BROWSER_BIN = $edge
New-Item -ItemType Directory -Force -Path $env:MERGEN_BROWSER_UX_PROFILE_DIR | Out-Null
& {
    $ErrorActionPreference = 'Stop'
    if (([uri]$env:MERGEN_BROWSER_UX_BASE_URL).Scheme -ne 'https') { throw "Network VM profile preparation requires HTTPS." }
    & $rscript -e "source('tests/scripts/helpers_browser_ux_profile.R'); invisible(ux_smoke_profile_path(Sys.getenv('MERGEN_BROWSER_UX_PROFILE_DIR'), c('.', 'artifacts/ai-validation', Sys.getenv('MERGEN_EVIDENCE_ARTIFACT_DIR', '')))); ux_smoke_check_edge_policy()"
    if ($LASTEXITCODE -eq 0) {
        & $edge "--user-data-dir=$env:MERGEN_BROWSER_UX_PROFILE_DIR" --no-first-run --no-default-browser-check $env:MERGEN_BROWSER_UX_BASE_URL
    } else {
        throw "Dedicated Edge profile location/policy check FAILED; no browser may be launched."
    }
}
```

Konum/ilke ön kontrolü başarılı olmadan Edge açmayın veya SSO girişi yapmayın. Ön kontrol repo kökü/altı, varsayılan artifact ağacı ve varsa `MERGEN_EVIDENCE_ARTIFACT_DIR` kökünü kanonik yollarla reddeder. Ayrı profilde normal SSO girişini tamamlayın ve uygulamanın açıldığını doğrulayın. `edge://version` içindeki Profile path değerinin seçilen `BrowserUxSmoke` dizininin altında olduğunu doğrulayın; farklıysa testi durdurun. Zorunlu `UserDataDir` ilkesi varsa koşucu Edge açmadan durur; ilkeyi veya varsayılan profili değiştirmeyin. Sonra **bu profile ait Edge sürecinden tamamen çıkın**: tüm pencereleri ve varsa bildirim alanındaki arka plan Edge oturumunu kapatın. Görev Yöneticisi komut satırı sütununda bu `--user-data-dir` ile çalışan süreç kalmadığını doğrulayın; diğer profillerin süreçlerini sonlandırmayın. Yalnız son pencerenin kapanması, arka plan modu açıkken yeterli değildir. Profil repo/artifact dışında kalmalıdır. Token/cookie okunmaz, kopyalanmaz veya enjekte edilmez. Oturum geçerliyse bu hazırlığı her seferinde tekrarlamak gerekmez; SSO sayfasında kalan smoke başarısızdır.

## Yalnız browser UX smoke — hızlı kontrol

Aynı Window 2'de:

```powershell
& $rscript tests/scripts/run_vm_browser_ux_smoke.R
if ($LASTEXITCODE -ne 0) { throw "Browser UX smoke FAILED" }
```

Bu komut yalnız browser UX smoke çalıştırır. Yerel ön kontrol `http://127.0.0.1:8009/<per-run-prefix>/ux-smoke.html` üzerindedir; headless Edge ise onaylı runtime base URL + aynı önek + `/ux-smoke.html?autostart=1` kullanır. Proxy mevcut base altındaki rastgele kaynak yolunu aynı 8009 uygulamasına iletmelidir. HTTP 200, harness kaynağı, SSO yönlendirmesi veya exit 0 kanıt değildir. Başarı yalnız **`OK: rendered #status is UX_SMOKE_DONE:PASS.`** ile bildirilir. Başarısızlıkta sarmalayıcı ham çocuk çıktısını göstermez; yalnız sabit sözlükten oluşan tek bir `UX_SMOKE_FAILURE: <sınıf> rendered=<durum> exit=<kod> [adapter=<aşama>] [win32=<kod>]` satırı yazar (örneğin `browser_launch_failed`, `browser_cleanup_failed`, `browser_timeout`, `browser_exit_nonzero`, `rendered_status_fail`, `rendered_status_missing`, `harness_unavailable`). Bu satır URL, önek, profil yolu, DOM veya stderr içermez; hangi değişmezin bozulduğunu gösterir. Ham DOM/HTTP gövdesi saklanmaz; DOM artifact'ı yalnız doğrulanmış PASS veya sabit başarısızlık özeti içerir. URL/önek, profil yolu ve runtime sırları tanı çıktılarında redakte edilir.

Smoke beklemeleri gerçek geçen süreyi kullanır; sunucudaki Shiny/WebSocket başlangıcı sanal tarayıcı saatiyle hızlandırılmaz. Varsayılan browser süreç sınırı 165 saniye olarak kalır. Başlangıç önkoşulu sağlanmazsa koşu tek açık hata ile durur; bağımlı navigation/quick-action adımları çalıştırılmaz.

## Tam VM evidence gate

Window 1 açıkken, aynı Window 2'de:

VM profili aşağıdaki komutta R başlangıcından **sonra**, yalnız çocuk R oturumunda
seçilir. Böylece `.Renviron` / `Renviron.site` içindeki `MERGEN_EVIDENCE_PROFILE=cloud`
seçimi bu VM koşumunu değiştiremez; ortam dosyaları düzenlenmez, normal `.Rprofile`
ve proje kitaplığı yüklemesi korunur. Çocuk adımların R seçimi de aynı komutta çalışan R oturumunun `R.home('bin')` yolundan türetilir; eski `MERGEN_RSCRIPT_BIN` değeri bu koşumda kullanılmaz.

```powershell
& $rscript -e "Sys.setenv(MERGEN_EVIDENCE_PROFILE='vm', MERGEN_RSCRIPT_BIN=file.path(R.home('bin'), 'Rscript.exe')); source('tests/scripts/run_vm_evidence_gate.R', encoding='UTF-8')" --full
if ($LASTEXITCODE -ne 0) { throw "VM evidence gate FAILED" }
```

`MERGEN_BROWSER_UX_BASE_URL` ayarlıysa gate mevcut `browser_ux_smoke` adımında VM sarmalayıcısını kullanır ve browser zorunludur. `--full`, shell veya `.Renviron` içindeki `MERGEN_EVIDENCE_STEPS` filtresini bu koşum için yok sayar; dosya değiştirilmez. Tam mod ayrıca testthat başlangıç/bitiş aralığını yalnız çocuk oturumunda temizler ve File Store roundtrip/kullanıcı izolasyonu kontrollerini zorunlu açar. İstenen browser adımı uzun testlerden önce çalışır; tam gate öncesinde profil oturumu eskimişse normal SSO girişini yenileyip Edge sürecinden tamamen çıkın. Filtreli geliştirici koşumları `--full` olmadan desteklenir. Normal 13 adım korunur; tam kanıt için **13 passed, 0 failed, 0 skipped** gerekir. URL ayarlı değilse generic/cloud koşucu davranışı korunur.

`UX_SMOKE_DONE:PASS` yalnız geçici smoke sürecinin UX sonucudur; sonradan yeniden başlatılan üretim sürecini doğrulamaz.

## Normal moda dönüş

Window 1'de **Ctrl+C** ile geçici uygulamayı durdurun. Ardından normal launcher'ı kullanın; örneğin aynı repo kökünde:

```powershell
Remove-Item Env:MERGEN_ENABLE_UX_SMOKE,Env:MERGEN_ALLOW_NETWORK_UX_SMOKE,Env:MERGEN_UX_SMOKE_PATH -ErrorAction SilentlyContinue
& .\run_mergen_prod.bat
```

Normal launcher yeniden başladıktan sonra üretim sağlık doğrulamasını `tests/scripts/run_post_deploy_smoke.R` ve çalışan uygulamanın Sistem Durumu paneliyle ayrıca yapın. Normal uygulama geçici smoke yolunu sunmamalıdır.

Normal `.Renviron` yapılandırması `MERGEN_HOST=0.0.0.0`, `MERGEN_PORT=8009` olarak kalır; smoke opt-in/önek değerlerini `.Renviron` içine **eklemeyin**. Window 2'de çalışma URL'sini/profil seçimini temizleyin (hazırlanmış profil silinmez):

```powershell
Remove-Item Env:MERGEN_BROWSER_UX_BASE_URL,Env:MERGEN_BROWSER_UX_PROFILE_DIR,Env:MERGEN_BROWSER_BIN -ErrorAction SilentlyContinue
```

Zorla sonlandırma sonrası eski handshake varsa ve Window 1 artık çalışmıyorsa yalnız `Join-Path $env:LOCALAPPDATA "MERGEN\BrowserUxSmokeRun"` dizinini silin; hazırlanan `BrowserUxSmoke` profilini silmeyin.
