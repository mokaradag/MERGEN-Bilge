# ==============================================================================
# Dosya Yolu: tests/testthat/test-bilge-yolac-runtime-kok-davranisi.R
# Açıklama: Bilge Yolaç hazırlığı tek kullanımlık işçide koşar; işçinin
#           tempdir()'i süreç bitince silinir. Runtime çalışma alanı ana sürecin
#           kökünde kurulmalı, aksi hâlde CLI silinmiş bir dizinde başlatılır
#           ve "system error 2" ile düşer.
# ==============================================================================

.runtime_kok_dosyalari <- c(
  "config_claude_code.R",
  "helpers_process_ownership.R",
  "helpers_claude_code_codex_runtime_lock.R",
  "helpers_claude_code_bounded_scan.R",
  "helpers_claude_code_runtime_prepare.R",
  "helpers_claude_code_runtime_lease.R",
  "helpers_claude_code_output_sync.R",
  "helpers_claude_code_runtime_resolver.R",
  "helpers_claude_code_runtime_workdir.R",
  "helpers_claude_code_run_prepare_task.R"
)

.runtime_kok_ortami <- function(repo_root) {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$log_info <- env$log_warn <- env$log_error <- function(...) invisible(NULL)
  env$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  env$.cc_codex_guard_check <- function(guard) if (is.function(guard)) guard()
  for (dosya in .runtime_kok_dosyalari) {
    source(file.path(repo_root, "R", dosya), encoding = "UTF-8", local = env)
  }
  env
}

test_that("ertelenen temizlik kirayı ve sonraki sahibin alanını korur", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "claude_code_runtime"))
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "ilk"))
  kok <- dirname(dirname(kira))
  saveRDS(kira, paste0(kira, ".rds"))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L), 0L)
  env$cc_release_runtime_lease(kira)
  writeLines("sonraki", env$cc_runtime_owner_file(kok))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L), 0L)
  writeLines("ilk", env$cc_runtime_owner_file(kok))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L), 1L)
  expect_false(dir.exists(kok))
})

test_that("hazırlık isteği runtime kökünü ana süreçten taşır", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(stats::setNames(list(NULL), env$CC_RUNTIME_OWNER_BASE_OPTION))

  istek <- env$cc_build_run_prepare_request(
    prompt = "incele", workdir = "", user_id = 3L, request_id = "req-kok"
  )

  expect_identical(istek$runtime_base_dir, file.path(tempdir(), "claude_code_runtime"))
  expect_identical(
    env$cc_runtime_user_dir(3L),
    file.path(tempdir(), "claude_code_runtime", "user_3")
  )
})

test_that("devralınan kök yalnızca hazırlık görevi süresince geçerlidir", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  secenek <- env$CC_RUNTIME_OWNER_BASE_OPTION
  withr::local_options(stats::setNames(list(NULL), secenek))
  kok <- withr::local_tempdir()

  gorev_sirasinda <- NULL
  env$prepare_claude_runtime_workdir <- function(...) {
    gorev_sirasinda <<- env$cc_runtime_base_dir()
    stop("durdur", call. = FALSE)
  }

  expect_error(
    env$cc_prepare_run_workspace(list(
      workdir = "", user_id = 3L, request_id = "req-kapsam", runtime_base_dir = kok,
      existing_runtime_workdir = "", prompt = "incele",
      explicit_files = character(0), limits = list()
    )),
    "durdur",
    fixed = TRUE
  )

  expect_identical(gorev_sirasinda, kok)
  expect_null(getOption(secenek))
  expect_identical(env$cc_runtime_base_dir(), file.path(tempdir(), "claude_code_runtime"))
})

