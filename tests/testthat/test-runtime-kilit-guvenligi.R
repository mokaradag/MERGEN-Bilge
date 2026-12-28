# ==============================================================================
# Dosya Yolu: tests/testthat/test-runtime-kilit-guvenligi.R
# Açıklama: Runtime kilit manifesti, tamamlanmış kira bırakma, kısmi dizin
#           silinmesi sırasında sahiplik günlüğü korunması ve belge desteği
#           çıkarma kirası için davranışsal regresyon testleri.
# ==============================================================================

.yukle_kilit_ortami <- function(kok = NULL) {
  kok <- kok %||% normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
  env$log_info <- function(...) invisible(NULL)
  env$log_warning <- function(...) invisible(NULL)
  env$log_error <- function(...) invisible(NULL)
  env$cc_path_is_reparse_link <- function(...) FALSE
  env$cc_runtime_limit <- function(ad, varsayilan = NULL) varsayilan
  env$.cc_runtime_workdir_token <- function(x) gsub("[^A-Za-z0-9_.-]", "_", as.character(x)[1])
  sys.source(file.path(kok, "R", "helpers_claude_code_codex_runtime_lock.R"), envir = env)
  sys.source(file.path(kok, "R", "helpers_claude_code_runtime_lease.R"), envir = env)
  env
}

test_that("kısmi kurulumda zorunlu runtime kilidi opsiyonel dosyalar olmadan çalışır", {
  env <- .yukle_kilit_ortami()

  expect_true(is.function(env$.cc_codex_acquire_dir_lock))
  expect_true(is.function(env$cc_with_runtime_cleanup_lock))

  kok <- tempfile("kilit-kismi-")
  dir.create(kok, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(kok, recursive = TRUE, force = TRUE), add = TRUE)

  sonuc <- env$cc_with_runtime_cleanup_lock(kok, fallback = FALSE, {
    "kilit-alindi"
  })
  expect_identical(sonuc, "kilit-alindi")
  expect_false(dir.exists(env$cc_runtime_cleanup_lock_dir(kok)))
})

test_that("kaynak manifestinde runtime kilit dosyası zorunlu gruptadır", {
  kok <- normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
  env <- new.env(parent = globalenv())
  sys.source(file.path(kok, "R", "config_source_manifest.R"), envir = env)
  sys.source(file.path(kok, "R", "bootstrap_source_manifest.R"), envir = env)

  opsiyonel <- unlist(env$source_manifest_optional_source_groups, use.names = FALSE)
  expect_false("R/helpers_claude_code_codex_runtime_lock.R" %in% opsiyonel)
  expect_true("R/helpers_claude_code_codex_runtime_lock.R" %in% env$source_manifest_runtime_paths)
})

test_that("terminalde silinemeyen kira taşınır, iki işlem de reddedilirse kanıt korunur", {
  env <- .yukle_kilit_ortami()
  kok <- tempfile("kira-serbest-")
  dir.create(kok, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(kok, recursive = TRUE, force = TRUE), add = TRUE)

  dir.create(file.path(kok, "metadata"))
  kira_yolu <- file.path(kok, "metadata", "active-run-ozet.lease")
  expect_true(env$cc_bind_runtime_lease(kira_yolu, summary = TRUE))
  expect_false(env$cc_runtime_lease_reclaimable(kira_yolu, stale_sec = 3600))

  env$unlink <- function(...) 1L
  env$file.rename <- function(...) FALSE
  expect_false(env$cc_release_runtime_lease(kira_yolu))
  expect_true(any(startsWith(readLines(kira_yolu), "worker=")))
  rm("file.rename", envir = env)
  expect_true(env$cc_release_runtime_lease(kira_yolu))
  expect_false(file.exists(kira_yolu))
  expect_false(env$cc_touch_runtime_lease(kira_yolu))
  expect_false(env$cc_runtime_has_foreign_lease(kok, "takip"))
})

