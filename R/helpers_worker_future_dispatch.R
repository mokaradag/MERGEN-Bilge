# ==============================================================================
# Dosya Yolu: R/helpers_worker_future_dispatch.R
# Açıklama: tracked_future_promise() future (kalıcı PSOCK) şeridinin gönderim
#           katmanı. İşçiye giden yükün yalnızca görev ve açık globals'tan
#           oluşmasını garanti eder; Shiny oturum grafiği soketlere taşınmaz.
#           helpers_worker_monitor.R ile aynı manifest satırında yüklenir.
# ==============================================================================

# İşi promises iş kuyruğuyla (boş işçi gelince) future olarak başlatır.
# Future nesnesi promises'a VERİLMEZ: as.promise() dönüşüm sonucunu future
# ortamına "converted_promise" özniteliği olarak yazar ve future'ın iç
# clusterCall kapanışları (işçi temizleme/gc) bu ortamı yakaladığı için then
# geri çağrılarına bağlı oturum grafiği (yüzlerce MB) her tamamlanmada işçi
# soketine serileştirilip ana olay döngüsünü saniyelerce blokluyordu. Sonuç
# burada aynı 0,1 sn aralıkla yoklanır ve yalnızca düz bir promise döner.
# future çağrıları, çerçevesi yalnızca future'ı tutan üst düzey yardımcılardan
# yapılır; tembel argümanlar üzerinden de geri çağrı grafiğine erişilemez.
.worker_monitor_future_baslat <- function(globals, packages) {
  f <- future::future({ if (is.raw(task_fn)) task_fn <- unserialize(task_fn); task_fn() },
                      envir = baseenv(), globals = globals, packages = packages, lazy = TRUE)
  # Oluşturma anındaki çağrı yığını (sys.calls) yalnızca hata bağlamı içindir;
  # later/oturum geri çağrılarından gönderimde gömülü oturum nesnelerini taşıyıp
  # işçiye giden yükü yüzlerce MB'a çıkarıyordu. Başlatmadan önce boşaltılır.
  f[["calls"]] <- NULL
  future::run(f)
}
.worker_monitor_future_bitti <- function(f) future::resolved(f, timeout = 0)
.worker_monitor_future_deger <- function(f) future::value(f, signal = TRUE)

# gorev_kimligi: iş kuyruktan çıkıp işçiye başlamadan HEMEN önce izleme kaydı
# sorulur. Kuyrukta beklerken oturumu kapanan (kaydı temizlenen) iş başlatılmaz:
# kapanmış sekmenin tam SQL okuması diğer oturumların işçisini işgal etmez.
# baslangic_gecerli: aynı anda sorulan isteğe bağlı yüklem; FALSE (ya da hata)
# dönerse kuyrukta beklerken geçersizleşen iş (ör. Yenile ile eskiyen geçmiş
# okuması) işçiye gönderilmez, aynı ret/temizlik yolundan çıkar.
worker_monitor_future_promise <- function(promise_globals, future_packages, gorev_kimligi = NULL,
                                          baslangic_gecerli = NULL) {
  kuyruk <- promises::future_promise_queue()
  promises::promise(function(resolve, reject) {
    kuyruk$schedule_work(function() {
      if (!is.null(gorev_kimligi) &&
          !exists(as.character(gorev_kimligi)[1], envir = init_worker_monitor()$tasks, inherits = FALSE)) {
        atlanan <- promises::promise_reject(simpleError("İş başlamadan geçersizleşti (oturum kapandı); işçiye gönderilmedi."))
        resolve(atlanan)
        return(promises::promise_resolve(NULL))
      }
      if (is.function(baslangic_gecerli) &&
          !isTRUE(tryCatch(baslangic_gecerli(), error = function(e) FALSE))) {
        resolve(promises::promise_reject(simpleError("İş başlamadan geçersizleşti (eskidi); işçiye gönderilmedi.")))
        return(promises::promise_resolve(NULL))
      }
      is_promise <- promises::promise(function(cozul, reddet) {
        is_future <- .worker_monitor_future_baslat(promise_globals, future_packages)
        # Yoklamadaki HER hata (yalnız FutureError değil) promise'i reddeder;
        # aksi halde later geri çağrısından taşan hata işi sonsuza dek
        # "bekliyor" bırakır ve izleme kaydı hiç kapanmazdı.
        yokla <- function() {
          bitti <- tryCatch(.worker_monitor_future_bitti(is_future),
                            error = function(e) { reddet(e); NA })
          if (is.na(bitti)) return(invisible(NULL))
          if (!isTRUE(bitti)) return(invisible(later::later(yokla, 0.1)))
          tryCatch(cozul(.worker_monitor_future_deger(is_future)),
                   error = function(e) reddet(e))
        }
        yokla()
      })
      resolve(is_promise)
      is_promise
    })
  })
}

