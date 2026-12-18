.cancellation_env <- function() {
  env <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_future_dispatch.R"),
         encoding = "UTF-8", local = env)
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_cancellation.R"),
         encoding = "UTF-8", local = env)
  env
}

test_that("kalıcı işin geri alımı karantinadaki süreç ölmeden başlamaz", {
  env <- .cancellation_env()
  alive <- TRUE
  rejected <- notified <- 0L
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  env$mergen_cancellable_worker_launch <- function(...) list(
    is_alive = function() alive, kill_tree = function(...) FALSE,
    kill = function(...) FALSE)
  current <- TRUE
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() current,
    lane = "durable", on_uncertain = function(e) {
      expect_match(conditionMessage(e), "karantinada")
      notified <<- notified + 1L
    }), function(e) rejected <<- rejected + 1L)
  env$mergen_cancellable_worker_tick()
  current <- FALSE
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_true(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$quarantined)
  expect_identical(rejected, 0L)
  expect_identical(notified, 1L)
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$next_probe <- Sys.time() - 1
  env$mergen_cancellable_worker_tick()
  expect_identical(notified, 1L)
  alive <- FALSE
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$next_probe <- Sys.time() - 1
  env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_identical(rejected, 1L)
  expect_identical(notified, 1L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("karantina geri çağrısının gönderdiği iş havuz yayını sırasında kaybolmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- character()
  retry_alive <- TRUE
  env$mergen_cancellable_worker_launch <- function(payload) {
    name <- rawToChar(payload)
    launched <<- c(launched, name)
    list(is_alive = function() if (name == "retry") retry_alive else TRUE,
      kill_tree = function(...) FALSE, kill = function(...) FALSE,
      get_result = function() "completed")
  }
  current <- TRUE
  completed <- NULL
  notified <- 0L
  env$mergen_cancellable_worker_promise(charToRaw("durable"), function() current,
    lane = "durable", on_uncertain = function(error) {
      notified <<- notified + 1L
      promises::then(env$mergen_cancellable_worker_promise(charToRaw("retry"), function() TRUE),
        function(result) completed <<- result)
    })
  env$mergen_cancellable_worker_tick()
  current <- FALSE
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  expect_identical(notified, 1L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 2L)
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, c("durable", "retry"))
  retry_alive <- FALSE
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_identical(completed, "completed")
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 1L)
})

test_that("iptal kuyruğu iki süreci aşmaz ve bayat bekleyen işi başlatmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  current <- rep(TRUE, 4)
  launched <- list()
  env$mergen_cancellable_worker_launch <- function(payload) {
    process <- new.env()
    process$alive <- TRUE
    process$is_alive <- function() process$alive
    process$kill <- function(...) { process$alive <- FALSE; TRUE }
    process$get_result <- function() as.integer(payload)
    launched[[length(launched) + 1L]] <<- process
    process
  }
  env$mergen_cancellable_worker_schedule <- function(...) function() NULL
  errors <- 0L
  for (i in 1:4) local({
    id <- i
    promises::catch(env$mergen_cancellable_worker_promise(as.raw(id), function() current[id]),
                    function(e) errors <<- errors + 1L)
  })
  env$mergen_cancellable_worker_tick()
  expect_length(launched, 2L)
  current[c(1, 3)] <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_false(launched[[1]]$alive)
  expect_length(launched, 3L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 2L)
  for (i in 1:20) later::run_now(0)
  expect_identical(errors, 2L)
})

test_that("sonlanmayan eski süreç kapasitesini ve kirasını korur", {
  env <- .cancellation_env()
  callbacks <- list()
  env$mergen_cancellable_worker_schedule <- function(func, ...) {
    callbacks[[length(callbacks) + 1L]] <<- func
    function() NULL
  }
  process <- new.env()
  process$alive <- TRUE
  process$is_alive <- function() process$alive
  process$kill <- function(...) stop("sonlandırma başarısız")
  released <- 0L
  env$mergen_retire_process(process, function() released <<- released + 1L)
  expect_identical(released, 0L)
  expect_length(callbacks, 1L)
  process$alive <- FALSE
  callbacks[[1]]()
  expect_identical(released, 1L)
})

test_that("iptal kuyruğu doluyken sınırsız görev kabul etmez", {
  env <- .cancellation_env()
  env$.MERGEN_CANCELLABLE_WORKERS$jobs <- rep(list(new.env()), 34L)
  failure <- NULL
  p <- env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  expect_true(promises::is.promise(p))
  promises::catch(p, function(e) failure <<- e)
  for (i in 1:20) later::run_now(0)
  expect_match(conditionMessage(failure), "kuyruğu dolu")
})

test_that("yardımcı işler sohbet için ayrılan bekleme kapasitesini tüketmez", {
  env <- .cancellation_env()
  env$.MERGEN_CANCELLABLE_WORKERS$jobs <- rep(list(new.env()), 32L)
  failure <- NULL
  p <- env$mergen_cancellable_worker_promise(raw(), function() TRUE, priority = 2L)
  expect_true(promises::is.promise(p))
  promises::catch(p, function(e) failure <<- e)
  for (i in 1:20) later::run_now(0)
  expect_match(conditionMessage(failure), "kuyruğu dolu")
})

test_that("izlenen iptal işi canlı oturum kapanışını işçiye serileştirmez", {
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_monitor.R"),
         encoding = "UTF-8", local = env)
  captured <- NULL
  env$mergen_cancellable_worker_promise <- function(payload, ...) {
    captured <<- unserialize(payload)
    promises::promise_resolve(captured())
  }
  task <- local({
    unused_session <- new.env()
    value <- "düz veri"
    function() value
  })
  env$tracked_future_promise(task, cancel_check = function() TRUE)
  expect_identical(captured(), "düz veri")
  expect_false(exists("unused_session", environment(captured), inherits = FALSE))
  expect_false(exists("task_fn", environment(captured), inherits = FALSE))
  for (i in 1:20) later::run_now(0)
})