test_that("kısmi silme başarısızlığında benimsenmemiş runtime sahiplik ve kira kayıtlarını korur", {
  kok_repo <- normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
  env <- .yukle_kilit_ortami(kok_repo)
  sys.source(file.path(kok_repo, "R", "helpers_claude_code_run_prepare_task.R"), envir = env)

  taban <- tempfile("kismi-silme-")
  dir.create(taban, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(taban, recursive = TRUE, force = TRUE), add = TRUE)

  istek_id <- "run-kismi-1"
  rt_kok <- file.path(taban, istek_id)
  dir.create(file.path(rt_kok, "metadata"), recursive = TRUE, showWarnings = FALSE)
  dir.create(file.path(rt_kok, "input"), recursive = TRUE, showWarnings = FALSE)
  writeLines("kilitli", file.path(rt_kok, "input", "belge.txt"))
  writeLines(istek_id, env$cc_runtime_owner_file(rt_kok), useBytes = TRUE)

  # Kök dizin silinirken metadata temizlenir ama kök dizin kalır (Windows dosya tutamacı)
  env$unlink <- function(x, recursive = FALSE, force = FALSE, expand = TRUE) {
    hedef_norm <- normalizePath(rt_kok, winslash = "/", mustWork = FALSE)
    for (p in x) {
      if (identical(normalizePath(p, winslash = "/", mustWork = FALSE), hedef_norm)) {
        base::unlink(file.path(p, "metadata"), recursive = TRUE, force = TRUE)
        return(1L)
      }
      base::unlink(p, recursive = recursive, force = force)
    }
    0L
  }

  env$file.remove <- function(yol) {
    if (identical(yol, rt_kok)) return(FALSE)
    base::file.remove(yol)
  }
  sonuc <- env$cc_discard_unadopted_runtime(rt_kok, istek_id)
  expect_false(isTRUE(sonuc))
  expect_true(dir.exists(rt_kok))
  expect_true(file.exists(env$cc_runtime_owner_file(rt_kok)))
  expect_true(file.exists(paste0(env$cc_runtime_request_lease(rt_kok, istek_id), ".rds")))
})

test_that("belge desteği temizliği etkin çıkarma kirasına sahip klasörü atlar", {
  kok_repo <- normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/", mustWork = TRUE)
  env <- .yukle_kilit_ortami(kok_repo)
  sys.source(file.path(kok_repo, "R", "helpers_claude_code_output_sync.R"), envir = env)

  kullanici_kok <- tempfile("belge-destek-kullanici-")
  destek_kok <- file.path(kullanici_kok, "document_support")
  aktif_klasor <- file.path(destek_kok, "aktif-run")
  eski_klasor <- file.path(destek_kok, "eski-run")
  dir.create(aktif_klasor, recursive = TRUE, showWarnings = FALSE)
  dir.create(eski_klasor, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(kullanici_kok, recursive = TRUE, force = TRUE), add = TRUE)

  env$cc_runtime_base_dir <- function() dirname(kullanici_kok)
  env$cc_runtime_user_dir <- function(user_id = NULL) kullanici_kok

  kira <- file.path(aktif_klasor, ".active-extract.lease")
  expect_true(env$cc_bind_runtime_lease(kira, preparing = TRUE))
  on.exit(env$cc_release_runtime_lease(kira), add = TRUE)

  eski_zaman <- Sys.time() - 7200
  Sys.setFileTime(aktif_klasor, eski_zaman)
  Sys.setFileTime(eski_klasor, eski_zaman)

  silinen <- env$cc_cleanup_stale_document_support_dirs(user_id = 1L, max_age_sec = 60)
  expect_true(dir.exists(aktif_klasor))
  expect_false(dir.exists(eski_klasor))
  expect_gte(silinen, 1L)
})

test_that("yetim alan temizliği dış dizin bağlantısını izlemez", {
  env <- .yukle_kilit_ortami()
  env$.CC_RUNTIME_LOCK_STATE$heartbeat <- function() TRUE
  dis <- withr::local_tempdir()
  hedef <- file.path(dis, "koru.txt")
  writeLines("korunmalı", hedef)
  for (alt in c("output", "output/a/b/c")) {
    kok <- withr::local_tempdir()
    dir.create(file.path(kok, alt), recursive = TRUE)
    bag <- file.path(kok, alt, "bağ")
    baglandi <- if (.Platform$OS.type == "windows") Sys.junction(dis, bag) else file.symlink(dis, bag)
    expect_true(isTRUE(baglandi))
    expect_false(env$cc_runtime_unlink_stepwise(kok))
    expect_true(file.exists(hedef))
    expect_true(dir.exists(bag))
  }
})