# İptal edilebilir şeritte her iş kendi sürecinde yalnız bir kez çalışır.
# Tek kullanımlık işçide JIT derleme maliyetinden kaçın, operatör ayarını koru.
mergen_cancellable_worker_env <- function() {
  jit <- trimws(Sys.getenv("R_ENABLE_JIT"))
  c(callr::rcmd_safe_env(), R_ENABLE_JIT = if (jit %in% as.character(0:3)) jit else "0")
}

mergen_cancellable_worker_run <- function(payload) {
  ayarlar <- attr(payload, "mergen_sse_env")
  if (length(ayarlar)) {
    if (anyNA(ayarlar)) Sys.unsetenv(names(ayarlar)[is.na(ayarlar)])
    if (any(!is.na(ayarlar))) do.call(Sys.setenv, as.list(ayarlar[!is.na(ayarlar)]))
  }
  for (pkg in attr(payload, "mergen_packages")) library(pkg, character.only = TRUE)
  fn <- unserialize(payload)
  list2env(as.list(environment(fn), all.names = TRUE), envir = globalenv())
  assign(".MERGEN_WORKER_DEADLINE", attr(payload, "mergen_deadline"), envir = globalenv())
  fn()
}

mergen_cancellable_worker_launch <- function(payload) {
  callr::r_bg(mergen_cancellable_worker_run, args = list(payload = payload), supervise = TRUE,
              stdout = NULL, stderr = NULL, user_profile = FALSE, system_profile = FALSE,
              env = mergen_cancellable_worker_env())
}

# Boş bir fiziksel yuvada yalnız paketleri yükle. Kullanıcı verisi alan süreç
# bir daha hazır duruma dönmez. Başlatma sorununda normal işçi yolu açıktır.
mergen_stream_worker_prepare <- function() {
  state <- .MERGEN_CANCELLABLE_WORKERS
  if (!isTRUE(state$warming) || length(state$jobs)) return(invisible(NULL))
  if (!tryCatch(mergen_cancellable_worker_capacity() > 1L, error = function(e) FALSE))
    return(invisible(mergen_stream_worker_release()))
  if (!is.null(state$standby)) {
    mergen_stream_worker_ready(state$standby)
    if (!is.null(state$standby)) return(invisible(NULL))
  }
  state$standby <- tryCatch(callr::r_session$new(wait = FALSE, options = callr::r_session_options(
    user_profile = FALSE, system_profile = FALSE, extra = list(supervise = TRUE),
    env = mergen_cancellable_worker_env(), load_hook = quote({
      loadNamespace("curl")
      loadNamespace("jsonlite")
      loadNamespace("logger")
    }))), error = function(e) NULL)
  nesil <- state$standby_generation <- new.env(parent = emptyenv())
  # Kuyruk boş kalsa da takılı başlangıcı bir kez denetle. Hata döngüsünde yeni süreç açma.
  if (!is.null(state$standby)) tryCatch(mergen_cancellable_worker_schedule(function() {
    if (identical(nesil, state$standby_generation) && !is.null(state$standby) &&
        !mergen_stream_worker_ready(state$standby))
      mergen_stream_worker_release()
  }, delay = 30), error = function(e) mergen_stream_worker_release())
  invisible(NULL)
}

