# İptal edilebilir işler ortak future havuzundan bağımsız ve sınırlıdır.
# Aynı süreçte kaynaklar tekrar yüklenirse canlı işlerin sahipliği korunur.
if (!exists(".MERGEN_CANCELLABLE_WORKERS", inherits = FALSE))
  .MERGEN_CANCELLABLE_WORKERS <- new.env(parent = emptyenv())

# Tanıtıcı sorgulanamazsa PID düzeyine düşülür; o da bilinmiyorsa NA kalır.
mergen_process_status <- function(process) {
  status <- tryCatch(process$is_alive(), error = function(e) NA)
  if (identical(status, TRUE) || identical(status, FALSE)) return(status)
  if (!exists("mergen_pid_status", mode = "function", inherits = TRUE)) return(NA)
  pid <- tryCatch(process$get_pid(), error = function(e) NA_integer_)
  baslangic <- tryCatch(as.numeric(process$get_start_time()), error = function(e) NULL)
  pid_durum <- tryCatch(mergen_pid_status(pid, unname(Sys.info()[["nodename"]]),
    since = baslangic, slack = 2), error = function(e) NA)
  if (identical(pid_durum, TRUE) || identical(pid_durum, FALSE)) pid_durum else NA
}

mergen_process_alive <- function(process) isTRUE(mergen_process_status(process))

# Kök ölse de torunlar yaşayabilir: ağaç her durdurmada temizlenir. Başarı
# yalnızca kök için açık FALSE gözlenince bildirilir.
mergen_process_stop <- function(process) {
  try(process$kill_tree(), silent = TRUE)
  if (identical(mergen_process_status(process), FALSE)) return(TRUE)
  try(process$kill(grace = 0), silent = TRUE)
  identical(mergen_process_status(process), FALSE)
}

# Kaynak yalnız ölüm doğrulanınca bırakılır. Doğrulanamayan süreç karantinaya
# alınır: `on_uncertain` bir kez çağrılır (UI/işlem terminale geçebilir) ama
# kaynak sahibi süreç ölmeden serbest kalmaz; yoklama seyrekleşerek sürer.
mergen_retire_process <- function(process, release, on_uncertain = NULL, on_schedule_error = NULL) {
  released <- FALSE
  uncertain <- FALSE
  attempts <- 0L
  poll <- function() {
    if (released) return(invisible(NULL))
    if (mergen_process_stop(process)) {
      released <<- TRUE
      try(release(), silent = TRUE)
    } else {
      attempts <<- attempts + 1L
      if (attempts >= 3L && !uncertain) {
        uncertain <<- TRUE
        if (is.function(on_uncertain)) try(on_uncertain(), silent = TRUE)
      }
      kayit <- try(mergen_cancellable_worker_schedule(poll, delay = min(30, 0.5 * attempts)), silent = TRUE)
      if (inherits(kayit, "try-error")) {
        if (!is.function(on_schedule_error)) stop(attr(kayit, "condition"))
        on_schedule_error()
      }
    }
    invisible(NULL)
  }
  poll()
}

# Yapılandırılan değer havuzun FİZİKSEL toplam süreç sınırıdır; şeritler onu
# bölüşür, çoğaltmaz. Kalıcı işler (alım, Yolaç hazırlık/çıktı/özet) en fazla
# yarısını kullanır; tek fiziksel yuvada şeritler sırayla çalışır.
# Kalıcı talep yokken etkileşimli işler boş yuvayı ödünç alır. `lane = NULL` toplamdır.
mergen_cancellable_worker_capacity <- function(lane = NULL) {
  configured <- getOption("mergen.cancellable_workers", NULL)
  if (is.null(configured)) configured <- if (exists("resolve_mergen_worker_count", mode = "function")) resolve_mergen_worker_count() else 2L
  value <- suppressWarnings(as.integer(configured)[1])
  total <- if (length(value) != 1L || is.na(value) || value < 1L) 1L else value
  if (identical(lane, "durable")) return(max(1L, total %/% 2L))
  total
}