test_that("çalışan iptal işi ağ veya yerli çağrının dönmesini beklemeden sonlanır", {
  if (!requireNamespace("callr", quietly = TRUE)) skip("Bağımsız süreç desteği kullanılamıyor")
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_monitor.R"),
         encoding = "UTF-8", local = env)
  marker <- withr::local_tempfile()
  current <- TRUE
  error <- NULL
  p <- env$tracked_future_promise(function() {
    writeLines(as.character(Sys.getpid()), marker)
    Sys.sleep(30)
    TRUE
  }, dependency_mode = "explicit", globals = list(marker = marker),
  cancel_check = function() current)
  promises::catch(p, function(e) error <<- e)
  deadline <- Sys.time() + 15
  while (!file.exists(marker) && is.null(error) && Sys.time() < deadline) later::run_now(0.05)
  expect_true(file.exists(marker))
  process <- env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$process
  current <- FALSE
  started <- Sys.time()
  deadline <- started + 5
  while (is.null(error) && Sys.time() < deadline) later::run_now(0.05)
  expect_s3_class(error, "error")
  expect_false(process$is_alive())
  expect_lt(as.numeric(difftime(Sys.time(), started, units = "secs")), 5)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("bağımsız işçi iç içe yardımcıların bildirdiği paketleri yükler", {
  if (!requireNamespace("callr", quietly = TRUE)) skip("Bağımsız süreç desteği kullanılamıyor")
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_monitor.R"),
         encoding = "UTF-8", local = env)
  helper <- function(value) digest(value, algo = "xxhash64")
  environment(helper) <- globalenv()
  result <- error <- NULL
  p <- env$tracked_future_promise(function() helper("veri"),
    dependency_mode = "explicit", globals = list(helper = helper),
    packages = "digest", cancel_check = function() TRUE)
  promises::then(p, function(value) result <<- value, function(e) error <<- e)
  deadline <- Sys.time() + 15
  while (is.null(result) && is.null(error) && Sys.time() < deadline) later::run_now(0.05)
  expect_null(error)
  expect_identical(result, digest::digest("veri", algo = "xxhash64"))
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("istek işçisi sohbet değişimi, durdurma ve oturum kapanışında geçersizleşir", {
  env <- new.env(parent = globalenv())
  for (file in c("helpers_user_session_identity.R", "helpers_send_message_request_lifecycle.R",
                 "helpers_async_result_guard.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", file), encoding = "UTF-8", local = env)
  }
  for (change in c("chat", "stop", "owner", "end")) {
    shiny::testServer(function(input, output, session) NULL, {
      session$userData$user_id <- 7L
      session$userData$kimlik_sahibi <- 7L
      active <- shiny::reactiveVal("A")
      stopped <- shiny::reactiveVal(FALSE)
      values <- shiny::reactiveValues(current_chat_id = "chat_A")
      remove <- env$mergen_bind_request_owner_cleanup(session, active, "A", function() NULL,
                                                      values, stopped)
      current <- session$userData$llm_worker_guard
      expect_true(current())
      if (change == "chat") values$current_chat_id <- "chat_B"
      if (change == "stop") stopped(TRUE)
      if (change == "owner") session$userData$kimlik_nesli <- 1L
      if (change == "end") session$close()
      expect_false(current())
      remove()
    })
  }
})

test_that("bekleme süresi yürütme süresini tüketmez ve kapasite yapılandırılır", {
  withr::local_options(mergen.cancellable_workers = 3L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- 0L
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- launched + 1L
    list(is_alive = function() TRUE)
  }
  for (i in 1:4) env$mergen_cancellable_worker_promise(as.raw(i), function() TRUE, timeout = 1, queue_timeout = 300)
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[4]]$created <- Sys.time() - 100
  queued <- env$.MERGEN_CANCELLABLE_WORKERS$jobs[[4]]
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, 3L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 4L)
  expect_null(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[4]]$started)
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$process <- list(is_alive = function() FALSE, get_result = function() 1)
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, 4L)
  expect_false(queued$cancelled)
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$process <- list(is_alive = function() FALSE, get_result = function() 1)
  env$mergen_cancellable_worker_tick()
  expect_true(!is.null(queued$started))
})

test_that("bozuk süreç tanıtıcısı ölüm doğrulanana kadar kapasiteyi korur", {
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  kills <- 0L
  env$mergen_cancellable_worker_launch <- function(payload) list(
    is_alive = function() stop("tanıtıcı kapalı"),
    kill_tree = function() kills <<- kills + 1L,
    kill = function(...) kills <<- kills + 1L)
  errors <- 0L
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() TRUE),
    function(e) errors <<- errors + 1L)
  env$mergen_cancellable_worker_tick()
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  # Karantinada söz bir kez sonuçlanır, süreç yuvası ölüm kanıtlanana dek tutulur.
  expect_identical(errors, 1L)
  expect_identical(kills, 2L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 1L)
  expect_true(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$quarantined)
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$process$is_alive <- function() FALSE
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$next_probe <- Sys.time() - 1
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_identical(errors, 1L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("yüksek stdout ve stderr çıktısı bağımsız işçiyi kilitlemez", {
  skip_if_not_installed("callr")
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_worker_monitor.R"),
         encoding = "UTF-8", local = env)
  result <- error <- NULL
  p <- env$tracked_future_promise(function() {
    for (i in 1:300) {
      cat(strrep("x", 8192), "\n")
      cat(strrep("y", 8192), "\n", file = stderr())
    }
    42L
  }, dependency_mode = "explicit", globals = list(), cancel_check = function() TRUE)
  promises::then(p, function(value) result <<- value, function(e) error <<- e)
  deadline <- Sys.time() + 20
  while (is.null(result) && is.null(error) && Sys.time() < deadline) later::run_now(0.05)
  expect_null(error)
  expect_identical(result, 42L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("kuyruk yaşı yürütme son tarihinden bağımsız ve sınırlıdır", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- 0L
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- launched + 1L
    list(is_alive = function() TRUE)
  }
  errors <- 0L
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() TRUE, timeout = 14400), function(e) NULL)
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() TRUE, timeout = 30, priority = 2L,
    queue_timeout = 10), function(e) errors <<- errors + 1L)
  env$mergen_cancellable_worker_tick()
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[2]]$created <- Sys.time() - 11
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_identical(launched, 1L)
  expect_identical(errors, 1L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 1L)
})

