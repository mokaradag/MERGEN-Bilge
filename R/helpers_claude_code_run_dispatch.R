# ==============================================================================
# Dosya Yolu: R/helpers_claude_code_run_dispatch.R
# Açıklama: Bilge Yolaç çalıştırma hazırlığının ana Shiny süreci tarafı.
#           Pahalı dosya sistemi işleri arka plan worker'ına gönderilir; bu
#           dosya yalnızca durum (aşama) güncellemesi, stale-callback koruması,
#           model çözümü ve Claude Code sürecinin başlatılmasını üstlenir.
#
#           Hazırlık tamamlanmadan durum "Çalışıyor" gösterilmez; böylece
#           kullanıcı gerçek aşamayı görür ve tek bir kullanıcının büyük
#           klasörü diğer oturumları bloke etmez.
# ==============================================================================

# Aşama etiketleri: hazırlık ile model çalıştırma durumunu ayırır.
claude_code_run_stages <- list(
  hazirlaniyor = list(metin = "Hazırlanıyor", ikon = "hourglass-half", renk = "#64B5F6"),
  taraniyor = list(metin = "Dosyalar taranıyor", ikon = "search", renk = "#64B5F6"),
  girdi = list(metin = "Gerekli dosyalar hazırlanıyor", ikon = "copy", renk = "#64B5F6"),
  dokuman = list(metin = "Dokümanlar hazırlanıyor", ikon = "file-lines", renk = "#64B5F6"),
  model = list(metin = "Model başlatılıyor", ikon = "play", renk = "#64B5F6"),
  calisiyor = list(metin = "Çalışıyor", ikon = "spinner", renk = "#64B5F6"),
  cikti = list(metin = "Çıktılar işleniyor", ikon = "gears", renk = "#64B5F6"),
  aktarim = list(metin = "Çıktılar aktarılıyor", ikon = "file-export", renk = "#64B5F6"),
  tamamlandi = list(metin = "Tamamlandı", ikon = "check-circle", renk = "#81C784"),
  durduruldu = list(metin = "Durduruldu", ikon = "stop-circle", renk = "#FFB74D"),
  hata = list(metin = "Hata", ikon = "exclamation-triangle", renk = "#E57373"),
  zaman_asimi = list(metin = "Zaman Aşımı", ikon = "clock", renk = "#FFB74D")
)

# Süreç başlatılamadığında kullanıcıya gösterilen sade ileti; ayrıntı logdadır.
CC_RUN_START_FAILED_MESSAGE <- paste(
  "Bilge Yolaç çalıştırması başlatılamadı. Ayrıntılar sistem günlüğüne kaydedildi.",
  "Lütfen yeniden deneyin; sorun sürerse sistem yöneticinize başvurun."
)

# Reddedilen devrin sonlandırması yalnız aynı sunucu ve aynı isteğe aittir.
cc_release_rejected_handoff <- function(root, user_id, request_id, journal = NULL,
                                        emekli = NULL, kayit = NULL) {
  force(root); force(user_id); force(request_id); force(journal); force(emekli); force(kayit)
  lease <- cc_runtime_request_lease(root, request_id)
  birak <- function() {
    if (!cc_runtime_handoff_eligible(root, user_id) ||
        cc_path_is_reparse_link(dirname(cc_runtime_cleanup_lock_dir(root)))) return(FALSE)
    cc_with_runtime_cleanup_lock(root, attempts = 1L, fallback = FALSE, {
      owner <- cc_runtime_owner_file(root)
      if (!cc_runtime_handoff_eligible(root, user_id) || cc_path_is_reparse_link(lease) ||
          !isTRUE(fs::file_info(owner, follow = FALSE, fail = FALSE)$type == "file") ||
          !identical(.cc_read_runtime_lease(owner), request_id)) return(FALSE)
      if (!file.exists(lease)) return(TRUE)
      if (!isTRUE(fs::file_info(lease, follow = FALSE, fail = FALSE)$type == "file")) return(FALSE)
      satir <- .cc_read_runtime_lease(lease)
      sunucu <- c(paste0("server=", Sys.getpid()), paste0("host=", Sys.info()[["nodename"]]),
                  paste0("pid=", Sys.getpid()))
      if (!all(sunucu %in% satir)) return(FALSE)
      # Başarısız terminal silme yalnız aynı kayıt için tekrarlanabilir.
      if (!is.null(kayit) && !identical(satir, kayit)) return(FALSE)
      if (!is.null(emekli)) {
        if (!isTRUE(emekli > 0L) || !paste0("pid=", emekli) %in% satir ||
            !identical(mergen_pid_status(emekli, Sys.info()[["nodename"]]), FALSE)) return(FALSE)
        satir <- setdiff(satir, paste0("pid=", emekli))
      }
      ek <- setdiff(satir, sunucu)
      if (length(ek) && (!is.null(kayit) || !is.null(emekli))) {
        if (!is.null(kayit)) ek <- setdiff(ek, paste0("worker=", Sys.getpid()))
        if (any(!grepl("^pid=[1-9][0-9]*$", ek))) return(FALSE)
        for (pid in sub("^pid=", "", ek))
          if (!identical(mergen_pid_status(as.integer(pid), Sys.info()[["nodename"]]), FALSE)) return(FALSE)
      } else if (length(ek)) {
        pid <- sub("^worker=", "", grep("^worker=[1-9][0-9]*$", ek, value = TRUE))
        if (length(pid) != 1L || !setequal(ek, paste0(c("worker=", "pid="), pid)) ||
            !identical(mergen_pid_status(as.integer(pid), Sys.info()[["nodename"]], since = file.mtime(lease)), FALSE))
          return(FALSE)
      }
      cc_runtime_cleanup_lock_heartbeat() && cc_release_runtime_lease(lease, tekrar = FALSE)
    })
  }
  dene <- function(i) {
    if (isTRUE(try(birak(), silent = TRUE))) {
      if (!is.null(journal)) unlink(journal, expand = FALSE)
      return(invisible(TRUE))
    }
    if (i <= 3L) later::later(function() dene(i + 1L), delay = c(2, 8, 30)[i])
    else cc_log_warn("Çalışma kirası bırakılamadı, sahiplik kaydı korundu.")
    invisible(FALSE)
  }
  dene(1L)
}