# Bilinmeyen kapasite yeni sürece izin vermez. Sonuç yoklaması sürer.
.mergen_cancellable_capacity_snapshot <- function() {
  total <- try(mergen_cancellable_worker_capacity(), silent = TRUE)
  if (inherits(total, "try-error")) 0L else total
}

# Sözü sonuçlanmamış işler (bekleyen + çalışan) şeridin kuyruk yerini tüketir.
.mergen_cancellable_live_jobs <- function(lane = NULL) {
  Filter(function(job) !isTRUE(job$finished) && (is.null(lane) || identical(job$lane %||% "interactive", lane)),
         .MERGEN_CANCELLABLE_WORKERS$jobs %||% list())
}

# Ölümü kanıtlanmamış her süreç (karantinadaki dahil) fiziksel yuva tutar.
.mergen_cancellable_running <- function(jobs, lane = NULL) {
  sum(vapply(jobs, function(job) !is.null(job$process) &&
    (!isTRUE(job$finished) || isTRUE(job$quarantined)) &&
    (is.null(lane) || identical(job$lane %||% "interactive", lane)), logical(1)))
}

.mergen_cancellable_has_room <- function(jobs, lane, priority = NULL,
                                           total = mergen_cancellable_worker_capacity()) {
  if (total < 1L) return(FALSE)
  limit <- if (identical(lane, "durable")) max(1L, total %/% 2L) else total
  # Alım pompasına henüz geçemeyen yüklemeler de sonraki boş yuvayı ister.
  ingestion_pending <- exists(".file_ingestion_queue_env", inherits = TRUE) &&
    length(.file_ingestion_queue_env$pending) > 0L
  durable_demand <- any(vapply(jobs, function(job)
    identical(job$lane, "durable") && !isTRUE(job$finished), logical(1)))
  if (identical(lane, "interactive") && total >= 2L && (ingestion_pending || durable_demand)) {
    limit <- total - 1L - as.integer(isTRUE(.MERGEN_CANCELLABLE_WORKERS$retiring))
  }
  # Aynı veya yüksek öncelikli, başlayabilecek bir iş varsa sıralamayı olağan tura bırak.
  if (!is.null(priority)) for (job in jobs) {
    if (is.null(job$process) && !isTRUE(job$finished) && job$priority <= priority &&
        .mergen_cancellable_has_room(jobs, job$lane, total = total)) return(FALSE)
  }
  .mergen_cancellable_running(jobs, lane) < limit && .mergen_cancellable_running(jobs) < total
}

.mergen_cancellable_queue_limit <- function(priority) if (priority > 1L) 32L else 34L

# Kuyruk sınırı şerit başınadır: bir şeridin birikmesi diğerini reddetmez.
mergen_cancellable_worker_admissible <- function(lane = "interactive", priority = 0L) {
  jobs <- .MERGEN_CANCELLABLE_WORKERS$jobs %||% list()
  canli <- .mergen_cancellable_live_jobs(lane)
  total <- .mergen_cancellable_capacity_snapshot()
  if (length(canli) >= .mergen_cancellable_queue_limit(priority) ||
      any(vapply(canli, function(job) is.null(job$process), logical(1))) ||
      !.mergen_cancellable_has_room(jobs, lane, total = total)) return(FALSE)
  # Alım son yuvayı isteyince etkileşimli şerit zaten geri çekilir. Hazır süreç
  # de varsa ondan önce başlayacak işler için ayrıca fiziksel yer gerekir.
  if (is.null(.MERGEN_CANCELLABLE_WORKERS$standby)) return(TRUE)
  bekleyen <- sum(vapply(jobs, function(job) is.null(job$process) && !isTRUE(job$finished) &&
    isTRUE(job$priority <= priority) && .mergen_cancellable_has_room(jobs, job$lane, total = total), logical(1)))
  if (bekleyen + .mergen_cancellable_running(jobs) + 1L < total) return(TRUE)
  # Sıradaki iş hazır süreci kullanabilir. İlk yoklama ona karar versin.
  bekleyen == 0L && mergen_stream_worker_release()
}