test_that("callr çocuğunun anlamsal hatası çağırana ulaşır", {
  skip_if_not_installed("callr")
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_worker_monitor.R"), encoding = "UTF-8", local = env)
  error <- NULL
  p <- env$tracked_future_promise(function() stop(errorCondition("RATE_LIMIT: x", class = "mergen_stale_prompt")),
    dependency_mode = "explicit",
    globals = list(), cancel_check = function() TRUE)
  promises::catch(p, function(e) error <<- e)
  deadline <- Sys.time() + 15
  while (is.null(error) && Sys.time() < deadline) later::run_now(0.05)
  expect_s3_class(error, "mergen_stale_prompt")
  expect_match(conditionMessage(error), "RATE_LIMIT: x", fixed = TRUE)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("callr gönderimi kendi havuzunu ve yapılandırılmış son tarihi kullanır", {
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_worker_monitor.R"), encoding = "UTF-8", local = env)
  received <- NULL
  env$mergen_cancellable_worker_promise <- function(payload, current, timeout, priority, queue_timeout, lane, on_uncertain) {
    received <<- list(timeout = timeout, queue = queue_timeout, lane = lane)
    promises::promise_resolve(TRUE)
  }
  old <- future::plan()
  on.exit(future::plan(old), add = TRUE)
  future::plan(future::sequential)
  env$tracked_future_promise(function() TRUE, task_type = "claude_code_document_summary",
    globals = list(), dependency_mode = "explicit", cancel_check = function() TRUE, execution_timeout = 14400)
  # Kabul edilmiş doküman özeti kalıcı şeritte, yürütme bütçesi kadar bekleyebilir.
  expect_equal(received$timeout, 14400)
  expect_equal(received$queue, 14400)
  expect_identical(received$lane, "durable")
  env$tracked_future_promise(function() TRUE, task_type = "llm_true_streaming",
    globals = list(), dependency_mode = "explicit", cancel_check = function() TRUE)
  expect_equal(received$queue, 300)
  expect_identical(received$lane, "interactive")
  env$tracked_future_promise(function() TRUE, task_type = "claude_code_run_outputs",
    globals = list(), dependency_mode = "explicit", cancel_check = function() TRUE)
  expect_identical(received$lane, "durable")
  env$mergen_cancellable_worker_available <- function(...) TRUE
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_claude_code_dir_listing_async.R"), encoding = "UTF-8", local = env)
  expect_true(env$cc_dir_listing_async_available())
})


test_that("Yolaç temizlik kilidi canlıyken alınmaz, sert ölümden sonra kurtarılır", {
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_claude_code_codex_runtime_lock.R"), encoding = "UTF-8", local = env)
  env$.cc_codex_guard_check <- function(guard) invisible(TRUE)
  lock <- file.path(withr::local_tempdir(), "cleanup.lock")
  ready <- withr::local_tempfile()
  process <- callr::r_bg(function(root, lock, ready) {
    source(file.path(root, "R/utils_common.R"), encoding = "UTF-8")
    source(file.path(root, "R/helpers_process_ownership.R"), encoding = "UTF-8")
    source(file.path(root, "R/helpers_claude_code_codex_runtime_lock.R"), encoding = "UTF-8")
    assign(".cc_codex_guard_check", function(guard) invisible(TRUE), envir = globalenv())
    token <- .cc_codex_acquire_dir_lock(lock)
    stopifnot(nzchar(token))
    file.create(ready)
    Sys.sleep(60)
  }, args = list(root = resolve_repo_root_for_tests(), lock = lock, ready = ready))
  withr::defer(try(process$kill(), silent = TRUE))
  deadline <- Sys.time() + 10
  while (!file.exists(ready) && process$is_alive() && Sys.time() < deadline) Sys.sleep(0.01)
  expect_true(file.exists(ready))
  # Yaşlanmış ama canlı sahip çalınmaz (eşik 1 sn, marker 1.5 sn yaşlı).
  Sys.sleep(1.5)
  expect_identical(env$.cc_codex_acquire_dir_lock(lock, attempts = 0L, stale_sec = 1), "")
  process$kill(); process$wait(timeout = 5000)
  expect_false(process$is_alive())
  token <- env$.cc_codex_acquire_dir_lock(lock, attempts = 1L)
  expect_true(nzchar(token))
  expect_true(env$.cc_codex_reap_dir_lock(lock, token))
})

test_that("kök ölü raporlansa da süreç ağacı temizlenir ve ölüm açık FALSE ile kanıtlanır", {
  env <- .cancellation_env()
  tree <- 0L
  root_dead <- list(is_alive = function() FALSE, kill_tree = function() tree <<- tree + 1L,
                    kill = function(...) stop("kök zaten ölü"))
  expect_true(env$mergen_process_stop(root_dead))
  expect_identical(tree, 1L)
  unknown <- list(is_alive = function() stop("tanıtıcı kapalı"), kill_tree = function() NULL,
                  kill = function(...) NULL)
  expect_false(env$mergen_process_stop(unknown))
})

test_that("sorgulanamayan tanıtıcı PID düzeyinde kanıtlanır; PID de bilinmiyorsa NA kalır", {
  env <- .cancellation_env()
  env$mergen_pid_status <- function(pid, host, since = NULL, slack = 300) if (identical(pid, 41L)) FALSE else NA
  gone <- list(is_alive = function() stop("kapalı"), get_pid = function() 41L, get_start_time = function() Sys.time())
  expect_false(env$mergen_process_status(gone))
  unknown <- list(is_alive = function() stop("kapalı"), get_pid = function() 42L)
  expect_true(is.na(env$mergen_process_status(unknown)))
})

test_that("ölümü doğrulanamayan süreç kaynağını tutar ama terminal bildirimi bir kez alır", {
  env <- .cancellation_env()
  callbacks <- list()
  env$mergen_cancellable_worker_schedule <- function(func, delay) {
    callbacks[[length(callbacks) + 1L]] <<- list(func = func, delay = delay)
    function() NULL
  }
  alive <- NA
  process <- list(is_alive = function() if (is.na(alive)) stop("bilinmiyor") else alive,
                  kill_tree = function() NULL, kill = function(...) NULL)
  released <- uncertain <- 0L
  env$mergen_retire_process(process, function() released <<- released + 1L,
                            on_uncertain = function() uncertain <<- uncertain + 1L)
  for (i in 1:4) callbacks[[length(callbacks)]]$func()
  expect_identical(released, 0L)
  expect_identical(uncertain, 1L)
  expect_lte(callbacks[[length(callbacks)]]$delay, 30)
  alive <- FALSE
  callbacks[[length(callbacks)]]$func()
  expect_identical(released, 1L)
  expect_identical(uncertain, 1L)
})

test_that("sonlandırılamayan süreç ölene dek fiziksel yuva tutar, sözü bir kez sonuçlanır", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- 0L
  zombie <- new.env()
  zombie$alive <- TRUE
  zombie$is_alive <- function() zombie$alive
  zombie$kill_tree <- function() NULL
  zombie$kill <- function(...) stop("sonlandırma reddedildi")
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- launched + 1L
    if (launched == 1L) zombie else list(is_alive = function() TRUE)
  }
  settled <- list()
  current <- TRUE
  promises::then(env$mergen_cancellable_worker_promise(raw(), function() current),
                 function(v) settled[[length(settled) + 1L]] <<- "ok",
                 function(e) settled[[length(settled) + 1L]] <<- conditionMessage(e))
  env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, 1L)
  current <- FALSE
  for (i in 1:6) env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  # Karantinadaki canlı olabilecek süreç yerine ikinci süreç başlatılmaz.
  expect_true(isTRUE(env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$quarantined))
  expect_identical(launched, 1L)
  expect_length(settled, 1L)
  expect_match(settled[[1]], "karantinada")
  expect_length(env$.mergen_cancellable_live_jobs(), 1L)
  expect_false(env$mergen_cancellable_worker_admissible("interactive"))
  # Ölüm kanıtlanınca yuva bırakılır; söz yeniden sonuçlanmaz.
  zombie$alive <- FALSE
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$next_probe <- Sys.time() - 1
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_identical(launched, 2L)
  expect_length(settled, 1L)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 1L)
})

