.file_lifecycle_boundary_env <- function(files, parent = globalenv()) {
  env <- new.env(parent = parent)
  if ("helpers_files_promote_target.R" %in% files)
    files <- c("helpers_files_promote_probe.R", files)
  for (path in files) source(file.path(resolve_repo_root_for_tests(), "R", path),
                            local = env, encoding = "UTF-8")
  env
}

test_that("özel kopya kaynak kipini umask ile ikinci kez daraltmaz", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "source")
  dest <- file.path(root, "target")
  writeLines("paylaşılan", src)
  Sys.chmod(src, "0640", use_umask = FALSE)
  captured <- NULL
  env$Sys.chmod <- function(paths, mode, use_umask) {
    captured <<- list(mode = mode, use_umask = use_umask)
    base::Sys.chmod(paths, mode, use_umask)
  }
  mask <- Sys.umask("0077")
  withr::defer(Sys.umask(mask))
  expect_true(env$.mergen_promote_copy_exclusive(src, dest))
  expect_false(captured$use_umask)
  expect_identical(captured$mode, file.info(src)$mode[1])
  if (.Platform$OS.type != "windows") expect_identical(file.info(dest)$mode, file.info(src)$mode)
  expect_identical(readBin(dest, "raw", n = 100), readBin(src, "raw", n = 100))
})

test_that("kip desteklemeyen kopya baytları korur; gerçek yazım hatası başarısızdır", {
  for (failure in c(FALSE, TRUE)) {
    env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
    root <- withr::local_tempdir()
    src <- file.path(root, "source")
    dest <- file.path(root, "target")
    writeLines("içerik", src)
    env$Sys.chmod <- function(...) FALSE
    if (failure) env$writeBin <- function(...) stop("yazım başarısız")
    expect_identical(env$.mergen_promote_copy_exclusive(src, dest), !failure)
    expect_identical(file.exists(dest), !failure)
    if (!failure) expect_identical(readLines(dest), readLines(src))
    expect_true(file.exists(src))
  }
})

test_that("izin uygulaması istisnası başarıya çevrilmez", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "source")
  dest <- file.path(root, "target")
  writeLines("içerik", src)
  env$Sys.chmod <- function(...) stop("izin hatası")
  expect_false(env$.mergen_promote_copy_exclusive(src, dest))
  expect_false(file.exists(dest))
  expect_true(file.exists(src))
})

test_that("başarısız özel kopya yalnız kendi fiziksel dosyasını kaldırır", {
  for (phase in c("write", "close")) for (replacement in c(FALSE, TRUE)) {
    env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
    root <- withr::local_tempdir()
    src <- file.path(root, "source")
    dest <- file.path(root, "target")
    writeLines("kaynak", src)
    replaced <- FALSE
    replace <- function() {
      if (replacement) {
        # Ortak ada rakip yazıcı gelirken özel kopya hâlâ açık olabilir.
        writeLines("başkasının dosyası", dest)
        replaced <<- TRUE
      }
    }
    output <- NULL
    env$file <- function(description, open, ...) {
      con <- base::file(description, open, ...)
      if (startsWith(open, "w")) output <<- con
      con
    }
    if (phase == "write") env$writeBin <- function(object, con, ...) {
      base::writeBin(object, con, ...)
      if (replacement) base::close(con)
      replace()
      stop("yazım başarısız")
    }
    if (phase == "close") env$close <- function(con, ...) {
      if (!identical(con, output)) return(base::close(con, ...))
      base::close(con, ...)
      replace()
      stop("kapanış başarısız")
    }
    expect_false(env$.mergen_promote_copy_exclusive(src, dest))
    expect_identical(replaced, replacement)
    expect_setequal(list.files(root, all.files = TRUE, no.. = TRUE), c("source", if (replacement) "target"))
    expect_identical(file.exists(dest), replacement)
    if (replacement) expect_identical(readLines(dest), "başkasının dosyası")
    expect_true(file.exists(src))
  }
})

test_that("fiziksel kimliksiz paylaşımda özel kopya kalıcı ad oluşturmadan reddedilir", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "source")
  dest <- file.path(root, "target")
  writeLines("kaynak", src)
  for (inode in c(0, NA_real_)) {
    testthat::local_mocked_bindings(file_info = function(...)
      data.frame(device_id = 1, inode = inode), .package = "fs")
    expect_false(env$.mergen_promote_copy_exclusive(src, dest))
    expect_false(file.exists(dest))
    expect_identical(readLines(src), "kaynak")
  }
})

