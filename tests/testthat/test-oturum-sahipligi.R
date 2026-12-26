# ==============================================================================
# Dosya Yolu: tests/testthat/test-oturum-sahipligi.R
# Açıklama: Bilge Yolaç oturum devam edilebilirliği, sayaç/liste SQL tutarlılığı,
#           HOLDLOCK kaldırılması, ortak oturum gece yarısı damgası, avatar
#           dilimleme ve yönetici grafik etiket kontrastı regresyon testleri.
# ==============================================================================

.repo_koku <- function() {
  normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
}

test_that("salt okunur oturum sayaç sorgusu HOLDLOCK kullanmaz ve devam filtresi üretir", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  sys.source(file.path(kok, "R", "helpers_db_claude_code_session_queries.R"), envir = env)

  sorgu <- env$.cc_db_sessions_count_query(
    user_id = 7L,
    query = NULL,
    model = NULL,
    eligible_session_ids = seq_len(3000L)
  )
  expect_false(grepl("HOLDLOCK", sorgu$sql, ignore.case = TRUE))
  expect_false(grepl("OPENJSON", sorgu$sql, fixed = TRUE))
  expect_true(grepl("CROSS APPLY", sorgu$sql, fixed = TRUE))
  expect_length(sorgu$params, 2L)
  expect_identical(xml2::xml_text(xml2::xml_children(xml2::read_xml(sorgu$params[[1]]))), as.character(seq_len(3000L)))

  bos <- env$.cc_db_sessions_count_query(
    user_id = 7L,
    query = NULL,
    model = NULL,
    eligible_session_ids = integer(0)
  )
  expect_false(grepl("HOLDLOCK", bos$sql, ignore.case = TRUE))
  expect_true(grepl("1 = 0", bos$sql, fixed = TRUE))
})

test_that("oturum devam edilebilirliği başka sürece ait runtime ve arşivli kaydı reddeder", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  env$log_info <- function(...) invisible(NULL)
  env$log_warning <- function(...) invisible(NULL)
  env$log_error <- function(...) invisible(NULL)
  sys.source(file.path(kok, "R", "helpers_claude_code_session_persistence.R"), envir = env)

  gecerli_rt <- tempfile("rt-gecerli-")
  yabanci_rt <- tempfile("rt-yabanci-")
  proje <- tempfile("proje-gecerli-")
  dir.create(gecerli_rt, recursive = TRUE, showWarnings = FALSE)
  dir.create(yabanci_rt, recursive = TRUE, showWarnings = FALSE)
  dir.create(proje, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(c(gecerli_rt, yabanci_rt, proje), recursive = TRUE, force = TRUE), add = TRUE)

  env$cc_runtime_has_foreign_lease <- function(...) FALSE
  env$cc_runtime_handoff_eligible <- function(rt, user_id = NULL) {
    identical(normalizePath(rt, winslash = "/", mustWork = FALSE),
              normalizePath(gecerli_rt, winslash = "/", mustWork = FALSE))
  }

  satir_aktif <- list(IsDeleted = 0L, ClaudeCliSessionID = "cli-1", SourceWorkdir = proje, Workdir = proje, RuntimeWorkdir = gecerli_rt)
  satir_yabanci <- list(IsDeleted = 0L, ClaudeCliSessionID = "cli-2", SourceWorkdir = proje, Workdir = proje, RuntimeWorkdir = yabanci_rt)
  satir_arsiv <- list(IsDeleted = 1L, ClaudeCliSessionID = "cli-3", SourceWorkdir = proje, Workdir = proje, RuntimeWorkdir = gecerli_rt)
  satir_eksik <- list(IsDeleted = 0L, ClaudeCliSessionID = "cli-4", SourceWorkdir = file.path(proje, "yok"), Workdir = "", RuntimeWorkdir = gecerli_rt)

  expect_true(env$cc_session_row_resumable(satir_aktif, user_id = 11L, dir_exists_fn = dir.exists))
  expect_false(env$cc_session_row_resumable(satir_yabanci, user_id = 11L))
  expect_false(env$cc_session_row_resumable(satir_arsiv, user_id = 11L))
  expect_false(env$cc_session_row_resumable(satir_eksik, user_id = 11L))
})

test_that("ortak oturum tam gece yarısı POSIXct ve tarih metnini 00:00 olarak biçimlendirir", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  sys.source(file.path(kok, "R", "helpers_ortak_oturum_sunum.R"), envir = env)

  gece <- as.POSIXct("2026-12-25 00:00:00", tz = "UTC")
  expect_identical(env$oo_mesaj_zaman_etiketi(gece), "25.12.2026 00:00")
  expect_identical(env$oo_mesaj_zaman_etiketi("2026-12-25"), "25.12.2026 00:00")
  expect_identical(env$oo_mesaj_zaman_etiketi("2026-12-25 00:00:30"), "25.12.2026 00:00")
})

test_that("katılımcı yığını toplam parametresiyle ilk 4 avatar ve +N özetini üretir", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  env$tagList <- htmltools::tagList
  env$tags <- htmltools::tags
  sys.source(file.path(kok, "R", "module_ortak_oturum_room_ui.R"), envir = env)

  ilk_dort <- lapply(1:4, function(i) list(ad = paste("Kişi", i), sinif = "oo-canli-odada", etiket = "Odada"))
  html <- as.character(env$oo_katilimci_yigini_html(ilk_dort, en_fazla = 4L, toplam = 11L))
  expect_true(grepl("\\+7", html))
  expect_identical(length(gregexpr("oo-yigin-avatar", html)[[1]]), 5L)
})