test_that("şeritler yapılandırılan toplam süreç sınırını çoğaltmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- character()
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- c(launched, rawToChar(payload))
    list(is_alive = function() TRUE)
  }
  for (i in 1:3) env$mergen_cancellable_worker_promise(charToRaw(paste0("alim", i)), function() TRUE, lane = "durable")
  for (i in 1:3) env$mergen_cancellable_worker_promise(charToRaw(paste0("sohbet", i)), function() TRUE)
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  expect_identical(env$mergen_cancellable_worker_capacity(), 2L)
  expect_setequal(launched, c("alim1", "sohbet1"))
  expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), 2L)
})

test_that("bir şeridin kuyruğu dolu olsa da diğer şerit iş kabul eder", {
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  sohbet <- lapply(1:34, function(i) { job <- new.env(); job$lane <- "interactive"; job })
  env$.MERGEN_CANCELLABLE_WORKERS$jobs <- sohbet
  failure <- NULL
  p <- env$mergen_cancellable_worker_promise(raw(), function() TRUE, lane = "durable")
  promises::catch(p, function(e) failure <<- e)
  for (i in 1:20) later::run_now(0)
  expect_null(failure)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 35L)
})

test_that("zaman aşımı, kuyruk zaman aşımı ve kullanıcı iptali ayrı bildirilir", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  env$mergen_cancellable_worker_launch <- function(payload) {
    process <- new.env()
    process$alive <- TRUE
    process$is_alive <- function() process$alive
    process$kill_tree <- function() process$alive <- FALSE
    process
  }
  messages <- character()
  record <- function(e) messages <<- c(messages, conditionMessage(e))
  current <- TRUE
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() current, timeout = 1), record)
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() TRUE, queue_timeout = 1), record)
  env$mergen_cancellable_worker_tick()
  jobs <- env$.MERGEN_CANCELLABLE_WORKERS$jobs
  jobs[[1]]$started <- Sys.time() - 5
  jobs[[2]]$created <- Sys.time() - 5
  env$mergen_cancellable_worker_tick()
  promises::catch(env$mergen_cancellable_worker_promise(raw(), function() current), record)
  env$mergen_cancellable_worker_tick()
  current <- FALSE
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_length(messages, 3L)
  expect_match(messages[[1]], "^TIMEOUT:")
  expect_match(messages[[2]], "kuyru", fixed = TRUE)
  expect_false(grepl("TIMEOUT", messages[[2]]))
  expect_match(messages[[3]], "iptal edildi", fixed = TRUE)
})

test_that("kalıcı işler etkileşimli şeridin kapasitesini tüketmez", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- character()
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- c(launched, rawToChar(payload))
    list(is_alive = function() TRUE)
  }
  env$mergen_cancellable_worker_promise(charToRaw("alim"), function() TRUE, lane = "durable")
  env$mergen_cancellable_worker_promise(charToRaw("alim2"), function() TRUE, lane = "durable")
  env$mergen_cancellable_worker_promise(charToRaw("sohbet"), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_setequal(launched, c("alim", "sohbet"))
  expect_false(env$mergen_cancellable_worker_admissible("durable"))
  expect_false(env$mergen_cancellable_worker_admissible("interactive"))
})


test_that("tek fiziksel işçi iki şeridi öncelikle ve sırayla çalıştırır", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  processes <- list()
  launched <- character()
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- c(launched, rawToChar(payload))
    p <- new.env(); p$alive <- TRUE
    p$is_alive <- function() p$alive
    p$get_result <- function() TRUE
    processes[[length(processes) + 1L]] <<- p
    p
  }
  failure <- NULL
  promises::catch(env$mergen_cancellable_worker_promise(charToRaw("kalici"), function() TRUE,
    lane = "durable", priority = 2L), function(e) failure <<- e)
  env$mergen_cancellable_worker_promise(charToRaw("sohbet"), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, "sohbet")
  expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), 1L)
  processes[[1]]$alive <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, c("sohbet", "kalici"))
  expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), 1L)
  processes[[2]]$alive <- FALSE
  env$mergen_cancellable_worker_tick()
  for (i in 1:20) later::run_now(0)
  expect_null(failure)
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
  expect_true(env$mergen_cancellable_worker_admissible("durable"))
})

test_that("sohbet boş kalıcı yuvayı ödünç alır; bekleyen kalıcı iş sonraki yuvayı alır", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  launched <- character()
  processes <- list()
  env$mergen_cancellable_worker_launch <- function(payload) {
    launched <<- c(launched, rawToChar(payload))
    process <- new.env()
    process$alive <- TRUE
    process$is_alive <- function() process$alive
    process$get_result <- function() TRUE
    processes[[length(processes) + 1L]] <<- process
    process
  }
  for (name in c("sohbet1", "sohbet2"))
    env$mergen_cancellable_worker_promise(charToRaw(name), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, c("sohbet1", "sohbet2"))
  env$mergen_cancellable_worker_promise(charToRaw("sohbet3"), function() TRUE)
  env$mergen_cancellable_worker_promise(charToRaw("alim"), function() TRUE, lane = "durable")
  env$mergen_cancellable_worker_tick()
  expect_length(launched, 2L)
  expect_false(env$mergen_cancellable_worker_admissible("interactive"))
  processes[[1]]$alive <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_identical(launched, c("sohbet1", "sohbet2", "alim"))
  expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), 2L)
})