test_that("tek kullanımlık işçide hazırlanan runtime işçi çıktıktan sonra da durur", {
  skip_if_not_installed("callr")
  repo_root <- resolve_repo_root_for_tests()
  ana_kok <- withr::local_tempdir()
  kaynak <- withr::local_tempdir()
  writeLines("veri", file.path(kaynak, "girdi.txt"), useBytes = TRUE)

  isci <- function(repo_root, dosyalar, istek) {
    env <- globalenv()
    env$`%||%` <- function(x, y) if (is.null(x)) y else x
    env$log_info <- env$log_warn <- env$log_error <- function(...) invisible(NULL)
    env$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  env$.cc_codex_guard_check <- function(guard) if (is.function(guard)) guard()
    for (dosya in dosyalar) {
      source(file.path(repo_root, "R", dosya), encoding = "UTF-8", local = env)
    }
    # Kopyalama/tarama dışarıda bırakılır; dizin GERÇEK kök çözümüyle kurulur.
    env$prepare_claude_runtime_workdir <- function(workdir, user_id = NULL,
                                                   runtime_token = NULL, ...) {
      kok <- file.path(cc_runtime_user_dir(user_id), paste0("run_", runtime_token))
      duzen <- cc_runtime_ensure_layout(list(
        root = kok,
        input = file.path(kok, "input"),
        output = file.path(kok, "output"),
        metadata = file.path(kok, "metadata"),
        document_support = file.path(kok, "document_support")
      ))
      list(
        mirrored = TRUE, reused = FALSE, layout = duzen,
        source_workdir = workdir, runtime_workdir = duzen$root,
        selection = list(files = character(0), total_bytes = 0),
        preflight = list(limited = FALSE, message = ""), scan_metrics = list()
      )
    }
    env$prepare_claude_code_document_context <- function(...) list(
      prompt = "incele", text_sidecars_ready = FALSE, support_dir = ""
    )
    env$cc_snapshot_run_output_area <- function(...) list()
    env$cc_cleanup_stale_runtime_dirs <- function(...) invisible(0L)
    env$cc_reclaim_orphaned_runtime_dirs <- function(...) invisible(0L)
    env$cc_cleanup_stale_document_support_dirs <- function(...) invisible(0L)

    sonuc <- cc_prepare_run_workspace(istek)
    list(runtime = sonuc$runtime_workdir, isci_tempdir = tempdir())
  }

  istek <- list(
    workdir = kaynak, user_id = 5L, request_id = "req-isci",
    runtime_base_dir = ana_kok, existing_runtime_workdir = "",
    prompt = "incele", explicit_files = character(0), limits = list()
  )

  sonuc <- callr::r(
    isci,
    # Test sürecinin yardımcıları alt süreçte yoktur; ortak yardımcılar da yüklenir.
    args = list(
      repo_root = repo_root,
      dosyalar = c("utils_common.R", .runtime_kok_dosyalari),
      istek = istek
    ),
    user_profile = FALSE, system_profile = FALSE
  )

  # İşçi çıktı: kendi geçici dizini silindi ama runtime ana kökte duruyor.
  expect_false(dir.exists(sonuc$isci_tempdir))
  expect_true(startsWith(
    normalizePath(sonuc$runtime, winslash = "/", mustWork = TRUE),
    normalizePath(ana_kok, winslash = "/", mustWork = TRUE)
  ))
  expect_true(dir.exists(file.path(sonuc$runtime, "input")))
  expect_true(dir.exists(file.path(sonuc$runtime, "output")))
})

test_that("başlatma hatası kullanıcıya ham süreç iletisi ve iç yol göstermez", {
  repo_root <- resolve_repo_root_for_tests()
  kaynak <- paste(
    readLines(file.path(repo_root, "R", "helpers_claude_code_run_dispatch.R"),
              encoding = "UTF-8", warn = FALSE),
    collapse = "\n"
  )

  expect_false(grepl('paste0("Beklenmeyen hata: ", hata_metni)', kaynak, fixed = TRUE))
  expect_true(grepl("cc_fail_run_preparation(ctx, CC_RUN_START_FAILED_MESSAGE)", kaynak, fixed = TRUE))

  env <- new.env(parent = globalenv())
  source(
    file.path(repo_root, "R", "helpers_claude_code_run_dispatch.R"),
    local = env, encoding = "UTF-8", keep.source = FALSE
  )
  expect_match(env$CC_RUN_START_FAILED_MESSAGE, "başlatılamadı", fixed = TRUE)
  expect_false(grepl("[/\\\\]", env$CC_RUN_START_FAILED_MESSAGE))
})

