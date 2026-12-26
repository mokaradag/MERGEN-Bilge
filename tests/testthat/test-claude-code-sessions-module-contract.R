# ==============================================================================
# Dosya Yolu: tests/testthat/test-claude-code-sessions-module-contract.R
# Açıklama: Bilge Yolaç Oturumları sayfasının statik sözleşme testleri:
#           navigasyon sekmeleri, modül UI seçicileri, kaynak/varlık manifest
#           kayıtları, JS hidrasyon işleyicisi, tema-token CSS sözleşmesi ve
#           mevcut çalışma alanı davranışının (Çıktıyı Temizle kalıcı geçmişi
#           SİLMEZ) korunması. Uygulamayı başlatmaz; DB/ağ gerektirmez.
# ==============================================================================

# Windows VM'de UTF-8 sorunlarına dayanıklı bayt-güvenli dosya okuyucu.
.ccs_read_file_text <- function(path) {
  bytes <- readBin(path, what = "raw", n = file.size(path))
  text <- rawToChar(bytes)
  iconv(text, from = "UTF-8", to = "UTF-8", sub = "byte")
}

.ccs_repo_file <- function(...) {
  file.path(resolve_repo_root_for_tests(), ...)
}

# ------------------------------------------------------------------------------
test_that("navigasyon Bilge Yolaç grubunu ve Oturumlar sekmesini içerir", {
  ui_metin <- .ccs_read_file_text(.ccs_repo_file("ui.R"))

  expect_true(grepl('tabName = "claude_code"', ui_metin, fixed = TRUE))
  expect_true(grepl('tabName = "claude_code_sessions"', ui_metin, fixed = TRUE))
  expect_true(grepl('menuSubItem("Çalışma Alanı"', ui_metin, fixed = TRUE))
  expect_true(grepl('menuSubItem("Oturumlar"', ui_metin, fixed = TRUE))
  expect_true(grepl(
    'claudeCodeSessionsUI("claude_code_sessions_module")',
    ui_metin,
    fixed = TRUE
  ))
})

test_that("Oturumlar sayfası UI'si beklenen seçicileri üretir ve id çakışmaz", {
  testthat::skip_if_not_installed("shiny")

  ui_env <- new.env(parent = globalenv())
  suppressMessages(library(shiny))

  source(
    .ccs_repo_file("R", "module_claude_code_sessions_ui.R"),
    encoding = "UTF-8",
    local = ui_env
  )

  html <- as.character(ui_env$claudeCodeSessionsUI("test_ccs"))

  beklenen_idler <- c(
    "test_ccs-new_session",
    "test_ccs-goto_workbench",
    "test_ccs-refresh_sessions",
    "test_ccs-filter_query",
    "test_ccs-filter_status",
    "test_ccs-filter_model",
    "test_ccs-filter_sort",
    # Renkli özet kutuları yerine durum sekmeleri sayıları taşır.
    "test_ccs-count_all",
    "test_ccs-count_resumable",
    "test_ccs-count_failed",
    "test_ccs-count_archived",
    "test_ccs-sessions_list",
    "test_ccs-load_more_ui"
  )

  for (id in beklenen_idler) {
    hedef <- paste0('id="', id, '"')
    expect_identical(
      lengths(regmatches(html, gregexpr(hedef, html, fixed = TRUE))),
      1L,
      info = paste("UI id tam olarak bir kez üretilmelidir:", id)
    )
  }

  expect_true(grepl("claude-code-sessions-container", html, fixed = TRUE))
  expect_true(grepl("Bilge Yolaç Oturumları", html, fixed = TRUE))
  expect_true(grepl("ccs-toolbar", html, fixed = TRUE))
  # Erişilebilirlik: ana eylemler aria-label taşır.
  expect_true(grepl('aria-label="Yeni oturum başlat"', html, fixed = TRUE))
  # Durum süzgeci yerel radyo grubudur ("Tümü" her zaman seçilebilir) ve
  # sekmeler Türkçe etiketlerle altı görünümü sunar.
  expect_true(grepl('role="radiogroup"', html, fixed = TRUE))
  expect_true(grepl("mb-segmented ccs-status-tabs", html, fixed = TRUE))
  for (etiket in c("Tümü", "Devam edilebilir", "Tamamlandı", "Durduruldu", "Başarısız", "Arşiv")) {
    expect_true(grepl(paste0("<span>", etiket, "</span>"), html, fixed = TRUE), info = etiket)
  }
  for (deger in c('value=""', 'value="resumable"', 'value="completed"', 'value="stopped"', 'value="failed"', 'value="archived"')) {
    expect_true(grepl(deger, html, fixed = TRUE), info = deger)
  }
  # Eski renkli özet kutuları ve "Claude Code tarzı" tanıtım satırı yoktur.
  expect_false(grepl("ccs-metric", html, fixed = TRUE))
  expect_false(grepl("ccs-hero", html, fixed = TRUE))
})