#' Çalıştırma aşaması durum çubuğunu güncelle
#'
#' @param session Shiny oturumu
#' @param ns Ad alanı fonksiyonu
#' @param stage claude_code_run_stages anahtarı
#' @param duration Süre metni
cc_send_run_stage <- function(session, ns, stage, duration = "") {
  bilgi <- claude_code_run_stages[[stage]]

  if (is.null(bilgi)) {
    bilgi <- claude_code_run_stages$hazirlaniyor
  }

  # HATA GÜVENLİ: kapanmış oturumda gönderim hata veriyor; akış burada
  # kesilirse guard/lease temizlenmiyor ve worker hiç başlatılmıyordu.
  #
  # BAŞARISIZLIK SİNYALİ KORUNUR: fonksiyon eskiden KOŞULSUZ `TRUE` döndüğü için
  # çağıranın `try()`/`tryCatch()` denetimi hiçbir zaman tetiklenmiyor, guard ve
  # lease temizliği ile süreç sonlandırma çalışmıyordu. Artık gönderim hatası
  # `FALSE` olarak raporlanır (istisna fırlatılmaz: aşama bildirimi tek başına
  # bir çalıştırmayı düşürmemelidir).
  gonderim <- try(session$sendCustomMessage(
    type = "cc-update-status",
    message = list(
      statusId = ns("status_text"),
      durationId = ns("duration_text"),
      status = bilgi$metin,
      statusIcon = bilgi$ikon,
      statusColor = bilgi$renk,
      duration = duration
    )
  ), silent = TRUE)

  invisible(!inherits(gonderim, "try-error"))
}

#' Hazırlık aşamasında biten çalıştırmayı güvenle sonlandır
#'
#' Yalnızca hata veren geri çağrı hâlâ aktif çalışmaya aitse durum temizlenir;
#' böylece geç gelen stale callback yeni bir çalışmayı bozamaz.
cc_fail_run_preparation <- function(ctx, message, stage = "hata") {
  ctx$rv <- cc_run_state_reference(ctx$rv)$rv
  if (!cc_is_active_run(ctx$rv, ctx$run_request_id)) {
    return(invisible(FALSE))
  }

  # Kapanmış oturumda UI gönderimi başarısız olabilir; terminal durum yine yazılır.
  try(cc_send_run_blocked_message(
    session = ctx$session,
    ns = ctx$ns,
    message = message
  ), silent = TRUE)

  bilgi <- claude_code_run_stages[[stage]] %||% claude_code_run_stages$hata

  cc_finalize_if_active(
    rv = ctx$rv,
    request_id = ctx$run_request_id,
    finalize_streaming = ctx$finalize_streaming,
    durum_metin = bilgi$metin,
    durum_ikon = bilgi$ikon,
    durum_renk = bilgi$renk,
    sure = NULL
  )

  invisible(TRUE)
}