test_that("eksik sahip doğrulayıcısı rezervasyon devralmayı kapalı reddeder", {
  env <- .file_lifecycle_boundary_env("utils_path_reservation.R", parent = baseenv())
  reservation <- file.path(withr::local_tempdir(), "reservation")
  expect_true(env$mergen_reservation_acquire(reservation, "123-old"))
  env$mergen_reclaim_mutex <- function(...) stop("mutekse ulaşılmamalı")
  expect_false(env$mergen_reservation_takeover(reservation, "456-new", stale_sec = -1))
  expect_identical(env$mergen_reservation_owner(reservation), "123-old")
})

test_that("karantinadaki eski parti ilerlemeyi kaldırır ve kaynağı bırakmaz", {
  env <- .file_lifecycle_boundary_env("helpers_file_ingestion_runtime.R")
  controller <- env$file_ingestion_create_controller()
  calls <- list()
  controller$clear_notification <- function(id, uncertain = FALSE)
    calls[[length(calls) + 1L]] <<- list(id = id, uncertain = uncertain)
  job <- list(id = "batch", controller = controller, epoch = 0L, lease = new.env())
  controller$epoch <- 1L
  released <- 0L
  env$file_ingestion_release_job <- function(...) released <<- released + 1L
  env$file_ingestion_fail_job(job, simpleError("karantina"), uncertain = TRUE)
  env$file_ingestion_fail_job(job, simpleError("karantina"), uncertain = TRUE)
  expect_identical(calls, list(list(id = "batch", uncertain = FALSE)))
  expect_identical(released, 0L)
  expect_true(job$lease$uncertain_notified)
})

test_that("dosya yöneticisi terminal bildirimleri yakalanan oturumu kullanır", {
  env <- .file_lifecycle_boundary_env("helpers_file_manager_upload_runtime.R")
  session <- list(token = "captured-session")
  removed <- list()
  env$removeNotification <- function(id, session = NULL)
    removed[[length(removed) + 1L]] <<- list(id = id, session = session)
  env$showToast <- env$showNotification <- function(...) NULL
  ctx <- list(session = session)
  env$fm_commit_bulk_upload_results(list(), ctx, "completed")
  env$file_ingestion_new_batch_id <- function(...) "failed"
  env$file_ingestion_plan_batch <- function(...) list(tasks = list(list()))
  env$fm_normal_allowed_extensions <- function() "txt"
  env$fm_upload_limit_mb <- function() 10
  env$file_ingestion_valid_user_id <- function(...) TRUE
  env$SSO_ENABLED <- FALSE
  env$file_ingestion_submit_batch <- function(..., on_failure) {
    on_failure("hata", list())
    list(status = "started")
  }
  env$fm_dispatch_bulk_upload_batch(NULL, NULL, session, "7", function() TRUE,
    NULL, ctx, function(...) NULL)
  expect_identical(removed, list(list(id = "completed", session = session),
                                list(id = "failed", session = session)))
})

test_that("çakışan sayısal dosya kimliği yeni hedefi silmeye yetmez", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  for (ayni_zaman in c(FALSE, TRUE)) {
    root <- withr::local_tempdir()
    src <- file.path(root, "source")
    dest <- file.path(root, "target")
    writeLines("kaynak", src)
    degisti <- FALSE
    # Kimlik ve oluşturma zamanı birlikte çakışırsa eşit uzunlukta farklı baytlar kullan.
    yabanci <- if (ayni_zaman) "hedef!" else "kaynak"
    env$writeBin <- function(object, con, ...) {
      base::writeBin(object, con, ...)
      base::close(con)
      writeLines(yabanci, dest)
      degisti <<- TRUE
      stop("yazma hatası")
    }
    testthat::with_mocked_bindings({
      expect_false(env$.mergen_promote_copy_exclusive(src, dest))
      expect_true(degisti)
      expect_identical(readLines(dest), yabanci)
      expect_identical(readLines(src), "kaynak")
    }, file_info = function(...) data.frame(device_id = 1, inode = 2^54,
        birth_time = if (degisti && !ayni_zaman) 2 else 1), .package = "fs")
  }
})