test_that("oturum satırı üreticisi XSS kaçışlaması ve eylem girişleri içerir", {
  testthat::skip_if_not_installed("shiny")

  ui_env <- new.env(parent = globalenv())
  suppressMessages(library(shiny))
  source(
    .ccs_repo_file("R", "module_claude_code_sessions_ui.R"),
    encoding = "UTF-8",
    local = ui_env
  )

  satir <- list(
    ClaudeSessionRecordID = 12L,
    SessionTitle = "Başlık <script>alert(1)</script>",
    Workdir = "C:\\kurum\\Satış <b>Analizi",
    SourceWorkdir = "C:\\kurum\\Satış <b>Analizi",
    LastPrompt = "son komut <img src=x onerror=alert(1)>",
    ModelUsed = "m1",
    RuntimeModel = "m1-rt",
    ClaudeCliSessionID = "cli-1",
    Status = "completed",
    RunCount = 3L,
    FailedRunCount = 0L,
    RunsWithFiles = 1L,
    IsDeleted = 0L,
    CreatedAt = "2026-07-01 10:00:00",
    LastRunAt = "2026-07-01 11:00:00"
  )

  kart <- as.character(ui_env$ccs_session_row(satir, ns = shiny::NS("test_ccs")))

  # XSS sınırı: kullanıcı-kontrollü metinler kaçışlanır (ham etiket kalmaz;
  # kaçışlanmış inert metin görünür kalabilir).
  expect_false(grepl("<script>", kart, fixed = TRUE))
  expect_false(grepl("<b>", kart, fixed = TRUE))
  expect_true(grepl("&lt;script&gt;", kart, fixed = TRUE))
  # Son komut önizlemesi satırda gösterilmez (sade satır); yalnız detayda.
  expect_false(grepl("onerror", kart, fixed = TRUE))

  # Aynı adlı klasörlerin üst dizinleri de görünür, dosya sayısı korunur.
  expect_true(grepl("1 dosyalı", kart, fixed = TRUE))
  expect_true(grepl("<span>C:\\kurum\\Satış &lt;b&gt;Analizi</span>", kart, fixed = TRUE))
  for (yol in c("C:/a/b/Proje/", "/srv/veri", "D:/A/app", "D:/B/app")) {
    ornek <- satir
    ornek$SourceWorkdir <- NA_character_
    ornek$Workdir <- yol
    satir_html <- as.character(ui_env$ccs_session_row(ornek, ns = shiny::NS("test_ccs")))
    expect_true(grepl(paste0("<span>", yol, "</span>"), satir_html, fixed = TRUE))
  }
  ornek$Workdir <- NA_character_
  expect_false(grepl("ccs-row-folder", as.character(ui_env$ccs_session_row(ornek, ns = shiny::NS("test_ccs")))))

  # Satır klavye odağı almaz (iç içe etkileşim yok); klavye yolu düğmelerdir.
  expect_false(grepl("tabindex", kart, fixed = TRUE))
  expect_true(grepl('role="listitem"', kart, fixed = TRUE))

  # Eylemler Shiny.setInputValue ile modül girişlerine bağlanır.
  expect_true(grepl("test_ccs-session_open", kart, fixed = TRUE))
  expect_true(grepl("test_ccs-session_resume", kart, fixed = TRUE))
  expect_true(grepl("test_ccs-session_archive", kart, fixed = TRUE))
  expect_true(grepl('data-record-id="12"', kart, fixed = TRUE))

  # Durum noktası + etiket; devam edilebilirlik devam düğmesinin ipucundadır.
  expect_true(grepl("ccs-status ccs-badge-success", kart, fixed = TRUE))
  expect_true(grepl("Tamamlandı", kart, fixed = TRUE))
  expect_true(grepl("Devam edilebilir", kart, fixed = TRUE))
  # Arşivleme seyrek eylem olarak "Diğer eylemler" menüsündedir.
  expect_true(grepl("ccs-row-more", kart, fixed = TRUE))
  expect_true(grepl("Diğer eylemler", kart, fixed = TRUE))

  # Normal (arşivlenmemiş) kartta geri yükle / kalıcı sil eylemleri bulunmaz.
  expect_false(grepl("session_restore", kart, fixed = TRUE))
  expect_false(grepl("session_delete", kart, fixed = TRUE))

  # CLI kimliği yoksa düğme yalnız geçmişin yükleneceğini bildirir.
  satir$ClaudeCliSessionID <- NA_character_
  gecmis <- as.character(ui_env$ccs_session_row(satir, ns = shiny::NS("test_ccs")))
  expect_true(grepl('class="sr-only">Geçmişi yükle', gecmis, fixed = TRUE))
  # Arşivde yalnız geri yükleme ve kalıcı silme eylemleri kalır.
  satir$IsDeleted <- 1L
  arsiv_kart <- as.character(ui_env$ccs_session_row(satir, ns = shiny::NS("test_ccs")))
  expect_true(grepl("Arşivlendi", arsiv_kart, fixed = TRUE))
  expect_false(grepl("session_resume", arsiv_kart, fixed = TRUE))
  expect_false(grepl("session_archive", arsiv_kart, fixed = TRUE))
  expect_true(grepl("test_ccs-session_restore", arsiv_kart, fixed = TRUE))
  expect_true(grepl("test_ccs-session_delete", arsiv_kart, fixed = TRUE))
  expect_true(grepl("Geri Yükle", arsiv_kart, fixed = TRUE))
  expect_true(grepl("Kalıcı Sil", arsiv_kart, fixed = TRUE))
})

test_that("durum rozeti ve göreli zaman yardımcıları doğru eşleşir", {
  testthat::skip_if_not_installed("shiny")

  ui_env <- new.env(parent = globalenv())
  suppressMessages(library(shiny))
  source(
    .ccs_repo_file("R", "module_claude_code_sessions_ui.R"),
    encoding = "UTF-8",
    local = ui_env
  )

  expect_identical(ui_env$ccs_status_badge_info("completed")$label, "Tamamlandı")
  expect_identical(ui_env$ccs_status_badge_info("failed")$class, "ccs-badge-danger")
  expect_identical(ui_env$ccs_status_badge_info("stopped")$label, "Durduruldu")
  expect_identical(
    ui_env$ccs_status_badge_info("completed", is_deleted = TRUE)$label,
    "Arşivlendi"
  )
  expect_identical(ui_env$ccs_status_badge_info("bilinmeyen")$class, "ccs-badge-muted")

  simdi <- as.POSIXct("2026-07-01 12:00:00", tz = "Europe/Istanbul")
  expect_identical(
    ui_env$ccs_time_label(as.POSIXct("2026-07-01 11:59:40", tz = "Europe/Istanbul"), now = simdi),
    "az önce"
  )
  expect_identical(
    ui_env$ccs_time_label(as.POSIXct("2026-07-01 11:30:00", tz = "Europe/Istanbul"), now = simdi),
    "30 dk önce"
  )
  expect_identical(
    ui_env$ccs_time_label(as.POSIXct("2026-07-01 08:00:00", tz = "Europe/Istanbul"), now = simdi),
    "4 sa önce"
  )
  expect_identical(ui_env$ccs_time_label(NA), "-")
})