test_that("eşzamanlı hazırlıklar ayrıldıkları andan başlayarak birbirlerinin temizliğinden korunur", {
  repo <- resolve_repo_root_for_tests()
  env <- .runtime_kok_ortami(repo)
  env$.cc_codex_guard_check <- function(guard) if (is.function(guard)) guard()
  source(file.path(repo, "R/utils_path_reservation.R"), local = env, encoding = "UTF-8")
  source(file.path(repo, "R/helpers_claude_code_codex_runtime_lock.R"), local = env, encoding = "UTF-8")
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "claude_code_runtime"))
  istek <- env$cc_build_run_prepare_request("oku", withr::local_tempdir(), 7L, "ilk")
  ilk <- env$cc_reserve_fresh_runtime(istek)
  kok <- dirname(dirname(ilk))
  expect_error(env$cc_reserve_fresh_runtime(istek), "ayrılamadı")
  istek$request_id <- "ikinci"
  ikinci <- env$cc_reserve_fresh_runtime(istek)
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_true(all(file.exists(c(ilk, ikinci))))
  expect_false(env$cc_discard_unadopted_runtime(kok, "ilk"))
  env$cc_release_runtime_lease(ilk)
  expect_false(env$cc_discard_unadopted_runtime(kok, "ikinci"))
  expect_true(env$cc_discard_unadopted_runtime(kok, "ilk"))
  expect_false(dir.exists(kok))
  expect_true(file.exists(ikinci))
  env$cc_release_runtime_lease(ikinci)
  ikinci_kok <- dirname(dirname(ikinci))
  expect_true(nzchar(env$cc_claim_runtime_ownership(ikinci_kok, "takip")))
  expect_false(env$cc_discard_unadopted_runtime(ikinci_kok, "ikinci"))
  expect_true(dir.exists(ikinci_kok))
})

test_that("hazırlık kesilince yalnızca yeni ayrılan çalışma alanı geri alınır", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "claude_code_runtime"))
  istek <- env$cc_build_run_prepare_request("oku", withr::local_tempdir(), 7L, "yeni")
  istek$lease_journal <- withr::local_tempfile()
  env$prepare_claude_runtime_workdir <- function(...) {
    kira <- readRDS(istek$lease_journal)
    expect_true(file.exists(kira))
    writeLines("veri", file.path(dirname(dirname(kira)), "girdi.txt"))
    stop("hazırlık reddedildi")
  }
  expect_error(env$cc_prepare_run_workspace(istek), "hazırlık reddedildi")
  expect_false(dir.exists(dirname(dirname(readRDS(istek$lease_journal)))))
})

test_that("ertelenen silme gerçek istek kimliğini ve yarım kalan verinin günlüğünü korur", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  kimlik <- "ilk::istek"
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = kimlik))
  kok <- dirname(dirname(kira))
  env$cc_release_runtime_lease(kira)
  gunluk <- paste0(kira, ".rds")
  dir.create(gunluk)
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L), 0L)
  unlink(gunluk, recursive = TRUE)
  saveRDS(kira, gunluk)
  writeLines("metin", file.path(kok, "girdi.txt"))
  env$unlink <- function(x, ...) if (any(basename(x) == "girdi.txt")) 1L else base::unlink(x, ...)
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_true(file.exists(paste0(kira, ".rds")))
  expect_true(env$cc_runtime_ownership_is(kok, kimlik))
  # İki taşıma yolu da başarısızsa hizmet işçisi günlüğü yeniden bırakır.
  unlink(gunluk)
  expect_false(env$cc_discard_unadopted_runtime(kok, kimlik))
  # Windows'ta dirname() geçici dizinin ayırıcılarını değiştirebilir.
  expect_identical(chartr("\\", "/", readRDS(gunluk)), chartr("\\", "/", kira))
  env$unlink <- base::unlink
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L), 1L)
  expect_false(dir.exists(kok))
})