#' Etkin future planı gerçekten eşzamansız mı?
#'
#' Üretimde PSOCK küme kurulamazsa `global.R` `future::sequential` planına
#' düşer. O planda `tracked_future_promise()` gövdeyi GÖNDERİM ANINDA ana
#' Shiny olay döngüsünde çalıştırır; büyük bir tarama/UNC kopyası veya doküman
#' çıkarımı tüm oturumları bloke eder ve bağımsız deadline hiç tetiklenemez.
#'
#' @return Plan gerçekten eşzamansızsa TRUE
cc_future_plan_is_async <- function() {
  if (!requireNamespace("future", quietly = TRUE)) return(FALSE)

  plan_siniflari <- tryCatch(
    class(future::plan("list")[[1]]),
    error = function(e) character(0)
  )

  if (!length(plan_siniflari)) return(FALSE)

  !any(c("sequential", "uniprocess", "transparent") %in% plan_siniflari)
}

#' Hazırlık işini arka plan worker'ına gönder
#'
#' @param ctx Çalıştırma bağlamı (session, ns, rv ve düz veriler)
#' @return invisible(TRUE)
cc_dispatch_run_preparation <- function(ctx) {
  # Hazırlık kapasitesi Future planına değil, callr havuzuna aittir.
  if (!isTRUE(mergen_cancellable_worker_available())) {
    cc_log_warn(paste(
      CLAUDE_CODE_LOG_PREFIX,
      "[RUNTIME_PREPARE] Eşzamansız worker planı yok; çalıştırma reddedildi."
    ))

    cc_fail_run_preparation(
      ctx,
      paste0(
        "Arka plan çalışma havuzu kullanılamıyor. Bilge Yolaç çalıştırması ",
        "diğer oturumları bloke etmemek için başlatılmadı. Lütfen sistem ",
        "yöneticisiyle iletişime geçin veya uygulamayı yeniden başlatın."
      )
    )

    return(invisible(FALSE))
  }

  cc_send_run_stage(ctx$session, ctx$ns, "taraniyor")

  mevcut_runtime <- NULL
  if (!is.null(ctx$rv$active_runtime_source) &&
      !is.null(ctx$rv$active_runtime_workdir) &&
      identical(
        as.character(ctx$rv$active_runtime_source),
        as.character(ctx$workdir)
      )) {
    mevcut_runtime <- ctx$rv$active_runtime_workdir
  }

  # Sahiplik ANA süreçte, worker gönderilmeden önce devralınır. Böylece aynı
  # runtime üzerinde çalışan eski/durdurulmuş bir hazırlık worker'ı bir
  # sonraki kontrolünde çekilir ve yeni çalışmanın dosyalarını ezemez.
  istek <- cc_build_run_prepare_request(
    prompt = ctx$prompt,
    workdir = ctx$workdir,
    user_id = ctx$user_id,
    request_id = ctx$run_request_id,
    existing_runtime_workdir = mevcut_runtime,
    explicit_files = ctx$explicit_files %||% character(0)
  )

  istek$lease_journal <- ctx$lease_journal %||% tempfile("runtime_lease_", fileext = ".rds")
  cleanup_lease_journal <- function(release = FALSE, emekli = NULL) {
    if (isTRUE(zaman_asimi_durumu$retiring)) return(invisible(NULL))
    gunlugu_koru <- FALSE
    if (release && nzchar(istek$existing_runtime_workdir %||% "")) {
      return(cc_release_rejected_handoff(istek$existing_runtime_workdir, istek$user_id,
        istek$request_id, istek$lease_journal, emekli))
    } else if (release && file.exists(istek$lease_journal)) {
      lease <- tryCatch(readRDS(istek$lease_journal), error = identity)
      gunlugu_koru <- TRUE
      if (is.character(lease) && length(lease) == 1L && !is.na(lease) && nzchar(lease) && !is.null(istek$runtime_base_dir)) {
        root <- file.path(istek$runtime_base_dir, paste0("user_", istek$user_id),
                          .cc_runtime_workdir_token(istek$request_id))
        if (identical(lease, cc_runtime_request_lease(root, istek$request_id))) {
          if (!dir.exists(root)) return(unlink(istek$lease_journal, expand = FALSE))
          # Kuyruk reddedilse bile sonraki hazırlık aynı günlüğü bulur.
          if (cc_runtime_handoff_eligible(root, istek$user_id) && cc_runtime_ownership_is(root, istek$request_id)) {
            if (cc_path_is_reparse_link(lease)) return(invisible(FALSE))
            cc_release_runtime_lease(lease)
            gunlugu_koru <- !cc_gunlugu_yerlestir(lease, istek$lease_journal)
            if (gunlugu_koru) {
              cc_log_warn("Temizlik günlüğü taşınamadı, ilk kayıt korundu.")
            }
          }
          # Ana olay döngüsü yalnızca tek adayı iletir; silme işçide yapılır.
          tryCatch({
            tracked_future_promise(
              task_fn = function() cc_discard_unadopted_runtime(root, request_id),
              task_type = "claude_code_run_prepare", dependency_mode = "explicit",
              cancel_check = function() TRUE, execution_timeout = zaman_asimi_sn,
              queue_timeout = zaman_asimi_sn,
              globals = c(list(root = root, request_id = istek$request_id), cc_run_prepare_worker_globals()),
              packages = c("tools", "utils", "fs", "ps")
            ) |> promises::catch(function(e) cc_log_warn("Çalışma alanı temizliği ertelendi."))
          }, error = function(e) cc_log_warn("Çalışma alanı temizliği ertelendi."))
        }
      }
    }
    if (!gunlugu_koru) unlink(istek$lease_journal, force = TRUE)
  }
  zaman_asimi_durumu <- new.env(parent = emptyenv())
  # Geç yüklenen sahiplik katmanı yoksa aynı devir sözleşmesini burada uygula.
  if (is.null(ctx$lease_journal) && nzchar(mevcut_runtime %||% "")) {
    devir <- list(user_id = ctx$user_id, journal = istek$lease_journal)
    if (!nzchar(cc_claim_runtime_ownership(mevcut_runtime, ctx$run_request_id, devir))) {
      unlink(istek$lease_journal, force = TRUE)
      cc_fail_run_preparation(ctx, "Önceki çalışma alanı devralınamadı.")
      return(invisible(FALSE))
    }
  }
  hazirlik_baslangic <- Sys.time()
  zaman_asimi_sn <- cc_runtime_limit("prepare_timeout_sec", 180)
  zaman_asimi_durumu$pending <- TRUE

  # Başarı callback'inde geçen süreyi ölçmek zaman aşımı değildir: bloke bir
  # worker o callback'e hiç ulaşmaz. Ana later döngüsündeki bağımsız deadline
  # aktif isteği zamanında sonlandırır; geç dönen future stale guard'a takılır.
  # Durum her geri çağrıda ortak referanstan okunur: tarayıcı kapanınca ayrılan
  # çalıştırma hazırlıktan sonra da aynı durum kaydında sürer ve deadline'ı korur.
  run_ref <- cc_run_state_reference(ctx$rv)
  zaman_asimi_durumu$cancel <- later::later(function() shiny::isolate({
    ctx$rv <- run_ref$rv
    if (isTRUE(zaman_asimi_durumu$pending) &&
        cc_is_active_run(ctx$rv, ctx$run_request_id)) {
      zaman_asimi_durumu$pending <- FALSE
      cc_fail_run_preparation(
        ctx,
        paste0(
          "Çalışma alanı hazırlığı zaman aşımına uğradı (",
          round(2 * zaman_asimi_sn), " saniye). Lütfen daha küçük bir klasör seçin."
        ),
        stage = "zaman_asimi"
      )
    }
  }), delay = 2 * zaman_asimi_sn)

  # Hazırlık bittiği anda bekleyen deadline iptal edilir; aksi halde her
  # çalıştırma tam süre boyunca session/prompt/API anahtarı bağlamını
  # canlı tutan bir closure biriktirir.
  cc_cancel_prepare_deadline <- function() {
    zaman_asimi_durumu$pending <- FALSE
    iptal <- zaman_asimi_durumu$cancel
    if (is.function(iptal)) {
      try(iptal(), silent = TRUE)
    }
    zaman_asimi_durumu$cancel <- NULL
    invisible(NULL)
  }

  # tracked_future_promise() GÖNDERİM ANINDA senkron olarak da hata verebilir
  # (ör. küme çökmüş veya globals serileştirilemiyorsa). Bu durumda ne
  # `promises::then()` ne de `promises::catch()` hiç kurulur; hata bu
  # dispatch çağrısının kendisinden fırlar. Zincirin tamamı burada
  # sarmalanır ki böyle bir senkron başarısızlık da deadline'ı iptal edip
  # hazırlığı açıkça sonlandırsın; aksi halde kullanıcı 180 saniyelik
  # varsayılan zaman aşımına kadar "hazırlanıyor" durumunda kalırdı.
  gonderim_hatasi <- tryCatch({
    tracked_future_promise(
      task_fn = function() {
        cc_prepare_run_workspace(istek)
      },
      task_type = "claude_code_run_prepare",
      execution_timeout = zaman_asimi_sn,
      queue_timeout = zaman_asimi_sn,
      cancel_check = function() cc_is_active_run(run_ref$rv, ctx$run_request_id) &&
        isTRUE(shiny::isolate(run_ref$rv$is_running)),
      session_token = ctx$session$token,
      dependency_mode = "explicit",
      globals = c(
        list(istek = istek),
        cc_run_prepare_worker_globals()
      ),
      packages = c("tools", "utils", "fs", "ps")
    ) |>
      promises::then(function(prep) {
        handed_off <- FALSE
        on.exit(cleanup_lease_journal(!handed_off), add = TRUE)
        cc_cancel_prepare_deadline()
        ctx$rv <- run_ref$rv
        if (!cc_is_active_run(ctx$rv, ctx$run_request_id)) {
          cc_release_runtime_lease(prep$runtime_lease %||% "")
          return(NULL)
        }

        gecen <- as.numeric(difftime(Sys.time(), hazirlik_baslangic, units = "secs"))

        cc_log_info(sprintf(
          paste0(
            "%s [RUNTIME_PREPARE] request=%s | async=TRUE | toplam_ms=%.0f | ",
            "runtime_ms=%.0f | dokuman_ms=%.0f | snapshot_ms=%.0f | ",
            "girdi_dosya=%d | girdi_bayt=%.0f | secim=%s | aynalandi=%s | yeniden=%s"
          ),
          CLAUDE_CODE_LOG_PREFIX,
          ctx$run_request_id,
          prep$metrics$total_ms %||% 0,
          prep$metrics$runtime_ms %||% 0,
          prep$metrics$document_ms %||% 0,
          prep$metrics$snapshot_ms %||% 0,
          prep$metrics$input_files %||% 0L,
          prep$metrics$input_bytes %||% 0,
          prep$metrics$selection_mode %||% "",
          isTRUE(prep$mirrored),
          isTRUE(prep$reused)
        ))

        if (isTRUE(prep$blocked)) {
          cc_release_runtime_lease(prep$runtime_lease %||% "")
          cc_fail_run_preparation(ctx, prep$message %||% CLAUDE_CODE_LIMIT_MESSAGE)
          return(NULL)
        }

        # Başlatma sonrasında hata olursa sürecin çıkışını bekleyen sonlandırıcı
        # kirayı ve günlüğü birlikte devralır.
        ctx$retire_unadopted <- function(proc) {
          zaman_asimi_durumu$retiring <- TRUE
          pid <- tryCatch(proc$get_pid(), error = function(e) NA_integer_)
          mergen_retire_process(proc, function() {
            zaman_asimi_durumu$retiring <- FALSE
            cleanup_lease_journal(TRUE, pid)
          })
        }
        handed_off <- isTRUE(cc_start_streaming_run(ctx, prep)) && nzchar(prep$runtime_lease %||% "")
        NULL
      }) |>
      promises::catch(function(e) {
        cleanup_lease_journal(TRUE)
        cc_cancel_prepare_deadline()
        # Ayrılmış (oturumu kapanmış) çalıştırma da terminale ulaşmalıdır; UI
        # gönderimleri yardımcılar içinde korunur.
        ctx$rv <- run_ref$rv
        if (!cc_is_active_run(ctx$rv, ctx$run_request_id)) {
          return(NULL)
        }

        hata_metni <- conditionMessage(e)

        cc_log_warn(paste(
          CLAUDE_CODE_LOG_PREFIX,
          "[RUNTIME_PREPARE] Hazırlık başarısız:",
          gsub("[{}]", "", hata_metni)
        ))

        if (exists("cc_persist_run_result", mode = "function", inherits = TRUE)) {
          tryCatch(
            cc_persist_run_result(
              rv = ctx$rv,
              env = list(
                prompt = ctx$prompt,
                tum_satirlar = character(0),
                calisma_dizini = ctx$workdir,
                kaynak_calisma_dizini = ctx$workdir
              ),
              status = "failed",
              final_output = paste0("Çalışma alanı hazırlığı başarısız: ", hata_metni)
            ),
            error = function(e2) NULL
          )
        }

        cc_fail_run_preparation(
          ctx,
          paste0("Çalışma alanı hazırlanamadı: ", hata_metni)
        )

        NULL
      })

    NULL
  }, error = identity)

  if (!is.null(gonderim_hatasi)) {
    cleanup_lease_journal(TRUE)
    cc_cancel_prepare_deadline()

    hata_metni <- conditionMessage(gonderim_hatasi)

    cc_log_warn(paste(
      CLAUDE_CODE_LOG_PREFIX,
      "[RUNTIME_PREPARE] Hazırlık worker'ı gönderilemedi:",
      gsub("[{}]", "", hata_metni)
    ))

    cc_fail_run_preparation(
      ctx,
      paste0("Çalışma alanı hazırlığı başlatılamadı: ", hata_metni)
    )
  }

  invisible(TRUE)
}