test_that("kaynak manifesti yeni oturum katmanı dosyalarını doğru sırada içerir", {
  yeni_dosyalar <- c(
    "R/helpers_db_claude_code_session_queries.R",
    "R/helpers_db_claude_code_sessions.R",
    "R/helpers_claude_code_session_persistence.R",
    "R/helpers_claude_code_workbench_session_api.R",
    "R/module_claude_code_sessions_ui.R",
    "R/module_claude_code_sessions.R"
  )

  for (dosya in yeni_dosyalar) {
    expect_source_manifest_contains_for_tests(dosya)
    expect_true(
      file.exists(.ccs_repo_file(dosya)),
      info = paste("Manifest dosyası repoda yok:", dosya)
    )
  }

  # Kritik yükleme sırası: saf sorgular -> DB orkestrasyonu -> persist köprüsü
  # -> Oturumlar UI -> Oturumlar server -> ana çalışma alanı modülü.
  expect_source_manifest_order_for_tests(c(
    "R/helpers_db_claude_code_session_queries.R",
    "R/helpers_db_claude_code_sessions.R",
    "R/helpers_claude_code_session_persistence.R",
    "R/helpers_claude_code_workbench_session_api.R",
    "R/module_claude_code_sessions_ui.R",
    "R/module_claude_code_sessions.R",
    "R/module_claude_code.R"
  ))
})

test_that("varlık manifesti ve bölge haritası yeni CSS/JS dosyalarını içerir", {
  manifest_metin <- .ccs_read_file_text(.ccs_repo_file("R", "config_ui_assets.R"))
  zones_metin <- .ccs_read_file_text(.ccs_repo_file("R", "config_ui_asset_zones.R"))

  expect_true(grepl("css/claude_code_sessions.css", manifest_metin, fixed = TRUE))
  expect_true(grepl("js/claude_code_sessions.js", manifest_metin, fixed = TRUE))

  # Sıra kuralı: hidrasyon köprüsü claude_code.js'ten sonra yüklenir.
  expect_true(grepl(
    'c("js/claude_code.js", "js/claude_code_sessions.js")',
    manifest_metin,
    fixed = TRUE
  ))
  expect_true(grepl(
    'c("css/claude_code_plugins.css", "css/claude_code_sessions.css")',
    manifest_metin,
    fixed = TRUE
  ))

  expect_true(grepl("css/claude_code_sessions.css", zones_metin, fixed = TRUE))
  expect_true(grepl("js/claude_code_sessions.js", zones_metin, fixed = TRUE))

  expect_true(file.exists(.ccs_repo_file("www", "css", "claude_code_sessions.css")))
  expect_true(file.exists(.ccs_repo_file("www", "js", "claude_code_sessions.js")))
})

test_that("hidrasyon JS işleyicisi mevcut ve güvenli render yolunu kullanır", {
  sessions_js <- .ccs_read_file_text(.ccs_repo_file("www", "js", "claude_code_sessions.js"))
  claude_js <- .ccs_read_file_text(.ccs_repo_file("www", "js", "claude_code.js"))

  expect_true(grepl(
    "Shiny.addCustomMessageHandler('cc-hydrate-session'",
    sessions_js,
    fixed = TRUE
  ))

  # Mesaj görünümü tek kaynaktan: claude_code.js köprüsü kullanılır.
  expect_true(grepl("window.MergenClaudeCode.addMessage", sessions_js, fixed = TRUE))
  expect_true(grepl("window.MergenClaudeCode.addMessage = addMessage", claude_js, fixed = TRUE))

  # Köprü yoksa yedek yol inert kalır (innerHTML değil textContent).
  expect_true(grepl("textContent", sessions_js, fixed = TRUE))

  # Aynı mesaj işleyici manifest JS'lerinde ikinci kez kayıt edilmez.
  js_dizini <- .ccs_repo_file("www", "js")
  tum_js <- list.files(js_dizini, pattern = "\\.js$", full.names = TRUE)
  kayit_sayisi <- 0L
  for (dosya in tum_js) {
    metin <- .ccs_read_file_text(dosya)
    if (grepl("addCustomMessageHandler('cc-hydrate-session'", metin, fixed = TRUE)) {
      kayit_sayisi <- kayit_sayisi + 1L
    }
  }
  expect_identical(kayit_sayisi, 1L)
})

test_that("Oturumlar CSS'i tema token'larını kullanır; koyu-sabit yüzey içermez", {
  css_metin <- .ccs_read_file_text(.ccs_repo_file("www", "css", "claude_code_sessions.css"))

  beklenen_tokenlar <- c(
    "var(--color-bg)",
    "var(--color-surface)",
    "var(--color-surface-2)",
    "var(--color-text)",
    "var(--color-muted)",
    "var(--color-border)",
    "var(--color-selection-ink)",
    "var(--color-success)",
    "var(--color-danger)",
    "var(--shadow-card)"
  )
  for (token in beklenen_tokenlar) {
    expect_true(
      grepl(token, css_metin, fixed = TRUE),
      info = paste("CSS token bekleniyor:", token)
    )
  }

  # Koyu temaya sabitlenmiş yüzey renkleri kullanılmamalıdır.
  koyu_sabitler <- c("#0f0f0f", "#141414", "#1a1a1a", "#1f1f1f", "#242424")
  for (renk in koyu_sabitler) {
    expect_false(
      grepl(renk, css_metin, fixed = TRUE, ignore.case = FALSE),
      info = paste("Koyu-sabit yüzey rengi kullanılmamalı:", renk)
    )
  }

  # Hareket azaltma tercihi desteklenir; yatay taşma engellenir.
  expect_true(grepl("prefers-reduced-motion", css_metin, fixed = TRUE))
  expect_true(grepl("overflow-x: hidden", css_metin, fixed = TRUE))
})