test_that("alım kuyruğundaki yükleme sonraki boş yuvayı sohbetten önce alır", {
  for (total in c(2L, 3L, 4L)) {
    withr::local_options(mergen.cancellable_workers = total)
    env <- .cancellation_env()
    for (file in c("helpers_process_ownership.R", "helpers_file_ingestion_queue.R"))
      source(file.path(resolve_repo_root_for_tests(), "R", file), encoding = "UTF-8", local = env)
    env$mergen_cancellable_worker_schedule <- function(...) NULL
    launched <- character()
    processes <- list()
    env$mergen_cancellable_worker_launch <- function(payload) {
      launched <<- c(launched, rawToChar(payload))
      process <- new.env()
      process$alive <- TRUE
      process$is_alive <- function() process$alive
      process$get_result <- function() TRUE
      processes[[length(processes) + 1L]] <<- process
      process
    }
    for (i in seq_len(total + 2L))
      env$mergen_cancellable_worker_promise(charToRaw(paste0("sohbet", i)), function() TRUE)
    env$mergen_cancellable_worker_tick()
    expect_length(launched, total)
    expect_true(env$file_ingestion_enqueue(list(queued_at = Sys.time(), run = function(job) {
      env$mergen_cancellable_worker_promise(charToRaw("alim"), function() TRUE, lane = "durable")
    })))
    processes[[1L]]$alive <- FALSE
    # İşçi yoklaması alım pompasından önce gelse de boş yuva korunur.
    for (i in 1:3) env$mergen_cancellable_worker_tick()
    expect_length(launched, total)
    expect_true(env$mergen_cancellable_worker_admissible("durable"))
    env$file_ingestion_pump()
    expect_length(env$.file_ingestion_state()$pending, 0L)
    env$mergen_cancellable_worker_tick()
    expect_identical(tail(launched, 1L), "alim")
    expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), total)
    processes[[length(processes)]]$alive <- FALSE
    env$mergen_cancellable_worker_tick()
    expect_identical(tail(launched, 1L), paste0("sohbet", total + 1L))
    expect_identical(env$.mergen_cancellable_running(env$.MERGEN_CANCELLABLE_WORKERS$jobs), total)
    for (i in 1:10) later::run_now(0)
  }
})

test_that("soğuk işçi aynı görev yükünde her isteğin güncel ayarını alır", {
  env <- .cancellation_env()
  task <- function() Sys.getenv("MERGEN_MAX_OUTPUT_TOKENS", unset = NA_character_)
  environment(task) <- new.env(parent = baseenv())
  payload <- serialize(task, NULL)
  withr::local_envvar(c(MERGEN_MAX_OUTPUT_TOKENS = "4096"))
  for (deger in c("4096", NA_character_, "8192")) {
    if (is.na(deger)) Sys.unsetenv("MERGEN_MAX_OUTPUT_TOKENS") else Sys.setenv(MERGEN_MAX_OUTPUT_TOKENS = deger)
    isci <- env$mergen_cancellable_worker_launch(payload)
    tryCatch({
      isci$wait(10000L)
      expect_identical(isci$get_result(), deger)
    }, finally = env$mergen_process_stop(isci))
  }
})

test_that("hazır akış işçisi ilk yoklamayı beklemeden tek istem alır ve çıkar", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  denetim <- NULL
  env$mergen_cancellable_worker_schedule <- function(callback, delay) {
    if (delay == 30) denetim <<- callback
  }
  # Hazırlık sırasında kalıtılan üç değer de teslimde değişmeli.
  withr::local_envvar(c(MERGEN_LLM_TIMEOUT_SEC = "15", MERGEN_MAX_OUTPUT_TOKENS = "2048",
                       MERGEN_REASONING_DEBUG = "TRUE"))
  state$warming <- TRUE
  env$mergen_stream_worker_prepare()
  worker <- state$standby
  on.exit(if (!is.null(worker)) env$mergen_process_stop(worker), add = TRUE)
  state$warming <- FALSE
  expect_s3_class(worker, "r_session")
  expect_identical(worker$poll_process(10000L), "ready")
  pid <- worker$get_pid()
  withr::local_envvar(c(MERGEN_LLM_TIMEOUT_SEC = "60", MERGEN_MAX_OUTPUT_TOKENS = "",
                       MERGEN_REASONING_DEBUG = NA_character_))
  task <- function() {
    signalCondition(structure(list(message = "ilerleme"), class = c("callr_message", "condition")))
    list(Sys.getpid(), identical(veri, rep(as.raw(1:250), 5000L)), all(c("curl", "jsonlite", "logger") %in% loadedNamespaces()),
         unname(Sys.getenv(c("MERGEN_LLM_TIMEOUT_SEC", "MERGEN_MAX_OUTPUT_TOKENS", "MERGEN_REASONING_DEBUG"), unset = NA_character_)))
  }
  environment(task) <- list2env(list(veri = rep(as.raw(1:250), 5000L)), parent = globalenv())
  soguk <- env$mergen_cancellable_worker_launch(serialize(task, NULL))
  on.exit(env$mergen_process_stop(soguk), add = TRUE)
  soguk$wait(10000L)
  # Windows'ta Sys.setenv ile boş değer atamak değişkeni kaldırır.
  beklenen <- unname(Sys.getenv(c("MERGEN_LLM_TIMEOUT_SEC", "MERGEN_MAX_OUTPUT_TOKENS",
                                  "MERGEN_REASONING_DEBUG"), unset = NA_character_))
  bos <- if (.Platform$OS.type == "windows") NA_character_ else ""
  expect_identical(beklenen, c("60", bos, NA_character_))
  expect_identical(soguk$get_result()[[4]], beklenen)
  payload <- structure(serialize(task, NULL), mergen_sse = TRUE)
  # Birinci yuvadaki yazı, model işçisinin çıkışına kadar tamamlanamaz.
  writing <- TRUE
  env$mergen_cancellable_worker_launch <- function(payload) {
    list(is_alive = function() writing, get_result = function() TRUE)
  }
  env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  env$mergen_cancellable_worker_tick()
  response <- NULL
  promises::then(env$mergen_cancellable_worker_promise(payload, function() TRUE),
                 function(value) response <<- value)
  expect_null(state$standby)
  expect_identical(state$jobs[[2L]]$process, worker)
  expect_false(any(vapply(as.list(environment(denetim)), identical, logical(1), worker)))
  denetim()
  worker$wait(10000L)
  expect_false(worker$is_alive())
  env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_identical(response, list(pid, TRUE, TRUE, beklenen))
  expect_length(state$jobs, 1L)
  writing <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_length(state$jobs, 0L)
})