#' Hazırlık tamamlandıktan sonra Claude Code sürecini başlat
#'
#' @param ctx Çalıştırma bağlamı
#' @param prep cc_prepare_run_workspace() sonucu
#' @return invisible(TRUE/FALSE)
cc_start_streaming_run <- function(ctx, prep) {
  session <- ctx$session
  ns <- ctx$ns
  rv <- ctx$rv
  if (nzchar(prep$runtime_lease %||% "") && !isTRUE(cc_bind_runtime_lease(
      prep$runtime_lease, summary = isTRUE(prep$document_context$has_binary_docs)))) {
    stop("Çalışma kirası devralınamadı.", call. = FALSE)
  }
  lease_handed_off <- FALSE
  on.exit({
    if (!isTRUE(lease_handed_off)) {
      cc_release_runtime_lease(prep$runtime_lease %||% "")
    }
  }, add = TRUE)

  if (isTRUE(prep$snapshot_truncated)) {
    cc_release_runtime_lease(prep$runtime_lease %||% "")
    mesaj <- paste0(
      "Çıktı alanının başlangıç taraması güvenli sınırlar içinde tamamlanamadı; ",
      "eksik dosya aktarımını önlemek için çalışma başlatılmadı."
    )
    cc_log_warn(paste(CLAUDE_CODE_LOG_PREFIX, "[OUTPUT_SNAPSHOT]", mesaj))
    cc_fail_run_preparation(ctx, mesaj)
    return(invisible(FALSE))
  }

  dokuman_baglami <- prep$document_context %||% list()
  kaynak_calisma_dizini <- prep$source_workdir %||% ctx$workdir
  calisma_dizini <- prep$effective_workdir %||% prep$runtime_workdir %||% ctx$workdir
  mirror_kullanildi <- isTRUE(prep$mirrored)

  baslatma_basarili <- FALSE
  on.exit({
    if (isTRUE(baslatma_basarili) && isTRUE(mirror_kullanildi) &&
        cc_is_active_run(rv, ctx$run_request_id)) {
      rv$active_runtime_workdir <- prep$runtime_workdir
      rv$active_runtime_source <- ctx$workdir
    }
  }, add = TRUE)

  if (nzchar(prep$limit_notice %||% "")) {
    try(showNotification(prep$limit_notice, type = "warning", duration = 8, session = session), silent = TRUE)
  }

  # Aşama bildirimi gerçekleşen işi yansıtır: girdi aktarımı yalnızca gerçekten
  # dosya kopyalandığında raporlanır.
  if (length(prep$selection$files %||% character(0)) > 0L) {
    cc_send_run_stage(session, ns, "girdi")

    cc_log_info(sprintf(
      "%s [BOUNDED_SCAN] request=%s | taranan_dosya=%s | taranan_dizin=%s | kesildi=%s (%s)",
      CLAUDE_CODE_LOG_PREFIX,
      ctx$run_request_id,
      as.character(prep$metrics$scan$file_count %||% ""),
      as.character(prep$metrics$scan$dir_count %||% ""),
      isTRUE(prep$metrics$scan$truncated),
      as.character(prep$metrics$scan$truncated_reason %||% "")
    ))
  }

  if (isTRUE(dokuman_baglami$text_sidecars_ready)) {
    cc_send_run_stage(session, ns, "dokuman")

    # Doküman destek dizini yalnızca düz metin çıkarımları içerir; kaynak
    # klasöre geri aktarım yapılmaz.
    mirror_kullanildi <- FALSE

    try(showNotification(
      paste0(
        length(dokuman_baglami$prepared_files %||% list()),
        " doküman için yerel metin çıkarımı hazırlandı."
      ),
      type = "message",
      duration = 5, session = session
    ), silent = TRUE)

    cc_log_info(sprintf(
      "%s [DOCUMENT_PREPARE] hazir=%d | sure_ms=%.0f | destek=%s",
      CLAUDE_CODE_LOG_PREFIX,
      length(dokuman_baglami$prepared_files %||% list()),
      prep$metrics$document_ms %||% 0,
      dokuman_baglami$support_dir %||% ""
    ))
  }

  model_cozumu <- if (isTRUE(dokuman_baglami$has_binary_docs)) {
    list(
      allow_run = TRUE,
      model = ctx$model,
      fallback_used = FALSE,
      reason = "",
      selected_model = ctx$model
    )
  } else {
    resolve_claude_code_execution_model(
      selected_model = ctx$model,
      prompt = ctx$prompt,
      workdir = kaynak_calisma_dizini %||% calisma_dizini,
      document_context = dokuman_baglami
    )
  }

  if (!isTRUE(model_cozumu$allow_run)) {
    cc_release_runtime_lease(prep$runtime_lease %||% "")
    cc_fail_run_preparation(ctx, model_cozumu$reason)
    return(invisible(FALSE))
  }

  efektif_model <- model_cozumu$model %||% ctx$model

  if (!is.null(rv$current_runtime_model) &&
      !identical(rv$current_runtime_model, efektif_model)) {
    rv$cli_session_id <- NULL
    rv$conversation_context <- list()
    rv$active_runtime_workdir <- NULL
    rv$active_runtime_source <- NULL

    cc_log_info(paste(
      CLAUDE_CODE_LOG_PREFIX,
      "Çalıştırılan model değişti, CLI oturumu sıfırlandı. Yeni model:",
      efektif_model
    ))
  }

  rv$current_runtime_model <- efektif_model

  if (isTRUE(model_cozumu$fallback_used)) {
    try(showNotification(
      paste0(
        "Doküman uyumluluğu için geçici olarak düşünmeyen modele geçildi: ",
        efektif_model
      ),
      type = "warning",
      duration = 6, session = session
    ), silent = TRUE)
  }

  if (exists("cc_persist_session_begin", mode = "function", inherits = TRUE)) {
    cc_persist_session_begin(
      rv = rv,
      user_id = ctx$user_id,
      prompt = ctx$prompt,
      workdir = ctx$workdir,
      source_workdir = kaynak_calisma_dizini,
      runtime_workdir = calisma_dizini,
      model = efektif_model,
      runtime_model = efektif_model,
      character_id = ctx$character_id
    )
  }

  # İkili doküman görevleri CLI yerine yerel özetleme yoluna gider.
  if (isTRUE(dokuman_baglami$has_binary_docs)) {
    sonuc <- cc_handle_document_summary_run(
      session = session,
      ns = ns,
      rv = rv,
      run_request_id = ctx$run_request_id,
      dokuman_baglami = dokuman_baglami,
      model = efektif_model,
      zaman_asimi = ctx$timeout,
      kaynak_calisma_dizini = kaynak_calisma_dizini,
      calisma_dizini = calisma_dizini,
      effective_user_id = ctx$user_id,
      kullanici_prompt = ctx$prompt,
      karakter = ctx$character,
      karakter_id = ctx$character_id,
      karakter_renk = ctx$accent,
      runtime_lease = prep$runtime_lease %||% "",
      # Özet worker'ı izole çıktı alanına yazar; kaynak klasöre terfi ana
      # süreçteki iptal korumalı geri çağrıda yapılır.
      cikti_dizini = prep$layout$output %||% "",
      finalize_streaming = ctx$finalize_streaming,
      observe_dir_contents = ctx$observe_dir_contents
    )
    baslatma_basarili <- lease_handed_off <- isTRUE(sonuc)
    return(invisible(baslatma_basarili))
  }

  oturum_id <- rv$cli_session_id

  stream_env <- new.env(parent = emptyenv())
  stream_env$baslangic <- Sys.time()
  stream_env$zaman_asimi <- ctx$timeout
  stream_env$karakter_renk <- ctx$accent
  stream_env$karakter_adi <- ctx$character$display_name
  stream_env$karakter_id <- ctx$character_id
  stream_env$zaman_damgasi <- format(Sys.time(), "%H:%M:%S")
  stream_env$prompt <- ctx$prompt
  stream_env$calisma_dizini <- calisma_dizini
  stream_env$kaynak_calisma_dizini <- kaynak_calisma_dizini
  stream_env$mirror_kullanildi <- mirror_kullanildi
  stream_env$runtime_layout <- prep$layout
  stream_env$runtime_lease <- prep$runtime_lease %||% ""
  stream_env$user_id <- ctx$user_id
  stream_env$persist_record_id <- rv$active_persist_record_id
  stream_env$session_token <- session$token %||% format(Sys.time(), "%Y%m%d%H%M%S")
  stream_env$request_id <- ctx$run_request_id
  stream_env$tum_satirlar <- character(0)
  stream_env$durduruldu <- FALSE
  stream_env$oturum_id <- NULL
  stream_env$workdir_snapshot <- prep$snapshot %||% list()
  stream_env$cikti_islendi <- FALSE

  rv$stream_env <- stream_env
  rv$poll_state <- stream_env

  cli_args <- cc_policy_build_cli_args(
    prompt = prep$run_prompt %||% ctx$prompt,
    output_format = "stream-json",
    model = efektif_model,
    session_id = oturum_id,
    include_partial_messages = TRUE,
    verbose = TRUE,
    user_id = ctx$user_id,
    settings_data = ctx$settings_data,
    workdir = kaynak_calisma_dizini %||% calisma_dizini
  )

  cc_send_run_stage(session, ns, "model")

  # Süreç başlatıldıktan SONRA FIRLATILAN bir hatada CLI çocuğu öldürülmelidir;
  # aksi halde başıboş bir Claude süreci arka planda çalışmaya devam ederdi.
  #
  # KAPSAM: bu dal yalnızca İSTİSNA fırlatan adımları kapsar (ör. `rv` yazımı).
  # Aşama bildirimi bu dala GİRMEZ: `cc_send_run_stage()` sözleşme gereği
  # ÖLÜMCÜL DEĞİLDİR ve gönderim hatasında istisna yerine FALSE döner. Kullanıcı
  # süreç başladıktan hemen sonra sekmeyi kapattığında çalıştırma BİLİNÇLİ olarak
  # sürdürülür: üretilen çıktılar kaynak klasöre aktarılmalıdır (bkz. çıktı
  # gönderim yolundaki aynı karar). Gönderim hatası yalnızca loglanır.
  baslatilan_surec <- NULL
  # Hata dalının sonucu ÇAĞIRANA bildirilir. Eskiden `tryCatch()` dönüşü yok
  # sayılıp fonksiyon koşulsuz `invisible(TRUE)` döndürüyordu; süreç başladıktan
  # sonraki her istisna (öldürülen süreç + `failed` kalıcılaştırma dâhil)
  # çağırana BAŞARI olarak raporlanıyordu.

  baslatma_basarili <- tryCatch({
    cc_log_info(paste(CLAUDE_CODE_LOG_PREFIX, "[PROCESS_START] Canlı akış başlatılıyor"))

    komut <- build_processx_command(ctx$cli_path, cli_args, workdir = calisma_dizini)

    komut$env <- cc_apply_runtime_api_key_env(
      env = komut$env,
      api_key = ctx$api_key
    )

    proc <- processx::process$new(
      command = komut$command,
      args = komut$args,
      env = komut$env,
      wd = komut$wd %||% calisma_dizini,
      stdout = "|",
      stderr = "|",
      cleanup = TRUE,
      cleanup_tree = TRUE,
      windows_verbatim_args = isTRUE(komut$windows_verbatim_args)
    )

    # `tryCatch` gövdesi çağıran çerçevede değerlendirilir; `<<-` yerel bağı
    # atlayıp genel ortama yazar ve hata dalı süreci NULL görürdü.
    baslatilan_surec <- proc
    cc_bind_runtime_lease(prep$runtime_lease %||% "", proc)
    rv$active_process <- proc
    lease_handed_off <- TRUE
    # Dönüş değeri DENETLENİR ama çalıştırmayı kesmez: sinyal gözlemlenebilir
    # olsun diye loglanır (sessizce yok saymak, yukarıdaki kapsam notunu
    # doğrulanamaz hâle getiriyordu).
    if (!isTRUE(cc_send_run_stage(session, ns, "calisiyor"))) {
      cc_log_warn(paste(
        CLAUDE_CODE_LOG_PREFIX,
        "[PROCESS_START] 'Çalışıyor' aşaması bildirilemedi (oturum kapalı olabilir);",
        "çalıştırma sürüyor."
      ))
    }

    TRUE
  }, error = function(e) {
    hata_metni <- conditionMessage(e)

    if (!is.null(baslatilan_surec)) {
      lease_handed_off <<- TRUE
      lease <- stream_env$runtime_lease %||% ""
      # Kira artık emekli edilen sürecin; sonlandırıcı onu ölüm doğrulanmadan
      # bırakmasın diye çalıştırma durumundan çıkarılır.
      stream_env$runtime_lease <- ""
      if (is.function(ctx$retire_unadopted)) ctx$retire_unadopted(baslatilan_surec) else
        mergen_retire_process(baslatilan_surec, function() cc_release_runtime_lease(lease))
      rv$active_process <- NULL
      # Süreç öldürüldü: lease devri geçersizdir. Aksi hâlde lease'i tazeleyen
      # yoklama gözlemcisi hiç kurulmuyor ve kilit orphan TTL'ine kadar tutuluyordu.
    }
    log_error(paste(
      CLAUDE_CODE_LOG_PREFIX,
      "Akış başlatma hatası:",
      gsub("[{}]", "", hata_metni)
    ))

    if (exists("cc_persist_run_result", mode = "function", inherits = TRUE)) {
      cc_persist_run_result(
        rv = rv,
        env = stream_env,
        status = "failed",
        final_output = CC_RUN_START_FAILED_MESSAGE,
        exit_code = NA_integer_,
        duration = as.numeric(difftime(Sys.time(), stream_env$baslangic, units = "secs")),
        tool_uses = list(),
        downloads = list(),
        cli_session_id = oturum_id
      )
    }

    # Ham süreç hatası (iç yollar dâhil) yalnızca loga yazılır; kullanıcıya
    # sade ve yönlendirici bir ileti gösterilir.
    cc_fail_run_preparation(ctx, CC_RUN_START_FAILED_MESSAGE)

    FALSE
  })

  invisible(isTRUE(baslatma_basarili))
}