test_that("çalışma alanı runtime'ı kalıcı oturum köprüsünü doğru kullanır", {
  modul <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code.R"))
  api <- .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_workbench_session_api.R"))
  poll <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_stream_poll.R"))
  setup <- .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_server_setup.R"))
  wiring <- .ccs_read_file_text(.ccs_repo_file("R", "server_module_wiring.R"))
  kopru <- .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_session_persistence.R"))

  # rv kalıcı oturum alanları ve çalıştırma öncesi oturum başlatma
  expect_true(grepl("claude_session_record_id = NULL", modul, fixed = TRUE))
  expect_true(grepl("claude_session_persistence_available = NULL", modul, fixed = TRUE))
  # Hazırlık arka plana taşındığı için oturum başlatma dispatch helper'ında
  # (hazırlık tamamlandıktan sonra) yapılır.
  dispatch <- .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_run_dispatch.R"))
  expect_true(grepl("cc_persist_session_begin(", dispatch, fixed = TRUE))
  expect_true(grepl("cc_create_workbench_session_api(", modul, fixed = TRUE))
  expect_true(grepl("load_persisted_session", modul, fixed = TRUE))
  expect_true(grepl("start_new_session", modul, fixed = TRUE))
  expect_true(grepl("open_sessions_page", modul, fixed = TRUE))

  # Hidrasyon mesajı ve resume güvenlik akışı workbench oturum API'sinde
  expect_true(grepl("cc-hydrate-session", api, fixed = TRUE))
  expect_true(grepl("cc_session_hydration_plan(", api, fixed = TRUE))
  expect_true(grepl("suppress_workdir_reset_once", api, fixed = TRUE))

  # Sohbet başlıkları (gönderen adı / karakter adı) geri yüklenir: hidrasyon
  # mesajı bu alanları taşır ve claude_code.js addMessage köprüsü başlıkları
  # (cc-message-header) tek kaynaktan üretir.
  expect_true(grepl("senderName = kullanici_adi()", api, fixed = TRUE))
  expect_true(grepl("characterName = karakter$display_name", api, fixed = TRUE))
  claude_js <- .ccs_read_file_text(.ccs_repo_file("www", "js", "claude_code.js"))
  expect_true(grepl("cc-message-header", claude_js, fixed = TRUE))
  expect_true(grepl("cc-message-sender", claude_js, fixed = TRUE))

  # Akış tamamlanınca başarılı VE başarısız çalıştırmalar kalıcılaştırılır.
  # Çalıştırma sonrası sonlandırma completion helper'ına taşındı; zaman aşımı
  # ve durdurma poll gözlemcisinde kalır.
  # Raporlama + worker gönderimi ayrı dosyaya taşındı (cırcır bölmesi); terminal
  # yolların TAMAMI iki dosyanın birleşiminde denetlenir.
  completion <- paste(
    .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_run_completion.R")),
    .ccs_read_file_text(.ccs_repo_file("R", "helpers_claude_code_run_output_dispatch.R")),
    sep = "\n"
  )
  expect_true(grepl('status = "completed"', completion, fixed = TRUE))
  expect_true(grepl('status = "failed"', completion, fixed = TRUE))
  expect_true(grepl('status = "failed"', poll, fixed = TRUE))
  expect_true(grepl('status = "stopped"', poll, fixed = TRUE))
  expect_identical(
    lengths(regmatches(poll, gregexpr("cc_persist_run_result(", poll, fixed = TRUE))),
    2L
  )
  # Completion helper'ında BEŞ terminal yol kalıcılaştırma yapar:
  #   1) cc_report_output_sync_failure       (kaynak dizine aktarım hatası)
  #   2) cc_report_output_scan_truncation    (çalıştırma sonrası tarama eksik)
  #   3) cc_report_output_processing_failure (çıktı worker'ı reddetti)
  #   4) cc_finish_streaming_run             (başarılı çalıştırma)
  #   5) cc_finish_streaming_run             (hata kodlu çalıştırma)
  # Sessizce "Tamamlandı" gösterilen bir terminal yol kalmamalıdır.
  expect_identical(
    lengths(regmatches(completion, gregexpr("cc_persist_run_result(", completion, fixed = TRUE))),
    5L
  )
  expect_true(grepl("cc_report_output_scan_truncation", completion, fixed = TRUE))
  expect_true(grepl("cc_report_output_sync_failure", completion, fixed = TRUE))
  expect_true(grepl("cc_report_output_processing_failure", completion, fixed = TRUE))

  # Çıktıyı Temizle / model / workdir değişimi yalnızca bağı koparır;
  # kalıcı geçmişi SİLMEZ.
  expect_true(grepl("cc_persist_detach_session", setup, fixed = TRUE))
  expect_false(grepl("cc_db_soft_delete_session", setup, fixed = TRUE))
  expect_true(grepl("suppress_workdir_reset_once", setup, fixed = TRUE))

  # Detach yardımcısı silme çağrısı içermez.
  expect_false(grepl("soft_delete", kopru, fixed = TRUE))
  expect_false(grepl("DELETE", kopru, fixed = TRUE))

  # Wiring: Oturumlar modülü bağlanır ve çalışma alanı dönüş değeri aktarılır.
  expect_true(grepl(
    "claude_code_sessions_server_fn = claudeCodeSessionsServer",
    wiring,
    fixed = TRUE
  ))
  expect_true(grepl('"claude_code_sessions_module"', wiring, fixed = TRUE))
  expect_true(grepl("workbench = claude_code_workbench", wiring, fixed = TRUE))
})