test_that("hazır akış işçisi sıradaki kayıt işinin tek yuvasını alamaz", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  alive <- TRUE
  state$standby <- list(is_alive = function() alive, get_state = function() "idle",
                        kill_tree = function() NULL, kill = function(...) NULL)
  # Ham yükü yerel kod sayfasında yeniden yorumlamadan, çağrı başına ayrı karşılaştır.
  started <- list()
  env$mergen_cancellable_worker_launch <- function(payload) {
    started <<- c(started, list(as.raw(payload)))
    list(is_alive = function() TRUE)
  }
  env$mergen_cancellable_worker_promise(charToRaw("kayıt"), function() TRUE)
  env$mergen_cancellable_worker_promise(structure(raw(), mergen_sse = TRUE), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_length(started, 0L)
  expect_false(is.null(state$standby))
  alive <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_identical(started, list(charToRaw("kayıt")))
  expect_null(state$standby)
  expect_null(state$jobs[[2L]]$process)
})

test_that("bayat istem hazır sürece iletilmez ve belirsiz teslim tekrarlanmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  env$mergen_cancellable_worker_launch <- function(...) fail("Belirsiz teslim soğuk işçide tekrarlandı")
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  calls <- failures <- 0L
  alive <- TRUE
  state$standby <- list(is_alive = function() alive, get_state = function() "idle",
                        kill_tree = function() alive <<- FALSE,
                        call = function(...) { calls <<- calls + 1L; stop("bağlantı kesildi") })
  send <- function(valid) promises::catch(env$mergen_cancellable_worker_promise(
    structure(raw(), mergen_sse = TRUE), function() valid), function(e) failures <<- failures + 1L)
  send(FALSE)
  env$mergen_cancellable_worker_tick()
  expect_identical(calls, 0L)
  send(TRUE)
  expect_identical(calls, 1L)
  expect_null(state$standby)
  env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_false(alive)
  expect_identical(calls, 1L)
  expect_identical(failures, 2L)
  expect_length(state$jobs, 0L)
})

test_that("hazır teslim şerit kotasını, önceliği ve karantinayı gözetir", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  yer <- function(...) env$.mergen_cancellable_has_room(list(...), "interactive", priority = 0L)
  alim <- list(lane = "durable", process = TRUE)
  bekleyen <- list(lane = "interactive", priority = 0L)
  expect_true(yer(alim))
  expect_false(yer(alim, bekleyen))
  expect_false(yer(bekleyen))
  expect_true(yer(alim, list(lane = "durable", priority = 0L)))
  expect_true(yer(list(lane = "interactive", priority = 2L)))
  expect_true(yer(alim, list(process = TRUE, finished = TRUE)))
  expect_false(yer(alim, list(process = TRUE, finished = TRUE, quarantined = TRUE)))
})

test_that("çıkışı belirsiz boş işçi kapasiteyi tutar ve bir daha istem almaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  canli <- TRUE
  state$standby <- list(is_alive = function() canli, get_state = function() "idle",
                        kill_tree = function() NULL, kill = function(...) NULL)
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  sayi <- 0L
  env$mergen_cancellable_worker_launch <- function(...) {
    sayi <<- sayi + 1L
    list(is_alive = function() TRUE)
  }
  for (i in 1:2) env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_identical(sayi, 1L)
  expect_false(env$mergen_stream_worker_ready(state$standby))
  canli <- NA
  env$mergen_cancellable_worker_tick()
  expect_identical(sayi, 1L)
  canli <- FALSE
  env$mergen_cancellable_worker_tick()
  expect_identical(sayi, 2L)
  expect_null(state$standby)
})

test_that("bozuk oturum emekliye ayrılır, yeniden yükleme sahipliği korur ve tek yuvada hazırlık durur", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  state$warming <- TRUE
  canli <- TRUE
  state$standby <- list(is_alive = function() canli, get_state = function() "broken",
                        kill_tree = function() canli <<- FALSE)
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_worker_cancellation.R"), local = env, encoding = "UTF-8")
  expect_identical(state, env$.MERGEN_CANCELLABLE_WORKERS)
  env$mergen_stream_worker_prepare()
  on.exit(env$mergen_stream_worker_release(shutdown = TRUE), add = TRUE)
  expect_false(canli)
  expect_s3_class(state$standby, "r_session")
  options(mergen.cancellable_workers = 1L)
  env$mergen_cancellable_worker_tick()
  env$mergen_stream_worker_release(shutdown = TRUE)
  env$mergen_stream_worker_prepare()
  expect_null(state$standby)
  env$mergen_cancellable_worker_capacity <- function(...) stop("Kapasite okunamadı")
  expect_no_error(env$mergen_stream_worker_prepare())
  expect_null(state$standby)
})

test_that("kapanış ilk denemede sonlanmayan işçiyi tekrar denetler", {
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  deneme <- 0L
  state$standby <- list(is_alive = function() deneme < 2L,
                         kill_tree = function() deneme <<- deneme + 1L)
  expect_true(env$mergen_stream_worker_release(shutdown = TRUE))
  expect_identical(deneme, 2L)
  expect_null(state$standby)
})

test_that("karantinadaki ilk yazı çıkmadan sonuçlanmaz ve geç makbuz kaybolmaz", {
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  canli <- TRUE
  env$mergen_cancellable_worker_launch <- function(...) list(
    is_alive = function() canli, kill_tree = function() NULL, kill = function(...) NULL,
    get_result = function() list(chat_id = 7L, db_id = 11L))
  gecerli <- function() TRUE
  attr(gecerli, "ilk_istem_sahibi") <- 42L
  sonuc <- NULL
  uyari <- 0L
  promises::then(env$mergen_cancellable_worker_promise(raw(), gecerli,
    on_uncertain = function(e) uyari <<- uyari + 1L), function(x) sonuc <<- x)
  env$mergen_cancellable_worker_tick()
  is <- env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]
  is$started <- Sys.time() - 3600
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  expect_true(is$quarantined)
  expect_false(is$finished)
  is$next_probe <- NULL
  env$mergen_cancellable_worker_tick()
  expect_identical(uyari, 1L)
  canli <- FALSE
  is$next_probe <- NULL
  env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_identical(sonuc, list(chat_id = 7L, db_id = 11L))
  expect_length(env$.MERGEN_CANCELLABLE_WORKERS$jobs, 0L)
})

