# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-runtime-guards-behavior.R
# Açıklama: PK çalışma zamanı guard'ları (doğrudan çıkış kapısı, PSOCK
#           başlatma bütçesi, kalan istek bütçesi) için davranış testleri.
# ==============================================================================

# Guard yardımcılarını YALITILMIŞ bir ortama yükler; üretim tanımları
# `globalenv()`e SIZMAZ (tam paket çalıştırmasında dosya sırası bağımlılığı
# oluşturmamak için).
.pk_guard_env <- function() {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$pk_async_run_analysis <- function(request) list(status = "ok")
  env$execute_single_deep_query <- function(...) list(success = FALSE)
  for (dosya in c("helpers_pk_config.R", "helpers_pk_async_cancel.R",
                  "helpers_pk_runtime_guards.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya),
           encoding = "UTF-8", local = env)
  }
  env
}

test_that("v2 Derin Dusunme kanonik paket ve olgulari kullanir", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$pk_async_run_analysis <- function(request) list(status = "ok")
  env$pk_engine_is_v2 <- function(meta = NULL) TRUE
  env$.legacy_calls <- 0L
  env$generate_statistical_summary <- function(data, ...) {
    env$.legacy_calls <- env$.legacy_calls + 1L
    list(row_count = nrow(data), summary_text = "LEGACY", preview_data = data)
  }
  env$execute_single_deep_query <- evalq(function(query, user_prompt, session, rls_info,
                                                   detail_config, stop_check = NULL,
                                                   chat_history = NULL) {
    summary <- generate_statistical_summary(data.frame(Proje = c("A", "B"), Tutar = c(10, 20)))
    list(
      success = TRUE,
      row_count = summary$row_count,
      summary_text = summary$summary_text,
      preview_json = "legacy-preview",
      pk_observation = list(
        filters = list(list(column = "Proje", value = "A")),
        filter_status = "ok_filtered",
        authorized_rows = 3L
      )
    )
  }, env)
  env$.pk_result_effective_filters <- function(policy, filter_criteria) filter_criteria$filters
  env$pk_packet_build <- function(data, query, context) {
    list(
      scope = list(grain = query$meta$grain, authorized_rows = context$authorized_rows,
                   filtered_rows = context$filtered_rows),
      aggregation = query$meta$aggregation,
      units = query$meta$units,
      context = context,
      fact_registry = list(list(id = "F1", value = 30, unit = "TRY"))
    )
  }
  # STUB'LAR `...` KABUL EDER: uretim bu yardimcilari ek adlandirilmis
  # argumanlarla cagirabilir; sabit imzali bir stub o durumda "unused argument"
  # ile duser ve test, urun davranisi dogruyken KIRMIZI olurdu.
  env$pk_packet_render <- function(packet, ...) list(text = "KANONIK F1 TRY", mode = "full")
  env$pk_packet_all_facts <- function(packet, ...) packet$fact_registry

  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_runtime_guards.R"),
         encoding = "UTF-8", local = env)

  res <- env$execute_single_deep_query(
    query = list(
      id = "q1", name = "Q1", pre_aggregated_columns = character(0),
      meta = list(grain = "project", aggregation = "sum", units = "TRY")
    ),
    user_prompt = "A projesi", session = NULL, rls_info = list(),
    detail_config = list()
  )

  expect_true(res$success)
  expect_identical(env$.legacy_calls, 0L)
  expect_identical(res$summary_text, "KANONIK F1 TRY")
  expect_identical(res$preview_json, "{}")
  expect_identical(res$pk_packet$scope$grain, "project")
  expect_identical(res$pk_packet$aggregation, "sum")
  expect_identical(res$pk_packet$units, "TRY")
  expect_identical(res$pk_packet$context$authorized_rows, 3L)
  expect_length(res$pk_facts, 1L)
  expect_identical(res$pk_facts[[1]]$id, "F1")
})

test_that("dogrudan DB alt iscisi bloklanirken zorla sonlandirilabilir", {
  skip_if_not_installed("parallelly")
  skip_if_not_installed("future")

  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$pk_async_run_analysis <- function(request) list(status = "ok")
  env$execute_single_deep_query <- function(...) list(success = FALSE)
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_runtime_guards.R"),
         encoding = "UTF-8", local = env)

  cluster <- parallelly::makeClusterPSOCK(1L)
  old_plan <- future::plan()
  on.exit(try(future::plan(old_plan), silent = TRUE), add = TRUE)
  on.exit(try(env$.pk_p1_kill_cluster(cluster), silent = TRUE), add = TRUE)
  future::plan(future::cluster, workers = cluster)

  blocked <- future::future({ Sys.sleep(60); TRUE })
  Sys.sleep(0.2)
  started <- Sys.time()
  env$.pk_p1_kill_cluster(cluster)
  elapsed <- as.numeric(difftime(Sys.time(), started, units = "secs"))

  expect_lt(elapsed, 5)
  expect_error(future::value(blocked))
})