test_that("belge desteği devralınan kökte yalnız kendi eski dizinini toplar", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  kok <- file.path(env$cc_runtime_user_dir(7L), "document_support")
  for (ad in c("eski", "etkin")) dir.create(file.path(kok, ad), recursive = TRUE)
  etkin <- file.path(kok, "etkin")
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_identical(env$cc_cleanup_stale_document_support_dirs(7L, 0, etkin), 1L)
  expect_true(dir.exists(etkin))
  expect_false(dir.exists(file.path(kok, "eski")))
})

test_that("kilit yardımcıları yüklenmemiş işçi ortak çalışma alanını silemez", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "deneme"))
  kok <- dirname(dirname(kira))
  env$cc_release_runtime_lease(kira)
  environment(env$cc_with_runtime_cleanup_lock) <- list2env(list(
    cc_runtime_cleanup_lock_dir = env$cc_runtime_cleanup_lock_dir
  ), parent = baseenv())
  expect_false(env$cc_discard_unadopted_runtime(kok, "deneme"))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_true(dir.exists(kok))
})

test_that("doğrudan projenin belge desteği tüketici bırakana kadar korunur", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "alan"))
  istek <- env$cc_build_run_prepare_request("oku", withr::local_tempdir(), 7L, "belge")
  env$prepare_claude_runtime_workdir <- function(workdir, ...) list(mirrored = FALSE, runtime_workdir = workdir)
  env$prepare_claude_code_document_context <- function(support_base_dir, ...) {
    hedef <- file.path(support_base_dir, "belge")
    dir.create(hedef, recursive = TRUE)
    writeLines("içerik", file.path(hedef, "metin.txt"))
    list(text_sidecars_ready = TRUE, effective_workdir = hedef, support_dir = hedef)
  }
  env$cc_snapshot_run_output_area <- function(...) character()
  sonuc <- env$cc_prepare_run_workspace(istek)
  expect_true(file.exists(sonuc$runtime_lease))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_true(file.exists(file.path(sonuc$effective_workdir, "metin.txt")))
  env$cc_release_runtime_lease(sonuc$runtime_lease)
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 1L)
})

test_that("yaş temizliği yabancı dizini ve doğrulanamayan kirayı korur", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "alan"))
  kok <- env$cc_runtime_user_dir(7L)
  for (ad in c("belgeler", "run_eksik", "run_okunamiyor")) {
    alt <- file.path(kok, ad)
    dir.create(alt, recursive = TRUE)
    writeLines("sakla", file.path(alt, "koru.txt"))
    if (ad != "run_eksik") dir.create(file.path(alt, "metadata"))
    if (ad == "run_okunamiyor") writeLines("okunamiyor", env$cc_runtime_owner_file(alt))
  }
  env$list.files <- function(path, ...) {
    if (basename(path) == "metadata") return(character())
    base::list.files(path, ...)
  }
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_length(list.files(kok, pattern = "koru.txt", recursive = TRUE), 3L)
})