test_that("admin_hc_sade yatay çubuk veri etiketlerini dışarıda ve yüksek kontrastla tutar", {
  kok <- .repo_koku()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  env$JS <- htmlwidgets::JS
  sys.source(file.path(kok, "R", "helpers_admin_analytics.R"), envir = env)

  hc <- highcharter::highchart() |>
    highcharter::hc_chart(type = "bar") |>
    highcharter::hc_yAxis(title = list(text = "Çağrı")) |>
    highcharter::hc_plotOptions(bar = list(dataLabels = list(enabled = TRUE))) |>
    highcharter::hc_add_series(name = "Model", data = list(12000, 7000))

  sade <- env$admin_hc_sade(hc)
  dl <- sade$x$hc_opts$plotOptions$bar$dataLabels
  expect_false(isTRUE(dl$inside))
  expect_false(isTRUE(dl$crop))
  expect_identical(dl$overflow, "allow")
  expect_gte(sade$x$hc_opts$chart$marginRight, 40)
})

test_that("ana döngüde yalnız küçük yerel proje kümesi tek çağrıyla doğrulanır", {
  ortam <- new.env(parent = globalenv())
  sys.source(file.path(.repo_koku(), "R", "helpers_claude_code_session_persistence.R"), envir = ortam)
  okunan <- list()
  ortam$dir.exists <- function(yollar) {
    okunan[[length(okunan) + 1L]] <<- yollar
    yollar == "C:/İşler"
  }
  aday <- data.frame(ClaudeSessionRecordID = 1:3000, ClaudeCliSessionID = "abc", RuntimeWorkdir = "",
                     SourceWorkdir = NA_character_, Workdir = "C:/İşler")
  aday$SourceWorkdir[1] <- "C:/Silinen"
  sonuc <- ortam$cc_session_eligible_ids(aday, 7L, NULL)
  if (.Platform$OS.type == "windows") expect_null(sonuc) else expect_identical(sonuc$ids, 2:3000)
  for (yol in c("//paylasim/alan", "\\\\paylasim\\alan", "C:/Üçüncü")) {
    aday$SourceWorkdir[1:2] <- c("C:/Silinen", yol)
    expect_null(ortam$cc_session_eligible_ids(aday, 7L, NULL))
  }
  aday$SourceWorkdir <- "//paylasim/alan"
  expect_null(ortam$cc_session_eligible_ids(aday, 7L, NULL))
  aday$SourceWorkdir <- ""
  aday$RuntimeWorkdir[1] <- "C:/alan"
  expect_null(ortam$cc_session_eligible_ids(aday, 7L, NULL))
  if (.Platform$OS.type == "windows") expect_length(okunan, 0L) else
    expect_identical(okunan, list(c("C:/Silinen", "C:/İşler")))
  ortam$.Platform <- list(OS.type = "windows")
  aday$RuntimeWorkdir <- ""
  aday$SourceWorkdir <- "Z:/Paylaşım"
  ortam$dir.exists <- function(...) stop("Ana döngüde ağ erişimi")
  expect_null(ortam$cc_session_eligible_ids(aday, 7L, NULL))
})

test_that("filtre değişince ayrıntı yalnız doğrulanan kaydın aynı sürümünü sürdürebilir", {
  ortam <- new.env(parent = globalenv())
  ortam$`%||%` <- function(a, b) if (is.null(a)) b else a
  sys.source(file.path(.repo_koku(), "R", "helpers_claude_code_session_persistence.R"), envir = ortam)
  kayit <- list(ClaudeSessionRecordID = "9007199254740993", ClaudeCliSessionID = "abc",
                SourceWorkdir = "Z:/İş", RuntimeWorkdir = "", IsDeleted = 0L)
  kanit <- data.frame(kayit, kaynak = kayit$SourceWorkdir)
  dene <- function(satir, ag = kanit) ortam$cc_session_hydration_plan(
    list(session = satir), user_id = 7L, verified_network = ag,
    dir_exists_fn = function(...) stop("Ana döngüde ağ erişimi"))$resume$ok
  expect_true(dene(kayit))
  expect_false(dene(kayit, data.frame()))
  for (alan in c("ClaudeCliSessionID", "SourceWorkdir", "RuntimeWorkdir", "ClaudeSessionRecordID")) {
    yeni <- kayit
    yeni[[alan]] <- "değişti"
    expect_false(dene(yeni))
  }
  kayit$IsDeleted <- 1L
  expect_false(dene(kayit))
})

test_that("eski alan kullanılamasa da doğrulanan proje yeni konuşmaya açılır", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (ad in c("runtime_prepare", "session_persistence")) {
    sys.source(file.path(.repo_koku(), "R", paste0("helpers_claude_code_", ad, ".R")), envir = env)
  }
  dizin <- withr::local_tempdir()
  aday <- data.frame(ClaudeSessionRecordID = "42", ClaudeCliSessionID = "eski",
                     SourceWorkdir = dizin, Workdir = "", RuntimeWorkdir = file.path(dizin, "yok"))
  kanit <- env$cc_session_eligible_ids(aday, 7L, dizin)
  expect_length(kanit$ids, 0L)
  env$cc_session_runtime_ready <- function(...) TRUE
  plan <- env$cc_session_hydration_plan(list(session = as.list(aday)), user_id = 7L,
    verified_network = kanit$ag, dir_exists_fn = function(...) stop("Yeni sorgu yapılmamalı"))
  expect_identical(plan$workdir_restore, dizin)
  expect_false(plan$resume$ok)
  expect_null(plan$resume$cli_session_id)
})