# Yalnız boş kuyrukta ve aynı istemin iki işi de hemen sığıyorsa hazır teslim öne alınır.
mergen_stream_pair_ready <- function() {
  state <- .MERGEN_CANCELLABLE_WORKERS
  if (length(state$jobs) || is.null(state$standby)) return(FALSE)
  model <- list(lane = "interactive", process = state$standby)
  .mergen_cancellable_has_room(list(model), "interactive", total = .mergen_cancellable_capacity_snapshot()) &&
    mergen_stream_worker_ready(state$standby)
}

mergen_stream_worker_ready <- function(process) {
  state <- .MERGEN_CANCELLABLE_WORKERS
  if (is.null(process)) return(FALSE)
  if (isTRUE(state$retiring)) {
    mergen_stream_worker_release()
    return(FALSE)
  }
  durum <- tryCatch({
    if (identical(process$get_state(), "starting") &&
        identical(process$poll_process(0), "ready")) {
      olay <- process$read()
      if (!is.null(olay$error) || !isTRUE(olay$code == 201L)) stop("İşçi hazırlanamadı.")
    }
    process$get_state()
  }, error = function(e) "error")
  if (durum %in% c("starting", "idle") && mergen_process_alive(process))
    return(identical(durum, "idle"))
  mergen_stream_worker_release()
  FALSE
}

mergen_stream_worker_release <- function(shutdown = FALSE) {
  state <- .MERGEN_CANCELLABLE_WORKERS
  if (is.null(state$standby)) return(TRUE)
  process <- state$standby
  state$retiring <- TRUE
  # Yalnız iş için boşaltılan yuva gecikmeli açılırsa boşta hazırlığı tamamla.
  is_icin <- length(state$jobs) > 0L && !shutdown
  temizle <- function() {
    if (identical(process, state$standby)) {
      state$standby <- NULL
      state$retiring <- state$retire_poll <- state$standby_quarantined <- FALSE
      if (is_icin && isTRUE(state$warming) && !length(state$jobs)) mergen_stream_worker_prepare()
    }
  }
  if (shutdown) {
    state$retire_poll <- FALSE
    for (i in seq_len(3L)) {
      if (mergen_process_stop(process)) break
      try(process$wait(50L), silent = TRUE)
    }
    if (!identical(mergen_process_status(process), FALSE)) {
      state$standby_quarantined <- TRUE
      log_warn("[SHUTDOWN] Hazır işçinin çıkışı doğrulanamadı.")
      return(FALSE)
    }
    temizle()
  } else if (identical(mergen_process_status(process), FALSE)) {
    temizle()
  } else if (!isTRUE(state$retire_poll)) {
    state$retire_poll <- TRUE
    mergen_retire_process(process, temizle, on_uncertain = function() {
      if (identical(process, state$standby)) state$standby_quarantined <- TRUE
    }, on_schedule_error = function() {
      if (identical(process, state$standby)) {
        state$retire_poll <- FALSE
        state$standby_quarantined <- TRUE
      }
    })
  }
  is.null(state$standby)
}

mergen_cancellable_worker_result <- function(process) {
  if (!inherits(process, "r_session")) return(process$get_result())
  # Süreç çıkmış durumda. Yalnız ara bildirimleri atla, hata ve son olayı koru.
  for (i in seq_len(256L)) {
    msg <- process$read()
    if (inherits(msg$error, "condition")) stop(msg$error)
    if (!is.null(msg$error)) break
    if (isTRUE(msg$code == 200L)) return(msg$result)
    if (!isTRUE(msg$code == 301L)) break
  }
  stop("Akış işçisi sonuç döndürmedi.")
}