test_that("yarım kalan yaş ve yetim temizliği kanıtı korur ve ikinci denemede tamamlanır", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  env$mergen_pid_status <- function(...) FALSE
  env$cc_runtime_limit <- function(...) 60
  for (yetim in c(FALSE, TRUE)) {
    kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "alan"))
    kok <- dirname(dirname(kira))
    if (!yetim) env$cc_release_runtime_lease(kira)
    dir.create(file.path(kok, "output"))
    engel <- file.path(kok, "output", "açık.txt")
    writeLines("koru", engel)
    Sys.setFileTime(c(kira, kok)[c(yetim, TRUE)], Sys.time() - 3600)
    silme_denendi <- FALSE
    env$unlink <- function(x, ...) {
      if (basename(x) != "açık.txt") return(base::unlink(x, ...))
      silme_denendi <<- TRUE
      1L
    }
    temizle <- function() if (yetim) env$cc_reclaim_orphaned_runtime_dirs(7L) else
      env$cc_cleanup_stale_runtime_dirs(7L, 0)
    expect_identical(temizle(), 0L)
    # Ad karşılaştırmasında erken dönüş, açık dosya engelini taklit etmemeli.
    expect_true(silme_denendi)
    expect_true(file.exists(engel))
    expect_true(env$cc_runtime_ownership_is(kok, "alan"))
    expect_identical(file.exists(kira), yetim)
    rm("unlink", envir = env)
    expect_identical(temizle(), 1L)
    expect_false(dir.exists(kok))
    expect_identical(temizle(), 0L)
  }
})

test_that("devir yalnız ölü sahibin kirasını kaldırır ve yaş temizliğini açar", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "eski"))
  kok <- dirname(dirname(kira))
  Sys.setFileTime(kira, Sys.time() - 100000)
  env$mergen_pid_status <- function(...) NA
  expect_identical(env$cc_claim_runtime_ownership(kok, "yeni"), "")
  expect_true(file.exists(kira))
  env$mergen_pid_status <- function(...) FALSE
  expect_true(nzchar(env$cc_claim_runtime_ownership(kok, "yeni")))
  expect_false(file.exists(kira))
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 1L)
})

test_that("bir adayın kira hatası diğer adayın temizliğini engellemez", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  env$cc_runtime_limit <- function(...) 1
  env$mergen_pid_status <- function(...) FALSE
  for (id in c("a", "b")) {
    kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = id))
    Sys.setFileTime(c(kira, dirname(dirname(kira))), Sys.time() - 3600)
  }
  oku <- env$.cc_read_runtime_lease
  env$.cc_read_runtime_lease <- function(lease) {
    if (basename(lease) == "active-run-a.lease") stop("Kira okunamadı")
    oku(lease)
  }
  sayi <- env$cc_reclaim_orphaned_runtime_dirs(7L)
  expect_identical(sayi, 1L)
  expect_true(dir.exists(file.path(env$cc_runtime_user_dir(7L), "run_a")))
})

test_that("ayrılamayan alan yalnız doğrudan ve belgesiz projeyi engellemez", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  istek <- env$cc_build_run_prepare_request("incele", withr::local_tempdir(), 7L, "yerel")
  env$cc_reserve_fresh_runtime <- function(...) stop("Alan ayrılamadı")
  env$resolve_claude_runtime_source_dir <- function(path) path
  env$is_problematic_windows_workdir <- function(...) FALSE
  env$cc_scan_source_workdir <- function(...) list(file_count = 0L, dir_count = 0L, total_bytes = 0, elapsed_ms = 0)
  env$cc_evaluate_workdir_preflight <- function(...) list(blocked = FALSE, limited = FALSE)
  env$cc_log_info <- function(...) NULL
  env$cc_snapshot_run_output_area <- function(...) character()
  env$prepare_claude_code_document_context <- function(...) list(text_sidecars_ready = FALSE)
  sonuc <- env$cc_prepare_run_workspace(istek)
  expect_identical(sonuc$runtime_workdir, istek$workdir)
  expect_identical(sonuc$runtime_lease, "")
  env$prepare_claude_code_document_context <- function(support_base_dir, ...) force(support_base_dir)
  expect_error(env$cc_prepare_run_workspace(istek), "Belge metni için korumalı çalışma alanı ayrılamadı")
  env$is_problematic_windows_workdir <- function(...) TRUE
  expect_error(env$cc_prepare_run_workspace(istek), "Alan ayrılamadı")
  expect_false(dir.exists(env$cc_runtime_user_dir(7L)))
})