test_that("Oturumlar sunucu modülü stub DB ile liste ve sekme sayılarını render eder", {
  testthat::skip_if_not_installed("shiny")

  suppressMessages(library(shiny))
  repo_root <- resolve_repo_root_for_tests()

  test_env <- new.env(parent = globalenv())
  source(file.path(repo_root, "R", "module_claude_code_sessions_ui.R"),
         encoding = "UTF-8", local = test_env)
  source(file.path(repo_root, "R", "module_claude_code_sessions.R"),
         encoding = "UTF-8", local = test_env)

  # Modülün aradığı runtime bağımlılıkları test ortamında stub'lanır.
  test_env$SSO_ENABLED <- FALSE
  test_env$`%||%` <- function(a, b) if (is.null(a)) b else a
  test_env$cc_create_dir_refresh_guard <- function() {
    sayac <- 0L
    list(
      next_id = function() { sayac <<- sayac + 1L; sayac },
      is_latest = function(id) identical(id, sayac)
    )
  }
  test_env$kimlik <- list(ok = TRUE, user_id = 7L)
  test_env$cc_require_ready_user_id <- function(...) test_env$kimlik
  test_env$mergen_session_on_owner_change <- function(session, fn) {
    session$userData$sahip_degisti <- fn
    function() invisible(NULL)
  }
  baglanti <- new.env()
  test_env$with_db_transaction <- function(fn) {
    baglanti$sayildi <- FALSE
    fn(baglanti)
  }
  test_env$cc_db_claude_tables_available <- function(...) TRUE
  test_env$cc_db_load_session <- function(...) NULL
  test_env$cc_db_soft_delete_session <- function(...) TRUE
  test_env$.cc_db_session_candidates <- function(conn, ...) {
    stopifnot(identical(conn, baglanti))
    data.frame(ClaudeSessionRecordID = "1", SourceWorkdir = "C:/proje",
               ClaudeCliSessionID = "cli-1", Workdir = "C:/proje", RuntimeWorkdir = "")
  }
  test_env$cc_session_eligible_ids <- function(...) list(ids = "1", ag = data.frame())
  test_env$cc_session_hydration_plan <- function(...) list(resume = list(ok = FALSE))
  test_env$cc_db_list_sessions <- function(conn, with_counts, ...) {
    stopifnot(identical(conn, baglanti), isTRUE(with_counts))
    data.frame(
      Tumu = 1L, DevamEdilebilir = 1L, Basarisiz = 0L, Arsiv = 0L, Eslesme = 1L, Devam = 1L,
      ClaudeSessionRecordID = 1L, UserID = 7L, ClaudeCliSessionID = "cli-1",
      SessionTitle = "Türkçe oturum başlığı", Workdir = "C:/proje",
      SourceWorkdir = "C:/proje", RuntimeWorkdir = "", ModelUsed = "m1",
      RuntimeModel = "m1", CharacterID = "emre", Status = "completed",
      CreatedAt = "2026-07-01 10:00:00", LastRunAt = "2026-07-01 11:00:00",
      IsDeleted = 0L, RunCount = 2L, FailedRunCount = 0L, RunsWithFiles = 1L,
      AdaySayisi = 1L, stringsAsFactors = FALSE
    )
  }

  # Modül fonksiyonunun ortamını stub'lu test ortamına bağla.
  server_fn <- test_env$claudeCodeSessionsServer
  environment(server_fn) <- test_env

  shiny::testServer(
    server_fn,
    args = list(current_user_id = function() 7L),
    {
      session$setInputs(
        filter_query = "",
        filter_status = "",
        filter_model = "",
        filter_sort = "last_activity"
      )

      session$returned$refresh("test")
      session$flushReact()

      # Tüm doğrulamalar testServer bloğu İÇİNDE yapılır (oturum yıkımı
      # sonrası reaktif erişim hatasına karşı Windows/CI güvenli desen).
      testthat::expect_identical(nrow(rv$sessions), 1L)

      liste <- output$sessions_list
      liste_html <- if (is.list(liste) && !is.null(liste$html)) {
        as.character(liste$html)
      } else {
        as.character(liste)
      }
      testthat::expect_true(grepl("ccs-session-row", liste_html, fixed = TRUE))
      testthat::expect_true(grepl("ccs-list-head", liste_html, fixed = TRUE))
      testthat::expect_true(grepl("Türkçe oturum başlığı", liste_html, fixed = TRUE))

      # Durum sekmesi sayıları toplu sayım sonucundan gelir.
      testthat::expect_identical(output$count_all, "1")
      testthat::expect_identical(output$count_resumable, "1")
      testthat::expect_identical(output$count_failed, "0")
      oku <- test_env$cc_db_list_sessions
      test_env$cc_db_list_sessions <- function(conn, with_counts, ...) {
        if (with_counts) {
          conn$sayildi <- TRUE
          stop("sayaç işlemi bozdu")
        }
        stopifnot(!conn$sayildi)
        data.frame(ClaudeSessionRecordID = 2L, UserID = 7L, ModelUsed = "m2")
      }
      session$returned$refresh("test")
      testthat::expect_identical(rv$sessions$ClaudeSessionRecordID, 2L)
      testthat::expect_null(rv$counts)
      test_env$cc_db_list_sessions <- function(...) stop("liste de okunamadı")
      session$returned$refresh("test")
      testthat::expect_null(rv$sessions)
      test_env$cc_db_list_sessions <- oku
      session$userData$sahip_degisti("sahip_degisti")
      session$flushReact()
      testthat::expect_identical(output$count_all, "")
      testthat::expect_null(rv$sessions)
      testthat::expect_length(rv$known_models, 0L)

      session$returned$refresh("test")
      session$flushReact()
      testthat::expect_identical(output$count_all, "1")
      # İşçi beklerken önceki sekmenin satırı kalmaz. Eski işçinin yanıtı
      # veya son işin kesilmesi yeni sayfanın geçmişini değiştiremez.
      test_env$.cc_db_session_candidates <- function(...) data.frame(
        ClaudeSessionRecordID = "1", SourceWorkdir = "//sunucu/dizin",
        ClaudeCliSessionID = "cli-1", Workdir = "", RuntimeWorkdir = "")
      test_env$cc_runtime_limit <- function(...) 5
      test_env$cc_session_eligible_ids <- function(...) NULL
      test_env$cc_db_list_sessions <- function(with_counts, ...) {
        if (with_counts) stop("Eski sorgu tamamlanmamalı")
        data.frame(ClaudeSessionRecordID = 9L, Devam = 0L, ModelUsed = "m1")
      }
      isler <- list()
      test_env$tracked_future_promise <- function(...) promises::promise(function(resolve, reject) {
        isler[[length(isler) + 1L]] <<- list(bitir = resolve, durdur = reject)
      })
      session$returned$refresh("test")
      expect_identical(rv$sessions$ClaudeSessionRecordID, 9L)
      session$returned$refresh("test")
      test_env$cc_db_load_session <- function(session_record_id, ...) {
        list(session = list(ClaudeSessionRecordID = session_record_id, IsDeleted = 0L, SessionTitle = "Deneme"))
      }
      test_env$cc_session_hydration_plan <- function(record, verified_network, ...) {
        uygun <- record$session$ClaudeSessionRecordID %in% verified_network$ClaudeSessionRecordID
        list(resume = list(ok = uygun), workdir_restore = if (uygun) "//sunucu/dizin")
      }
      session$setInputs(session_open = "1")
      expect_match(output$detail_note$html, "doğrulanıyor")
      expect_match(output$detail_label$html, "Geçmişi Yükle")
      isler[[1]]$bitir(list(ids = "1", ag = data.frame(ClaudeSessionRecordID = "1")))
      for (i in 1:5) later::run_now(0)
      expect_true(rv$checking)
      isler[[2]]$durdur(simpleError("Süre aşıldı"))
      for (i in 1:5) later::run_now(0)
      expect_false(rv$checking)
      session$flushReact()
      expect_match(output$detail_note$html, "doğrulanamadı")
      expect_match(output$detail_label$html, "Geçmişi Yükle")
      expect_identical(rv$sessions$Devam, 0L)
      expect_equal(nrow(rv$verified_network), 0L)

      # Geçmişin salt okunur yedeği başarısız işlemden devam yetkisi çıkarmaz.
      islem <- test_env$with_db_transaction
      test_env$with_db_transaction <- function(fn) {
        fn(baglanti)
        stop("Okuma işlemi tamamlanamadı")
      }
      session$returned$refresh("test")
      expect_identical(rv$sessions$ClaudeSessionRecordID, 9L)
      expect_identical(rv$sessions$Devam, 0L)
      expect_equal(nrow(rv$verified_network), 0L)
      test_env$with_db_transaction <- islem
      # İlk okuma boşken son işlemde yeni kayıt görülürse yalnız bir kez yenile.
      aday_oku <- test_env$.cc_db_session_candidates
      okuma <- 0L
      test_env$.cc_db_session_candidates <- function(...) {
        okuma <<- okuma + 1L
        if (okuma == 1L) aday_oku()[0, ] else aday_oku()
      }
      test_env$cc_db_list_sessions <- function(with_counts, ...) {
        if (with_counts) return(transform(oku(baglanti, TRUE), SourceWorkdir = "//sunucu/dizin", Workdir = ""))
        data.frame(ClaudeSessionRecordID = "1", Devam = 0L, ModelUsed = "m1")
      }
      session$returned$refresh("test")
      expect_equal(okuma, 3L)
      rv$detail_record_id <- "1"
      rv$detail_network <- data.frame()
      isler[[3]]$bitir(list(ids = "1", ag = aday_oku()))
      for (i in 1:5) later::run_now(0)
      expect_identical(rv$detail_network, aday_oku())
      session$flushReact()
      expect_match(output$detail_note$html, "devam edilebilir")
      expect_match(output$detail_label$html, "Devam Et")
      session$setInputs(session_open = "2")
      expect_match(output$detail_label$html, "Geçmişi Yükle")
      # Aday okumasından sonraki ekleme, sayfanın dışında da olsa sayaçları geçersiz kılar.
      test_env$.cc_db_session_candidates <- aday_oku
      test_env$cc_db_list_sessions <- function(with_counts, ...) {
        transform(oku(baglanti, TRUE), AdaySayisi = if (with_counts) 2L else 1L,
                  SourceWorkdir = "//sunucu/dizin", Workdir = "", Devam = 0L)
      }
      session$returned$refresh("test")
      isler[[length(isler)]]$bitir(list(ids = "1", ag = aday_oku()))
      for (i in 1:5) later::run_now(0)
      expect_true(rv$checking)
      expect_null(rv$counts)
      # CLI kimliği olmayan yeni veya taşınmış proje için de kanıtı yeniden al.
      test_env$.cc_db_session_candidates <- function(...) aday_oku()[0, ]
      for (yeni in c(TRUE, FALSE)) {
        test_env$cc_db_list_sessions <- function(with_counts, ...) {
          transform(oku(baglanti, TRUE), AdaySayisi = 0L, Devam = 0L, ClaudeCliSessionID = NA_character_,
                    ClaudeSessionRecordID = if (with_counts && yeni) 42L else 41L,
                    SourceWorkdir = if (with_counts) "//sunucu/yeni" else "//sunucu/eski")
        }
        session$returned$refresh("test")
        isler[[length(isler)]]$bitir(list(ids = character(), ag = data.frame()))
        for (i in 1:5) later::run_now(0)
        expect_true(rv$checking)
        expect_null(rv$counts)
        expect_identical(rv$sessions$SourceWorkdir, "//sunucu/eski")
      }
      test_env$.cc_db_session_candidates <- aday_oku
      session$setInputs(filter_status = "resumable")
      session$returned$refresh("test")
      expect_true(rv$checking)
      isler[[length(isler)]]$durdur(simpleError("Süre aşıldı"))
      for (i in 1:5) later::run_now(0)
      session$flushReact()
      expect_match(output$sessions_list$html, "doğrulanamadı")
      expect_null(rv$sessions)
      session$returned$refresh("test")
      test_env$cc_db_list_sessions <- function(...) data.frame(Eslesme = integer())
      isler[[length(isler)]]$bitir(list(ids = character(), ag = data.frame()))
      for (i in 1:5) later::run_now(0)
      session$flushReact()
      expect_match(output$sessions_list$html, "oturum bulunamadı")
      expect_equal(nrow(rv$sessions), 0L)
      test_env$kimlik <- list(ok = FALSE)
      session$returned$refresh("test")
      session$flushReact()
      testthat::expect_true(rv$auth_pending)
      testthat::expect_null(rv$sessions)
      testthat::expect_identical(output$count_all, "")
      testthat::expect_identical(output$count_resumable, "")
      testthat::expect_identical(output$count_failed, "")
      testthat::expect_identical(output$count_archived, "")
    }
  )
})