# Kullanıcı iptali, yürütme/kuyruk zaman aşımı ve belirsiz süreç ayrı bildirilir.
.MERGEN_CANCELLABLE_END_MESSAGES <- c(
  cancelled = "Arka plan işi iptal edildi.",
  timeout = "TIMEOUT: Arka plan işi zaman aşımına uğradı.",
  queue_timeout = "Arka plan iş kuyruğu yoğun; iş zamanında başlatılamadı.",
  unknown = "Arka plan işinin durumu doğrulanamadı; iş durduruldu.",
  uncertain = "Arka plan işi sonlandırılamadı; süreç karantinada.")

mergen_cancellable_worker_settle <- function(job, error = NULL) {
  if (isTRUE(job$finished)) return(invisible(NULL))
  job$finished <- TRUE
  if (!is.null(error) && !is.null(job$process) && !is.null(attr(job$current, "ilk_istem_sahibi")) &&
      (isTRUE(job$quarantined) || job$end_reason %in% c("timeout", "unknown"))) {
    # Çıkış doğrulandı. Geçerli makbuz yoksa ilk sonlandırma nedenini koru.
    sonuc <- try(mergen_cancellable_worker_result(job$process), silent = TRUE)
    if (is.list(sonuc) && isTRUE(mergen_canonical_user_id(sonuc$chat_id) > 0L) &&
        isTRUE(mergen_canonical_user_id(sonuc$db_id) > 0L))
      return(invisible(job$resolve(sonuc)))
  }
  unwrap <- function(e) {
    for (i in seq_len(16L)) {
      if (!inherits(e, "callr_error") || !inherits(e$parent, "condition")) break
      e <- e$parent
    }
    e
  }
  if (!is.null(error)) try(job$reject(unwrap(error)), silent = TRUE) else
    tryCatch({
      # Tembel argümanı resolve içinde açarsak callr hatasını söz yakalar, asıl sınıf kaybolur.
      sonuc <- mergen_cancellable_worker_result(job$process)
      job$resolve(sonuc)
    }, error = function(e) try(job$reject(unwrap(e)), silent = TRUE))
  invisible(NULL)
}

mergen_cancellable_worker_start <- function(job, ready) {
  state <- .MERGEN_CANCELLABLE_WORKERS
  tryCatch({
    attr(job$payload, "mergen_deadline") <- Sys.time() + job$timeout
    if (ready) {
      job$process <- state$standby
      state$standby <- NULL
      attr(job$payload, "mergen_sse_env") <- Sys.getenv(c(
        "MERGEN_LLM_TIMEOUT_SEC", "MERGEN_MAX_OUTPUT_TOKENS", "MERGEN_REASONING_DEBUG"), unset = NA_character_)
      job$process$call(mergen_cancellable_worker_run, args = list(payload = job$payload))
      # Girdi kapanınca işin ardından süreç çıkar. Normal iptal ve ölüm denetimi sürer.
      processx::processx_conn_close(job$process$get_input_connection())
    } else {
      job$process <- mergen_cancellable_worker_launch(job$payload)
    }
    job$started <- Sys.time()
    job$payload <- NULL
  }, error = function(e) {
    if (is.null(job$process)) return(mergen_cancellable_worker_settle(job, e))
    # Gönderim başlamış olabilir. İş tekrarlanmaz, süreç iptal yolunda izlenir.
    job$cancelled <- TRUE
    job$end_reason <- "unknown"
  })
}