test_that("ilk istemin iki işi yalnız ikisi de sığıyorsa birlikte başlar", {
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  state$standby <- list(is_alive = function() TRUE, get_state = function() "idle")
  withr::local_options(mergen.cancellable_workers = 1L)
  expect_false(env$mergen_stream_pair_ready())
  options(mergen.cancellable_workers = 2L)
  env$.file_ingestion_queue_env <- list(pending = list("dosya"))
  expect_false(env$mergen_stream_pair_ready())
  env$.file_ingestion_queue_env$pending <- list()
  expect_true(env$mergen_stream_pair_ready())
  state$jobs <- list(list(lane = "interactive", priority = 0L))
  expect_false(env$mergen_stream_pair_ready())
})

test_that("kapasite hatası hazır teslimi durdurur, çalışan işin sonucunu ve kuyruğu kaybetmez", {
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  state$standby <- list(is_alive = function() TRUE, get_state = function() "idle")
  sonraki <- NULL
  env$mergen_cancellable_worker_schedule <- function(callback, delay) sonraki <<- callback
  env$mergen_cancellable_worker_capacity <- function(...) stop("Geçici kapasite hatası")
  expect_false(env$mergen_stream_pair_ready())
  expect_false(env$mergen_cancellable_worker_admissible("durable"))
  sonuc <- NULL
  baslayan <- 0L
  canli <- TRUE
  env$mergen_cancellable_worker_launch <- function(...) {
    baslayan <<- baslayan + 1L
    list(is_alive = function() canli, get_result = function() 42L)
  }
  promises::then(env$mergen_cancellable_worker_promise(raw(), function() TRUE), function(x) sonuc <<- x)
  sonraki()
  expect_identical(baslayan, 0L)
  env$mergen_cancellable_worker_capacity <- function(...) 2L
  sonraki()
  expect_identical(baslayan, 1L)
  env$mergen_cancellable_worker_capacity <- function(...) stop("Geçici kapasite hatası")
  sonraki()
  expect_true(state$scheduled)
  canli <- FALSE
  sonraki()
  for (i in 1:10) later::run_now(0)
  expect_identical(sonuc, 42L)
  expect_length(state$jobs, 0L)
})

test_that("iki yuvada sonradan gelen dosya alımı ilk yazıyı modelin arkasına atmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  canli <- TRUE
  state$standby <- list(is_alive = function() canli, get_state = function() "idle",
                        kill_tree = function() canli <<- FALSE)
  baslayan <- character()
  env$mergen_cancellable_worker_launch <- function(payload) {
    baslayan <<- c(baslayan, rawToChar(payload))
    list(is_alive = function() TRUE)
  }
  expect_true(env$mergen_stream_pair_ready())
  yaz <- structure(function() TRUE, ilk_istem_sahibi = 42L)
  model <- structure(function() TRUE, ilk_yazi_ile = TRUE)
  env$mergen_cancellable_worker_promise(charToRaw("ilk"), yaz)
  env$mergen_cancellable_worker_promise(structure(raw(), mergen_sse = TRUE), model)
  env$mergen_cancellable_worker_promise(charToRaw("dosya"), function() TRUE, lane = "durable",
                                       on_uncertain = function(e) NULL)
  env$mergen_cancellable_worker_tick()
  expect_identical(baslayan, c("ilk", "dosya"))
  expect_null(state$jobs[[2]]$process)
})

test_that("ilk yazı zaman aşımı yoklamasından önce bitmişse makbuz bir kez okunur", {
  env <- .cancellation_env()
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  okuma <- 0L
  env$mergen_cancellable_worker_launch <- function(...) list(is_alive = function() FALSE,
    get_result = function() { okuma <<- okuma + 1L; list(chat_id = 7L, db_id = 11L) })
  sonuc <- NULL
  yaz <- structure(function() TRUE, ilk_istem_sahibi = 42L)
  promises::then(env$mergen_cancellable_worker_promise(raw(), yaz, timeout = 90),
    function(x) sonuc <<- x, onRejected = function(e) sonuc <<- e)
  env$mergen_cancellable_worker_tick()
  env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$started <- Sys.time() - 91
  for (i in 1:2) env$mergen_cancellable_worker_tick()
  for (i in 1:10) later::run_now(0)
  expect_identical(sonuc, list(chat_id = 7L, db_id = 11L))
  expect_identical(okuma, 1L)
})

test_that("kapanışta belirsiz işçi yeniden açılışta bırakılır ve karantina sayısı düzelir", {
  withr::local_options(mergen.cancellable_workers = 1L)
  env <- .cancellation_env()
  source(file.path(resolve_repo_root_for_tests(), "R/helpers_worker_monitor.R"), local = env, encoding = "UTF-8")
  state <- env$.MERGEN_CANCELLABLE_WORKERS
  deneme <- 0L
  state$standby <- list(is_alive = function() deneme < 4L,
    kill_tree = function() deneme <<- deneme + 1L, kill = function(...) NULL, wait = function(...) NULL)
  uyari <- NULL
  env$log_warn <- function(msg) uyari <<- msg
  expect_false(env$mergen_stream_worker_release(shutdown = TRUE))
  expect_match(uyari, "doğrulanamadı")
  expect_identical(env$get_worker_monitor_info()$cancellable_pool$quarantined_jobs, 1L)
  state$warming <- TRUE
  env$mergen_stream_worker_prepare()
  expect_identical(deneme, 4L)
  expect_null(state$standby)
  expect_identical(env$get_worker_monitor_info()$cancellable_pool$quarantined_jobs, 0L)
})