test_that("DB oturum katmanı parametreli SQL ve merkez encoding yolunu kullanır", {
  db_metin <- .ccs_read_file_text(.ccs_repo_file("R", "helpers_db_claude_code_sessions.R"))
  # Arşiv geri yükleme + KALICI silme yaşam döngüsü ayrı dosyadadır (ratchet).
  lifecycle_metin <- .ccs_read_file_text(
    .ccs_repo_file("R", "helpers_db_claude_code_session_lifecycle.R")
  )

  expect_true(grepl("normalize_db_params", db_metin, fixed = TRUE))
  expect_true(grepl("normalize_db_visible_value", db_metin, fixed = TRUE))
  expect_true(grepl("normalize_db_technical_value", db_metin, fixed = TRUE))

  # Arşivleme (yumuşak silme) IsDeleted bayrağını kullanır (orkestrasyon
  # dosyası); arşivden çıkarma (geri yükleme) simetriktir (yaşam döngüsü
  # dosyası, IsDeleted = 0).
  expect_true(grepl("SET IsDeleted = 1", db_metin, fixed = TRUE))
  expect_true(grepl("SET IsDeleted = 0", lifecycle_metin, fixed = TRUE))
  expect_true(grepl("cc_db_restore_session", lifecycle_metin, fixed = TRUE))
  expect_true(grepl("normalize_db_params", lifecycle_metin, fixed = TRUE))

  # Kalıcı silme DESTEKLENİR ancak yalnızca kullanıcı-izole (sahiplik
  # doğrulaması + UserID ile sınırlı DELETE) yapılır. Oturum silme ifadesi
  # her zaman UserID = ? filtresi taşır; kapsamsız/toplu silme bulunmaz.
  expect_true(grepl("cc_db_hard_delete_session", lifecycle_metin, fixed = TRUE))
  expect_true(grepl(
    "DELETE FROM MB_ClaudeCode_Sessions",
    lifecycle_metin, fixed = TRUE
  ))
  expect_false(grepl(
    "DELETE FROM MB_ClaudeCode_Sessions WHERE UserID",
    lifecycle_metin, fixed = TRUE
  ))
  # Oturum silmenin kullanıcı-izole olduğunu doğrula (UserID kısıtı mevcut).
  expect_true(grepl(
    "WHERE ClaudeSessionRecordID = ? AND UserID = ?",
    lifecycle_metin, fixed = TRUE
  ))

  # KALICI silme, oturumun ürettiği indirilebilir dosyaları da (yalnızca
  # indirme kökü altında, kök-içi kontrol ile) kaldırır (Codex P2 veri
  # saklama sızıntısı düzeltmesi).
  expect_true(grepl(".cc_lifecycle_remove_download_files", lifecycle_metin, fixed = TRUE))
  expect_true(grepl("cc_policy_path_inside_roots", lifecycle_metin, fixed = TRUE))

  # Kurulum betiği repoda mevcut ve yıkıcı ifade içermiyor.
  sql_yolu <- .ccs_repo_file("docs", "sql", "2026-07-bilge-yolac-sessions.sql")
  expect_true(file.exists(sql_yolu))
  sql_metin <- chartr("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", .ccs_read_file_text(sql_yolu))
  expect_false(grepl("DROP TABLE", sql_metin, fixed = TRUE))
  expect_false(grepl("TRUNCATE", sql_metin, fixed = TRUE))
  expect_false(grepl("DELETE FROM", sql_metin, fixed = TRUE))
  expect_true(grepl("MB_CLAUDECODE_SESSIONS", sql_metin, fixed = TRUE))
  expect_true(grepl("MB_CLAUDECODE_RUNS", sql_metin, fixed = TRUE))
})