mergen_cancellable_worker_tick <- function() {
  state <- .MERGEN_CANCELLABLE_WORKERS
  state$scheduled <- FALSE
  keep <- list()
  uncertain_jobs <- list()
  for (job in state$jobs) {
    # Sonuçlanmış iş yalnız süreci ölümü kanıtlanmadıysa (karantina) izlenir.
    if (isTRUE(job$finished) && !isTRUE(job$quarantined)) next
    if (!is.null(job$next_probe) && Sys.time() < job$next_probe) {
      keep[[length(keep) + 1L]] <- job
      next
    }
    if (!isTRUE(job$cancelled)) {
      reason <- if (!is.null(job$started) &&
                    as.numeric(difftime(Sys.time(), job$started, units = "secs")) > job$timeout) "timeout"
        else if (is.null(job$started) &&
                 as.numeric(difftime(Sys.time(), job$created, units = "secs")) > (job$queue_timeout %||% job$timeout)) "queue_timeout"
        else if (!isTRUE(try(job$current(), silent = TRUE))) "cancelled"
      if (!is.null(reason)) {
        job$cancelled <- TRUE
        job$end_reason <- reason
      }
    }
    status <- if (is.null(job$process)) FALSE else mergen_process_status(job$process)
    if (is.na(status)) {
      job$status_errors <- (job$status_errors %||% 0L) + 1L
      if (job$status_errors < 3L) { keep[[length(keep) + 1L]] <- job; next }
      if (!isTRUE(job$cancelled)) {
        job$cancelled <- TRUE
        job$end_reason <- "unknown"
      }
    } else job$status_errors <- 0L
    alive <- if (!is.null(job$process) && job$cancelled)
      !mergen_process_stop(job$process) else isTRUE(status)
    if (!is.null(job$process) && alive) {
      if (job$cancelled) job$termination_attempts <- (job$termination_attempts %||% 0L) + 1L
      if (job$status_errors >= 3L || (job$termination_attempts %||% 0L) >= 3L) {
        # Ölümü kanıtlanamayan süreç yuvasını tutar; çağıran bir kez bilgilendirilir.
        if (!isTRUE(job$quarantined)) {
          job$quarantined <- TRUE
          if (is.function(job$on_uncertain))
            uncertain_jobs[[length(uncertain_jobs) + 1L]] <- job
          # İlk yazının iki kilidini de gerçek süreç çıkışına kadar tut.
          if (!identical(job$lane, "durable") && !isTRUE(attr(job$current, "soylesi_yazisi")) &&
              is.null(attr(job$current, "ilk_istem_sahibi")))
            mergen_cancellable_worker_settle(job, simpleError(.MERGEN_CANCELLABLE_END_MESSAGES[["uncertain"]]))
        }
        job$next_probe <- Sys.time() + 5
      }
      keep[[length(keep) + 1L]] <- job
      next
    }
    if (job$cancelled) {
      mergen_cancellable_worker_settle(job, simpleError(.MERGEN_CANCELLABLE_END_MESSAGES[[job$end_reason %||% "cancelled"]]))
    } else if (!is.null(job$process)) {
      mergen_cancellable_worker_settle(job)
    } else {
      keep[[length(keep) + 1L]] <- job
    }
  }
  keep <- keep[order(vapply(keep, function(job) job$priority, integer(1)))]
  state$jobs <- keep
  total <- .mergen_cancellable_capacity_snapshot()
  if (isTRUE(state$retiring) || (total > 0L && !is.null(state$standby) &&
      (total < 2L || .mergen_cancellable_running(keep) >= total)))
    mergen_stream_worker_release()
  for (job in keep) {
    if (!is.null(job$process) || isTRUE(job$finished) ||
        !.mergen_cancellable_has_room(keep, job$lane %||% "interactive", total = total)) next
    ready <- isTRUE(attr(job$payload, "mergen_sse")) && mergen_stream_worker_ready(state$standby)
    # Başka bir iş son yuvayı istiyorsa boş sürecin çıkışını doğrula.
    if (!ready && !is.null(state$standby) && .mergen_cancellable_running(keep) >= total - 1L &&
        !mergen_stream_worker_release()) break
    mergen_cancellable_worker_start(job, ready)
  }
  state$jobs <- Filter(function(job) !isTRUE(job$finished) || isTRUE(job$quarantined), state$jobs)
  # Geri çağrı yeni iş gönderebilir; havuz önce yayımlanır, sonra bildirilir.
  for (job in uncertain_jobs) try(job$on_uncertain(
    simpleError(.MERGEN_CANCELLABLE_END_MESSAGES[["uncertain"]])), silent = TRUE)
  if (!length(state$jobs) && isTRUE(state$warming)) mergen_stream_worker_prepare()
  if (length(state$jobs) && !isTRUE(state$scheduled)) {
    mergen_cancellable_worker_schedule(mergen_cancellable_worker_tick, delay = 0.1)
    state$scheduled <- TRUE
  }
  invisible(NULL)
}