test_that("özel kökte uygunluk ve devir aynı tekil sahibi gerektirir", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "özel_alan"))
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "ilk"))
  kok <- dirname(dirname(kira))
  env$mergen_pid_status <- function(...) FALSE
  Sys.setFileTime(kira, Sys.time() - 3600)
  writeLines("baska", env$cc_runtime_owner_file(kok))
  expect_true(env$cc_runtime_has_foreign_lease(kok, ""))
  expect_identical(env$cc_claim_runtime_ownership(kok, "takip"), "")
  writeLines("ilk", env$cc_runtime_owner_file(kok))
  expect_false(env$cc_runtime_has_foreign_lease(kok, ""))
  expect_true(file.exists(kira))
  devir <- list(user_id = 7L, journal = withr::local_tempfile())
  expect_true(nzchar(env$cc_claim_runtime_ownership(kok, "takip", devir)))
  expect_false(file.exists(kira))
  expect_identical(env$cc_acquire_reused_runtime_lease(kok, 7L, "takip"), readRDS(devir$journal))
})

test_that("yalnız doğrulanmış ölü kira ve eşleşen günlük birlikte temizlenir", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  env$cc_runtime_limit <- function(...) 60
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "kesildi"))
  kok <- dirname(dirname(kira))
  gunluk <- paste0(kira, ".rds")
  saveRDS(kira, gunluk)
  Sys.setFileTime(c(kira, kok), Sys.time() - 7200)
  for (durum in c(TRUE, NA)) {
    env$mergen_pid_status <- function(...) durum
    expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L), 0L)
    expect_true(file.exists(kira))
  }
  env$mergen_pid_status <- function(...) FALSE
  saveRDS(paste0(kira, ".baska"), gunluk)
  expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L), 0L)
  expect_true(file.exists(kira))
  saveRDS(kira, gunluk, compress = FALSE)
  expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L, keep_paths = kok), 0L)
  expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 0L)
  expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L), 1L)
  expect_false(dir.exists(kok))
  expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L), 0L)
})

test_that("yaş temizliği salt okunur girdiyi kaldırır, bağlantı hedefini korur", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  dis <- withr::local_tempdir()
  hedef <- file.path(dis, "dış.txt")
  writeLines("koru", hedef)
  for (id in c("dosya", "bag")) {
    kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = id))
    kok <- dirname(dirname(kira))
    girdi <- file.path(kok, "input")
    dir.create(girdi)
    if (id == "dosya") {
      dosya <- file.path(girdi, "özet.txt")
      writeLines("metin", dosya)
      expect_true(Sys.chmod(dosya, "0444"))
      expect_true(env$cc_release_runtime_lease(kira))
      expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, 0), 1L)
      expect_false(dir.exists(kok))
    } else {
      bag <- file.path(girdi, "bağ")
      expect_true(if (.Platform$OS.type == "windows") Sys.junction(dis, bag) else file.symlink(dis, bag))
      env$mergen_pid_status <- function(...) FALSE
      Sys.setFileTime(c(kira, kok), Sys.time() - 100000)
      windows <- .Platform$OS.type == "windows"
      expect_identical(env$cc_reclaim_orphaned_runtime_dirs(7L), if (windows) 0L else 1L)
      expect_identical(file.exists(kira), windows)
      expect_identical(dir.exists(kok), windows)
      expect_true(file.exists(hedef))
    }
  }
})

test_that("yalnız son dizin kilitliyken aynı yaş ve yetim taraması yeniden deneyebilir", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  env$mergen_pid_status <- function(...) FALSE
  env$cc_runtime_limit <- function(...) 60
  for (yetim in c(FALSE, TRUE)) {
    kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "son"))
    kok <- dirname(dirname(kira))
    if (!yetim) env$cc_release_runtime_lease(kira)
    env$file.remove <- function(x) if (identical(basename(x), basename(kok))) FALSE else base::file.remove(x)
    env$unlink <- function(x, ...) if (identical(basename(x), basename(kok))) 1L else base::unlink(x, ...)
    temizle <- function() {
      Sys.setFileTime(c(kira, kok)[c(yetim, TRUE)], Sys.time() - 3600)
      if (yetim) env$cc_reclaim_orphaned_runtime_dirs(7L) else env$cc_cleanup_stale_runtime_dirs(7L, 0)
    }
    expect_identical(temizle(), 0L)
    expect_true(env$cc_runtime_ownership_is(kok, "son"))
    rm("file.remove", "unlink", envir = env)
    expect_identical(temizle(), 1L)
    expect_false(dir.exists(kok))
  }
})