test_that("Oturumlar filtreleri 'Tümü' seçeneğini kalıcı kılar (yerel select + birikimli model)", {
  ui_metin <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_sessions_ui.R"))
  server_metin <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_sessions.R"))

  # Model ve Sıralama yerel <select> kullanır (selectize = FALSE); Durum ise
  # yerel radyo grubudur. Boş değerli "Tümü" / "Tüm modeller" seçimi sonrası da
  # erişilebilir kalır (selectize placeholder davranışı devre dışı).
  expect_gte(
    lengths(regmatches(ui_metin, gregexpr("selectize = FALSE", ui_metin, fixed = TRUE))),
    2L
  )
  expect_true(grepl("radioButtons(", ui_metin, fixed = TRUE))

  # Model açılır listesi birikimli (kararlı) tutulur; "Tüm modeller" her
  # yenilemede yeniden eklenir ve önceki modeller korunur.
  expect_true(grepl("known_models", server_metin, fixed = TRUE))
  expect_true(grepl('"Tüm modeller" = ""', server_metin, fixed = TRUE))
})

test_that("Oturumlar sunucu modülü arşivden çıkarma ve kalıcı silme akışlarını bağlar", {
  server_metin <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_sessions.R"))

  # Arşivden çıkarma (geri yükleme) onay gerektirmez.
  expect_true(grepl("input$session_restore", server_metin, fixed = TRUE))
  expect_true(grepl("cc_db_restore_session", server_metin, fixed = TRUE))

  # Kalıcı silme ikinci onay adımı ister (delete_confirm) ve DB kalıcı silme
  # fonksiyonunu çağırır.
  expect_true(grepl("input$session_delete", server_metin, fixed = TRUE))
  expect_true(grepl("input$delete_confirm", server_metin, fixed = TRUE))
  expect_true(grepl("cc_db_hard_delete_session", server_metin, fixed = TRUE))
})