test_that("aynı fiziksel anahtarlı daha kısa kaynak öneki silinmez", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "source")
  dest <- file.path(root, "target")
  writeBin(charToRaw("kaynak"), src)
  env$.mergen_promote_file_key <- function(...) list(device_id = 1, inode = 2^54)
  env$writeBin <- function(object, con, ...) {
    base::writeBin(object, con, ...)
    base::close(con)
    writeBin(charToRaw("kay"), dest)
    stop("yazma hatası")
  }
  expect_false(env$.mergen_promote_copy_exclusive(src, dest))
  expect_identical(readBin(dest, "raw", n = 10L), charToRaw("kay"))
})

test_that("temizlik sırasında hedef korunur ve hata başarı sayılmaz", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "source")
  dest <- file.path(root, "target")
  writeLines("kaynak", src)
  env$writeBin <- function(...) stop("yazma hatası")
  env$unlink <- function(x, ...) {
    writeLines("yeni dosya", dest)
    stop("temizlik hatası")
  }
  env$log_warn <- function(msg) message(msg)
  expect_message(expect_false(env$.mergen_promote_copy_exclusive(src, dest)), "temizlenemedi")
  expect_identical(readLines(dest), "yeni dosya")
  expect_identical(readLines(src), "kaynak")
})

test_that("ilk bağlantı başarısızsa özel kopya yabancı hedefi ezmez", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "kaynak")
  dest <- file.path(root, "İş")
  env$file.link <- function(...) FALSE
  writeLines("ölçüm", src)
  Sys.chmod(src, "0600", use_umask = FALSE)
  expect_true(env$.mergen_promote_copy_exclusive(src, dest))
  if (.Platform$OS.type != "windows") expect_identical(file.info(dest)$mode, file.info(src)$mode)
  writeLines("yabancı", dest)
  expect_false(env$.mergen_promote_copy_exclusive(src, dest))
  expect_identical(readLines(dest), "yabancı")
})

test_that("aynı anahtar ve aynı içerik boş hedefte de silme yetkisi vermez", {
  for (icerik in list(raw(), charToRaw("İçerik"))) {
    env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
    root <- withr::local_tempdir()
    src <- file.path(root, "kaynak")
    dest <- file.path(root, "Ölçüm")
    writeBin(icerik, src)
    env$.mergen_promote_file_key <- function(...) list(device_id = 1, inode = 2^54)
    env$close <- function(con) {
      yazici <- summary(con)$"can write" == "yes"
      base::close(con)
      if (yazici) {
        writeBin(icerik, dest)
        stop("kapanış başarısız")
      }
    }
    expect_false(env$.mergen_promote_copy_exclusive(src, dest))
    expect_true(file.exists(dest))
    if (file.exists(dest)) expect_identical(readBin(dest, "raw", n = 100), icerik)
  }
})

test_that("özel kopya kapanırken değişen ortak ad korunur", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "kaynak")
  dest <- file.path(root, "Ölçüm.png")
  writeBin(charToRaw("kaynak"), src)
  env$file.link <- function(...) FALSE
  env$close <- function(con) {
    yazici <- summary(con)$"can write" == "yes"
    base::close(con)
    if (yazici) {
      expect_false(file.exists(dest))
      writeBin(charToRaw("başkası"), dest)
      stop("kapanış doğrulanamadı")
    }
  }
  expect_false(env$.mergen_promote_copy_exclusive(src, dest))
  expect_identical(readBin(dest, "raw", 100L), charToRaw("başkası"))
  expect_setequal(list.files(root, all.files = TRUE, no.. = TRUE), basename(c(src, dest)))
})

test_that("yayın bağlantısı kurulamadığında ortak ad yazmaya açılmaz", {
  env <- .file_lifecycle_boundary_env("helpers_files_promote_target.R")
  root <- withr::local_tempdir()
  src <- file.path(root, "kaynak")
  dest <- file.path(root, "Ölçüm")
  writeBin(charToRaw("tamamı"), src)
  env$file.link <- function(...) FALSE
  testthat::local_mocked_bindings(link_create = function(...) stop("Bağlantı desteklenmiyor"), .package = "fs")
  env$writeBin <- function(object, con, ...) {
    if (identical(summary(con)$description, dest)) {
      base::writeBin(object[1], con)
      stop("Disk dolu")
    }
    base::writeBin(object, con, ...)
  }
  expect_false(env$.mergen_promote_copy_exclusive(src, dest))
  expect_setequal(list.files(root, all.files = TRUE, no.. = TRUE), "kaynak")
})