test_that("PSOCK baslatma BAGIMSIZ butce sarmalayicisindan gecer", {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$pk_async_run_analysis <- function(request) list(status = "ok")
  env$execute_single_deep_query <- function(...) list(success = FALSE)
  for (dosya in c("helpers_pk_config.R", "helpers_pk_async_cancel.R",
                  "helpers_pk_runtime_guards.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya),
           encoding = "UTF-8", local = env)
  }

  # `connectTimeout`/`timeout` yalnizca SOKET HAREKETSIZLIGINI sinirlar; Unix ve
  # macOS'ta askida bir el sikisma bu iki degerin USTUNDE bloke kalabilir.
  # Baslatma bu yuzden repo genelindeki bagimsiz butce sarmalayicisindan gecer.
  cagrildi <- FALSE
  kume_kurucu <- NULL
  env$pk_async_bounded_fs <- function(fn, deadline_at = NULL) {
    cagrildi <<- TRUE
    # `fn` YALNIZCA SAKLANIR, ÇAĞRILMAZ: küme kurulumunun gerçekten
    # ERTELENDİĞİNİ ve bütçe aşımında HİÇ çalıştırılmadığını kanıtlar.
    kume_kurucu <<- fn
    list(ok = FALSE, value = NULL, error = "reached elapsed time limit")
  }
  # NOT: `env$parallelly <- NULL` bağımlılığı KALDIRMAZ — ortamda değeri `NULL`
  # olan bir bağ oluşturur ve üretim kodu `parallelly::makeClusterPSOCK()`
  # biçiminde AD ALANI NİTELİKLİ çağırdığı için yerel bağ onu etkileyemez.
  # Gerçek kanıt yukarıdaki "kurucu çağrılmadı" iddiasıdır.

  # ALAN ADI ÜRETİMLE AYNI: anlık görüntü `started_at_epoch` yazar.
  istek <- list(deadline_sec = 30, started_at_epoch = as.numeric(Sys.time()),
                cancel_token = NULL, repo_root = tempdir())
  sonuc <- env$.pk_p1_run_direct_disposable(istek)

  expect_true(cagrildi)
  # Küme kurulumu SARMALAYICIYA devredilmiştir ve HİÇ çalıştırılmamıştır.
  expect_true(is.function(kume_kurucu))
  expect_null(sonuc$result)
  # Sarmalayıcı bütçeyi aşarsa küme KURULMAMIŞ sayılır; istek asılı kalmaz.
  expect_identical(sonuc$status, "bootstrap_failed")
})

test_that("kalan başlatma bütçesi GEÇEN SÜRE kadar KÜÇÜLÜR", {
  env <- .pk_guard_env()

  # `started_at_epoch` üretim anlık görüntüsünün alanıdır; eskiden bu yardımcı
  # `started_at` okuduğu için geçen süre HİÇ düşülmüyor ve bütçe tam
  # `deadline_sec` kalıyordu.
  taze <- env$.pk_p1_remaining_budget_sec(list(
    deadline_sec = 30, started_at_epoch = as.numeric(Sys.time())
  ))
  eski <- env$.pk_p1_remaining_budget_sec(list(
    deadline_sec = 30, started_at_epoch = as.numeric(Sys.time()) - 20
  ))

  expect_true(taze > eski)
  expect_true(eski <= 11)
  # Zaman damgası yoksa davranış DEĞİŞMEZ: tam süre döner.
  expect_identical(
    env$.pk_p1_remaining_budget_sec(list(deadline_sec = 30)),
    30
  )
  # PR #705 inceleme bulgusu: TÜKENMİŞ bütçe artık 1 saniyelik YENİ bir
  # başlatma izni üretmez. `max(kalan, 1)` süresi dolmuş bir isteğin
  # `makeClusterPSOCK()` çağırmasına ve kaynak tüketmesine izin veriyordu;
  # çağıran 0 değerini görüp tipli `deadline` sonucu döndürür.
  expect_identical(
    env$.pk_p1_remaining_budget_sec(list(
      deadline_sec = 5, started_at_epoch = as.numeric(Sys.time()) - 600
    )),
    0
  )
})

test_that("temiz işçi havuz kararında ortam anlık görüntüsüne öncelik verir", {
  e <- .pk_guard_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_db_pool.R"), local = e, encoding = "UTF-8")
  giris <- unserialize(serialize(e$.pk_p1_worker_entry(), NULL))
  ortam <- environment(giris)
  parent.env(ortam) <- baseenv()
  for (x in c(TRUE, FALSE)) {
    ayar <- list(mergen.db.pool_enabled = !x, "env:MERGEN_DB_POOL_ENABLED" = if (x) "evet" else "off")
    expect_identical(ortam$.pk_p1_pool_enabled_for_request(list(db_pool_options = ayar)), x)
  }
})