test_that("reddedilen devirde sınırlı gecikmeli deneme yalnız ilk sahibin kirasını bırakır", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_run_dispatch.R"),
         local = env, encoding = "UTF-8")
  deneme <- NULL
  testthat::local_mocked_bindings(later = function(func, delay) {
    expect_null(deneme)
    deneme <<- func
  }, .package = "later")
  env$cc_log_warn <- function(...) NULL
  for (durum in c("aynı", "başka", "canlı", "belirsiz")) {
    deneme <- NULL
    kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = paste0("ornek", match(durum, c("aynı", "başka", "canlı", "belirsiz")))))
    kok <- dirname(dirname(kira))
    env$cc_release_runtime_lease(kira)
    devir <- list(user_id = 7L, journal = withr::local_tempfile())
    expect_true(nzchar(env$cc_claim_runtime_ownership(kok, "yeni", devir)))
    kira <- env$cc_runtime_request_lease(kok, "yeni")
    env$unlink <- function(x, ...) if (identical(x, kira)) 1L else base::unlink(x, ...)
    env$file.rename <- function(from, to) if (identical(from, kira)) FALSE else base::file.rename(from, to)
    if (durum == "aynı") {
      expect_true(env$cc_bind_runtime_lease(kira, list(get_pid = function() 93742L)))
      env$mergen_pid_status <- function(...) FALSE
      expect_false(env$cc_release_runtime_lease(kira))
      for (i in 1:2) {
        calistir <- deneme
        deneme <- NULL
        calistir()
        expect_true(file.exists(kira))
      }
    } else env$cc_release_rejected_handoff(kok, 7L, "yeni")
    expect_true(file.exists(kira))
    expect_true(is.function(deneme))
    rm("unlink", "file.rename", envir = env)
    if (durum == "başka") writeLines("başka", env$cc_runtime_owner_file(kok))
    if (durum == "canlı") {
      cat("worker=123\npid=123\n", file = kira, append = TRUE)
      env$mergen_pid_status <- function(...) TRUE
    }
    if (durum == "belirsiz") cat("?", file = kira, append = TRUE)
    for (i in 1:3) {
      calistir <- deneme
      deneme <- NULL
      calistir()
      if (is.null(deneme)) break
    }
    expect_identical(file.exists(kira), durum != "aynı")
  }
})

test_that("sonlandırma yalnız çıkışı doğrulanan aynı süreç ve istek için kirayı bırakır", {
  env <- .runtime_kok_ortami(resolve_repo_root_for_tests())
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_run_dispatch.R"), local = env)
  testthat::local_mocked_bindings(later = function(...) NULL, .package = "later")
  kira <- env$cc_reserve_fresh_runtime(list(user_id = 7L, request_id = "ilk"))
  kok <- dirname(dirname(kira))
  expect_true(env$cc_bind_runtime_lease(kira, list(get_pid = function() 98765L)))
  gunluk <- withr::local_tempfile()
  saveRDS(kira, gunluk)
  birak <- function(pid) env$cc_release_rejected_handoff(kok, 7L, "ilk", gunluk, pid)
  env$mergen_pid_status <- function(...) TRUE
  expect_false(birak(98765L))
  env$mergen_pid_status <- function(...) FALSE
  expect_false(birak(98766L))
  expect_false(birak(NULL))
  expect_true(file.exists(gunluk))
  expect_true(birak(98765L))
  expect_false(file.exists(gunluk))
  expect_true(nzchar(env$cc_claim_runtime_ownership(kok, "yeni")))
  expect_false(birak(98765L))
})