test_that("navigasyon Bilge Yolaç ana menüsü ile Çalışma Alanı için farklı ikonlar kullanır", {
  ui_metin <- .ccs_read_file_text(.ccs_repo_file("ui.R"))

  # Bilge Yolaç ana menüsü yol (route) simgesini kullanır; robot simgesi kalktı.
  expect_true(grepl('menuItem("Bilge Yolaç", icon = icon("route")', ui_metin, fixed = TRUE))
  expect_false(grepl('menuItem("Bilge Yolaç", icon = icon("robot")', ui_metin, fixed = TRUE))
  expect_true(grepl(
    'menuSubItem("Çalışma Alanı", tabName = "claude_code", icon = icon("terminal"))',
    ui_metin, fixed = TRUE
  ))
})

test_that("model seçim JS işleyicisi mevcut olmayan model için bayat değer göndermez", {
  sessions_js <- .ccs_read_file_text(.ccs_repo_file("www", "js", "claude_code_sessions.js"))

  # Eşleşen buton yoksa etkin/ilk butona düşülür; hiçbir buton yoksa Shiny'e
  # bayat değer gönderilmez (Codex P2 yapılandırma kayması koruması).
  expect_true(grepl(".cc-model-tier-btn.active", sessions_js, fixed = TRUE))
  expect_true(grepl("pushValue", sessions_js, fixed = TRUE))
})

test_that("Oturumlar ve Çalışma Alanı başlıkları rozetsiz, aynı sade dili kullanır", {
  ui_metin <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_sessions_ui.R"))
  calisma_ui <- .ccs_read_file_text(.ccs_repo_file("R", "module_claude_code_ui.R"))
  sessions_css <- .ccs_read_file_text(.ccs_repo_file("www", "css", "claude_code_sessions.css"))
  workbench_css <- .ccs_read_file_text(.ccs_repo_file("www", "css", "claude_code.css"))

  # Sayfa adı üst çubukta yazılıdır; AJAN hapı tekrar eklenmez.
  for (metin in list(ui_metin, calisma_ui)) {
    expect_false(grepl('"cc-badge"', metin, fixed = TRUE))
    expect_true(grepl('class = "page-title"', metin, fixed = TRUE))
  }
  # Persona aksan değişkeni kabuğu boyamaz; renkler tema belirteçlerindendir.
  expect_false(grepl("--cc-theme-accent", sessions_css, fixed = TRUE))
  expect_false(grepl("--cc-theme-accent", workbench_css, fixed = TRUE))
  # Çalıştır düğmesi Ana Söyleşi gönder düğmesiyle aynı seçim dolgusunu kullanır.
  expect_true(grepl("var(--color-selection-fill)", workbench_css, fixed = TRUE))
})

test_that("detach yardımcısı aktif oturum arşivlenirken görünen transkripti temizler", {
  api_metin <- .ccs_read_file_text(
    .ccs_repo_file("R", "helpers_claude_code_workbench_session_api.R")
  )

  # Aktif kayıt arşivlendiğinde çalışma alanı görünümü de sıfırlanır
  # (Codex P2: arşivlenen sohbet ekranda kalmaz).
  expect_true(grepl("cc-clear-output", api_metin, fixed = TRUE))
  expect_true(grepl("rv$has_messages <- FALSE", api_metin, fixed = TRUE))
})

test_that("üretilen belge listesi kayıtlı oturumlarda görünür (indirme bağlantıları)", {
  testthat::skip_if_not_installed("shiny")

  ui_env <- new.env(parent = globalenv())
  suppressMessages(library(shiny))
  source(
    .ccs_repo_file("R", "module_claude_code_sessions_ui.R"),
    encoding = "UTF-8",
    local = ui_env
  )

  dosyalar <- list(
    list(display_name = "rapor.docx", size_label = "12 KB",
         url = "bilge_yolac_downloads/u7/s3/rapor.docx"),
    list(display_name = "ozet.txt", url = "")
  )
  html <- as.character(ui_env$ccs_run_generated_files_ui(dosyalar))

  expect_true(grepl("Üretilen Belgeler", html, fixed = TRUE))
  expect_true(grepl("rapor.docx", html, fixed = TRUE))
  expect_true(grepl("bilge_yolac_downloads/u7/s3/rapor.docx", html, fixed = TRUE))
  # Url'siz belge düz metin olarak listelenir (bağlantı üretmez).
  expect_true(grepl("ozet.txt", html, fixed = TRUE))
  # Boş liste NULL döner.
  expect_null(ui_env$ccs_run_generated_files_ui(list()))
})