mergen_cancellable_worker_promise <- function(payload, current, timeout = 1800, priority = 0L,
                                              queue_timeout = min(timeout, 300), lane = "interactive",
                                              on_uncertain = NULL) {
  if (!is.finite(timeout) || timeout <= 0 || !is.finite(queue_timeout) || queue_timeout <= 0)
    stop("İşçi son tarihleri sonlu ve pozitif olmalıdır.")
  state <- .MERGEN_CANCELLABLE_WORKERS
  if (is.null(state$jobs)) state$jobs <- list()
  if (length(.mergen_cancellable_live_jobs(lane)) >= .mergen_cancellable_queue_limit(priority)) {
    return(promises::promise_reject(simpleError("Arka plan iş kuyruğu dolu.")))
  }
  if (identical(lane, "durable") && is.null(on_uncertain))
    on_uncertain <- .mergen_worker_uncertain_notifier(current)
  promises::promise(function(resolve, reject) {
    job <- new.env(parent = emptyenv())
    job$payload <- payload
    job$current <- current
    job$process <- NULL
    job$cancelled <- job$finished <- FALSE
    job$created <- Sys.time()
    job$started <- NULL
    job$timeout <- timeout
    job$queue_timeout <- queue_timeout
    job$priority <- as.integer(priority)
    job$lane <- lane
    job$on_uncertain <- on_uncertain
    job$resolve <- resolve
    job$reject <- reject
    # İzleme kurulamazsa sözü teslimden ve kuyruğa eklemeden önce reddet.
    if (!isTRUE(state$scheduled)) {
      mergen_cancellable_worker_schedule(mergen_cancellable_worker_tick, delay = 0)
      state$scheduled <- TRUE
    }
    # Yalnız hazır sürece teslim et. Gözlemcide süreç başlatma veya bekleme yok.
    sse <- isTRUE(attr(payload, "mergen_sse")) && identical(lane, "interactive")
    capacity <- if (sse) .mergen_cancellable_capacity_snapshot() else 0L
    # İki yuvada alım sonradan gelebilir. Önce yazıyı olağan turda başlat.
    # Üçüncü yuva varsa alım gelse de sıradaki ilk yazının yeri korunur.
    birlikte <- capacity >= 3L && isTRUE(attr(current, "ilk_yazi_ile")) &&
      length(state$jobs) == 1L && !is.null(attr(state$jobs[[1L]]$current, "ilk_istem_sahibi"))
    if (sse && capacity > 1L &&
        (birlikte || .mergen_cancellable_has_room(state$jobs, lane, priority = job$priority, total = capacity)) &&
        mergen_stream_worker_ready(state$standby) &&
        isTRUE(try(current(), silent = TRUE))) {
      mergen_cancellable_worker_start(job, TRUE)
    }
    if (!isTRUE(job$finished)) state$jobs[[length(state$jobs) + 1L]] <- job
  })
}

mergen_cancellable_worker_schedule <- function(callback, delay) later::later(callback, delay = delay)