test_that("ilk yazının belirsiz çıkışında makbuz bir kez okunur, eksikse ilk neden korunur", {
  for (neden in c("unknown", "timeout")) for (var in c(TRUE, FALSE)) {
    env <- .cancellation_env()
    env$mergen_cancellable_worker_schedule <- function(...) NULL
    okuma <- 0L
    durum <- NA
    env$mergen_cancellable_worker_launch <- function(...) list(
      is_alive = function() durum, kill_tree = function() durum <<- FALSE,
      get_result = function() {
        okuma <<- okuma + 1L
        if (!var) stop("Makbuz bulunamadı")
        list(chat_id = 7L, db_id = 11L)
      })
    yaz <- structure(function() TRUE, ilk_istem_sahibi = 42L)
    sonuc <- NULL
    promises::then(env$mergen_cancellable_worker_promise(raw(), yaz, timeout = 90),
      function(x) sonuc <<- x, onRejected = function(e) sonuc <<- conditionMessage(e))
    env$mergen_cancellable_worker_tick()
    if (neden == "timeout") env$.MERGEN_CANCELLABLE_WORKERS$jobs[[1]]$started <- Sys.time() - 91
    for (i in 1:4) env$mergen_cancellable_worker_tick()
    for (i in 1:10) later::run_now(0)
    expect_identical(okuma, 1L)
    expect_identical(sonuc, if (var) list(chat_id = 7L, db_id = 11L) else env$.MERGEN_CANCELLABLE_END_MESSAGES[[neden]])
  }
})

test_that("ilk yoklama kurulamazsa hazır işçi veri almaz, sonraki gönderim izlenir", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  durum <- env$.MERGEN_CANCELLABLE_WORKERS
  teslim <- 0L
  durum$standby <- list(get_state = function() "idle", is_alive = function() TRUE,
                         call = function(...) teslim <<- teslim + 1L)
  env$mergen_cancellable_worker_schedule <- function(...) stop("Kayıt hatası")
  hata <- NULL
  promises::catch(env$mergen_cancellable_worker_promise(structure(raw(), mergen_sse = TRUE),
    function() TRUE), function(e) hata <<- conditionMessage(e))
  for (i in 1:10) later::run_now(0)
  expect_match(hata, "Kayıt hatası")
  expect_identical(teslim, 0L)
  expect_length(durum$jobs, 0L)
  expect_false(isTRUE(durum$scheduled))
  env$mergen_cancellable_worker_schedule <- function(...) NULL
  env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  expect_true(durum$scheduled)
})

test_that("kapanış kaydı hatası çalışan işin yoklamasını ve bekleyen alımın payını bozmaz", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  durum <- env$.MERGEN_CANCELLABLE_WORKERS
  canli <- TRUE
  durum$standby <- list(is_alive = function() TRUE, kill_tree = function() NULL, kill = function(...) NULL)
  env$mergen_cancellable_worker_schedule <- function(callback, delay) if (delay >= 0.5) stop("Kayıt hatası")
  baslayan <- 0L
  env$mergen_cancellable_worker_launch <- function(...) {
    baslayan <<- baslayan + 1L
    list(is_alive = function() canli, get_result = function() 1L)
  }
  for (i in 1:2) env$mergen_cancellable_worker_promise(raw(), function() TRUE)
  env$mergen_cancellable_worker_tick()
  expect_true(durum$scheduled)
  expect_false(durum$retire_poll)
  expect_true(durum$retiring)
  env$.file_ingestion_queue_env <- list(pending = list("yükleme"))
  canli <- FALSE
  for (i in 1:3) env$mergen_cancellable_worker_tick()
  expect_identical(baslayan, 1L)
  expect_true(env$mergen_cancellable_worker_admissible("durable"))
})

test_that("kaynak yenilemesi önceki işin kota ve dosya alım sahipliğini korur", {
  env <- .cancellation_env()
  withr::local_envvar(c(MERGEN_MAX_CONCURRENT_LLM = "1", MERGEN_FILE_INGESTION_MAX_CONCURRENT = "1"))
  yukle <- function() for (ad in c("helpers_file_ingestion_queue.R", "helpers_request_backpressure.R"))
    source(file.path(resolve_repo_root_for_tests(), "R", ad), local = env, encoding = "UTF-8")
  yukle()
  env$file_ingestion_pool_has_capacity <- function() TRUE
  expect_true(env$file_ingestion_try_acquire_slot())
  ilk <- env$mergen_backpressure_try_acquire()
  yukle()
  expect_false(env$mergen_backpressure_try_acquire()$acquired)
  expect_false(env$file_ingestion_try_acquire_slot())
  env$file_ingestion_release_slot()
  expect_true(env$file_ingestion_try_acquire_slot())
  env$mergen_backpressure_release(ilk$token)
  ikinci <- env$mergen_backpressure_try_acquire()
  expect_true(ikinci$acquired)
  env$mergen_backpressure_release(ilk$token)
  expect_false(env$mergen_backpressure_try_acquire()$acquired)
  expect_identical(env$.file_ingestion_state()$active, 1L)
})

test_that("iş için gecikmeli kapanan süreç boşta bir kez yenilenir", {
  env <- .cancellation_env()
  durum <- env$.MERGEN_CANCELLABLE_WORKERS
  durum$warming <- TRUE
  durum$jobs <- list(list(process = TRUE))
  canli <- TRUE
  durum$standby <- list(is_alive = function() canli, kill_tree = function() NULL, kill = function(...) NULL)
  yokla <- NULL
  env$mergen_cancellable_worker_schedule <- function(callback, delay) yokla <<- callback
  sayi <- 0L
  env$mergen_stream_worker_prepare <- function() sayi <<- sayi + 1L
  expect_false(env$mergen_stream_worker_release())
  durum$jobs <- list()
  canli <- FALSE
  yokla()
  yokla()
  expect_identical(sayi, 1L)
  expect_null(durum$standby)
})

test_that("hazır işçinin başlangıç denetimi kurulamazsa kapanır ve uygulama çalışmayı sürdürür", {
  withr::local_options(mergen.cancellable_workers = 2L)
  env <- .cancellation_env()
  durum <- env$.MERGEN_CANCELLABLE_WORKERS
  durum$warming <- TRUE
  canli <- TRUE
  testthat::local_mocked_bindings(r_session = list(new = function(...) {
    list(is_alive = function() canli, kill_tree = function() canli <<- FALSE)
  }), .package = "callr")
  env$mergen_cancellable_worker_schedule <- function(...) stop("Yoklama kurulamadı")
  expect_no_error(env$mergen_stream_worker_prepare())
  expect_false(canli)
  expect_null(durum$standby)
  expect_false(isTRUE(durum$retire_poll))
  expect_true(env$mergen_cancellable_worker_admissible())
})
