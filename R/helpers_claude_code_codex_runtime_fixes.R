# ==============================================================================
# Dosya Yolu: R/helpers_claude_code_codex_runtime_fixes.R
# Açıklama: PR #672 Codex incelemesinde kalan yarış, sınır ve hata-yayılımı
#           bulgularının runtime/input/sahiplik/doküman bölümünü düzeltir.
#           Çıktı ve deadline düzeltmeleri ayrı output hardening dosyasındadır.
# ==============================================================================

# YÜKLEME DENETİMİ KULLANILAN TÜM KİLİT YARDIMCILARINI kapsar. Yalnızca
# `.cc_codex_acquire_dir_lock()` doğrulandığında, eksik `reap`/`touch`
# yardımcısı yükleme anında değil TERFİ sırasında (`kirayi_tazele()` /
# `.kilidi_birak()` içinde) hata veriyordu; o noktada geçici dosya ve kilit
# dizini diskte kalabiliyordu.
for (.cc_codex_gerekli_kilit in c(".cc_codex_acquire_dir_lock",
                                  ".cc_codex_reap_dir_lock",
                                  ".cc_codex_touch_dir_lock",
                                  ".cc_codex_lock_owner_token")) {
  if (!exists(.cc_codex_gerekli_kilit, mode = "function", inherits = TRUE)) {
    stop(
      paste0("Codex runtime kilit katmanı eksik: ", .cc_codex_gerekli_kilit),
      call. = FALSE
    )
  }
}
rm(.cc_codex_gerekli_kilit)

.cc_codex_original_mirror_directory_to_local_workspace <- mirror_directory_to_local_workspace
.cc_codex_original_cc_select_input_files <- cc_select_input_files
.cc_codex_original_cc_scan_directory_bounded <- cc_scan_directory_bounded
.cc_codex_original_cc_plan_output_sync <- cc_plan_output_sync
.cc_codex_original_cc_apply_output_sync_plan <- cc_apply_output_sync_plan
.cc_codex_original_cc_process_run_outputs <- cc_process_run_outputs
.cc_codex_original_cc_prepare_run_workspace <- cc_prepare_run_workspace
.cc_codex_original_cc_dispatch_run_preparation <- cc_dispatch_run_preparation
.cc_codex_original_cc_run_prepare_worker_globals <- cc_run_prepare_worker_globals
.cc_codex_original_cc_run_output_worker_globals <- cc_run_output_worker_globals
.cc_codex_original_prepare_claude_code_document_context <- prepare_claude_code_document_context

.cc_codex_path_key <- function(path) {
  # Kodlama UTF-8'e sabitlenir; Türkçe Windows'ta yerel kodlamalı ve UTF-8
  # işaretli aynı ad farklı katlanır ve eşleşme tutmaz.
  path <- enc2utf8(as.character(path %||% character(0)))
  if (.Platform$OS.type == "windows") tolower(path) else path
}

.cc_codex_guard_check <- function(guard) {
  if (is.function(guard)) guard()
  invisible(TRUE)
}

# Unknown sizes must fail closed. This protects preflight, input limits and output
# scans on flaky UNC shares where file.info() can return NA.
cc_scan_directory_bounded <- function(...) {
  sonuc <- .cc_codex_original_cc_scan_directory_bounded(...)
  if (!is.list(sonuc) || !length(sonuc$files %||% character(0))) return(sonuc)

  boyutlar <- tryCatch(
    suppressWarnings(as.numeric(file.info(sonuc$files)$size)),
    error = function(e) rep(NA_real_, length(sonuc$files))
  )
  bilinmeyen <- !is.finite(boyutlar)
  if (any(bilinmeyen)) {
    yollar <- as.character(sonuc$files[bilinmeyen])
    sonuc$ok <- FALSE
    sonuc$errors <- unique(c(
      as.character(sonuc$errors %||% character(0)),
      paste0("Dosya boyutu belirlenemedi: ", yollar)
    ))
    sonuc$skipped <- unique(c(as.character(sonuc$skipped %||% character(0)), yollar))
  }
  sonuc
}

# Requested inputs with unknown sizes are never counted as zero or silently
# replaced by an automatic subset.
cc_select_input_files <- function(prompt,
                                  files,
                                  file_sizes = NULL,
                                  root = "",
                                  explicit_files = character(0),
                                  limits = NULL) {
  files <- as.character(files %||% character(0))
  relatives <- if (length(files)) cc_scan_relative_paths(files, root) else character(0)
  sizes <- suppressWarnings(as.numeric(file_sizes %||% rep(NA_real_, length(files))))
  if (length(sizes) != length(files)) sizes <- rep(NA_real_, length(files))

  required_keys <- unique(c(
    basename(as.character(explicit_files %||% character(0))),
    gsub("\\", "/", as.character(explicit_files %||% character(0)), fixed = TRUE),
    cc_extract_prompt_file_mentions(prompt)
  ))
  required_keys <- required_keys[nzchar(required_keys)]
  unknown_required <- character(0)
  if (length(files) && length(required_keys)) {
    unknown_required <- relatives[
      !is.finite(sizes) & .cc_prepare_mention_matches(files, relatives, required_keys)
    ]
  }

  sonuc <- .cc_codex_original_cc_select_input_files(
    prompt = prompt,
    files = files,
    file_sizes = file_sizes,
    root = root,
    explicit_files = explicit_files,
    limits = limits
  )

  selected <- as.character(sonuc$files %||% character(0))
  if (length(selected)) {
    selected_sizes <- tryCatch(
      suppressWarnings(as.numeric(file.info(selected)$size)),
      error = function(e) rep(NA_real_, length(selected))
    )
    max_file_bytes <- suppressWarnings(as.numeric(
      cc_runtime_limit("max_input_file_bytes", 25 * 1024^2, limits)
    )[1])
    max_total_bytes <- suppressWarnings(as.numeric(
      cc_runtime_limit("max_input_total_bytes", 100 * 1024^2, limits)
    )[1])
    running_total <- 0
    bad <- !is.finite(selected_sizes) | selected_sizes > max_file_bytes
    for (i in seq_along(selected_sizes)) {
      if (!bad[i] && running_total + selected_sizes[i] <= max_total_bytes) {
        running_total <- running_total + selected_sizes[i]
      } else {
        bad[i] <- TRUE
      }
    }
    if (any(bad)) {
      bad_rel <- as.character(sonuc$relatives %||% basename(selected))[bad]
      sonuc$files <- selected[!bad]
      sonuc$relatives <- as.character(sonuc$relatives %||% basename(selected))[!bad]
      sonuc$skipped <- unique(c(as.character(sonuc$skipped %||% character(0)), bad_rel))
      if (!identical(sonuc$selection_mode %||% "auto", "auto")) {
        sonuc$required_skipped <- unique(c(
          as.character(sonuc$required_skipped %||% character(0)), bad_rel
        ))
      }
      sonuc$truncated <- TRUE
    }
  }

  if (length(unknown_required)) {
    sonuc$skipped <- unique(c(as.character(sonuc$skipped %||% character(0)), unknown_required))
    sonuc$required_skipped <- unique(c(
      as.character(sonuc$required_skipped %||% character(0)), unknown_required
    ))
    sonuc$truncated <- TRUE
  }

  final_sizes <- if (length(sonuc$files %||% character(0))) {
    suppressWarnings(as.numeric(file.info(sonuc$files)$size))
  } else numeric(0)
  sonuc$total_bytes <- if (length(final_sizes) && all(is.finite(final_sizes))) sum(final_sizes) else 0
  sonuc
}

# Copy each request into a private input tree, then atomically swap the entire
# tree under an ownership-aware lock. This clears stale inputs and prevents an
# older worker from interleaving bytes with a newer request.
mirror_directory_to_local_workspace <- function(source_dir,
                                                target_dir,
                                                prompt = NULL,
                                                explicit_files = character(0),
                                                limits = NULL,
                                                scan = NULL,
                                                ownership_guard = NULL) {
  parent <- dirname(target_dir)
  dir.create(parent, recursive = TRUE, showWarnings = FALSE)
  token <- paste0(Sys.getpid(), "-", sprintf("%08d", sample.int(1e8, 1L)))
  staging <- file.path(parent, paste0(".input-stage-", token))
  backup <- file.path(parent, paste0(".input-backup-", token))
  lock_dir <- file.path(parent, ".input-promote.lock")
  unlink(c(staging, backup), recursive = TRUE, force = TRUE)

  sonuc <- .cc_codex_original_mirror_directory_to_local_workspace(
    source_dir = source_dir,
    target_dir = staging,
    prompt = prompt,
    explicit_files = explicit_files,
    limits = limits,
    scan = scan,
    ownership_guard = ownership_guard
  )
  if (!isTRUE(sonuc$ok)) {
    unlink(staging, recursive = TRUE, force = TRUE)
    return(sonuc)
  }

  # Kaynak kopyalanırken büyüyebilir. Etkin girdinin yerini almadan önce özel
  # hazırlama ağacına gerçekten ulaşan baytları doğrula.
  staged_files <- as.character(sonuc$copy$copied %||% character(0))
  staged_sizes <- suppressWarnings(as.numeric(file.info(staged_files)$size))
  max_file_bytes <- suppressWarnings(as.numeric(
    cc_runtime_limit("max_input_file_bytes", 25 * 1024^2, limits)
  )[1])
  max_total_bytes <- suppressWarnings(as.numeric(
    cc_runtime_limit("max_input_total_bytes", 100 * 1024^2, limits)
  )[1])
  staging_invalid <- length(staged_sizes) != length(staged_files) ||
    any(!is.finite(staged_sizes)) || any(staged_sizes > max_file_bytes) ||
    sum(staged_sizes) > max_total_bytes
  if (isTRUE(staging_invalid)) {
    unlink(staging, recursive = TRUE, force = TRUE)
    stop("Kopyalanan runtime girdileri güvenli dosya boyutu sınırlarını aşıyor.", call. = FALSE)
  }

  .cc_codex_guard_check(ownership_guard)
  kilit_jetonu <- .cc_codex_acquire_dir_lock(lock_dir, ownership_guard)
  if (!nzchar(kilit_jetonu)) {
    unlink(staging, recursive = TRUE, force = TRUE)
    stop("Runtime input terfi kilidi alınamadı.", call. = FALSE)
  }
  # Kilit YALNIZCA okunabilir marker bizim jetonumuzu taşıyorsa bırakılır;
  # okunamayan marker sahiplik kanıtı değildir.
  # BIRAKMA SINIRLI OLARAK YENİDEN DENENİR: reaper dizinini o anda başka bir
  # süreç tutuyorsa tek deneme `FALSE` dönüyor ve kilit bayat geri kazanımına
  # kadar duruyordu; sonraki terfi gereksiz yere bekliyordu. Bu blok ARKA PLAN
  # worker'ında çalışır (ana Shiny olay döngüsü değil), bu yüzden kısa bekleme
  # güvenlidir; toplam bütçe ~150 ms ile sınırlıdır.
  .kilidi_birak <- function() {
    for (deneme in seq_len(3L)) {
      if (!dir.exists(lock_dir)) return(invisible(TRUE))
      if (isTRUE(.cc_codex_reap_dir_lock(lock_dir, kilit_jetonu))) {
        return(invisible(TRUE))
      }
      Sys.sleep(0.05)
    }
    invisible(FALSE)
  }
  on.exit(.kilidi_birak(), add = TRUE)

  # CANLI KİRA: aşağıdaki rename/temizlik/normalizePath adımları yavaş bir UNC
  # paylaşımında bayatlık eşiğini meşru olarak aşabiliyor ve İKİNCİ bir worker
  # kilidi kırıp aynı runtime ağacını eşzamanlı terfi ettirebiliyordu.
  # TAZELEME SONUCU DENETLENİR: `FALSE` sahipliğin kaybedildiği anlamına gelir
  # (kilit kırılmış ve başka bir worker almış olabilir). Bu durumda terfi
  # DURDURULUR; yalnızca tazelemek eşzamanlı terfiyi engellemiyordu.
  kirayi_tazele <- function(zorunlu = TRUE) {
    tazelendi <- isTRUE(.cc_codex_touch_dir_lock(lock_dir, kilit_jetonu))
    if (!tazelendi && isTRUE(zorunlu)) {
      stop("Runtime input terfi kilidinin sahipliği kaybedildi; terfi durduruldu.",
           call. = FALSE)
    }
    invisible(tazelendi)
  }

  if (!kirayi_tazele(zorunlu = FALSE)) {
    unlink(staging, recursive = TRUE, force = TRUE)
    stop("Runtime input terfi kilidinin sahipliği kaybedildi; terfi durduruldu.",
         call. = FALSE)
  }
  .cc_codex_guard_check(ownership_guard)
  had_target <- dir.exists(target_dir)
  if (had_target && !isTRUE(file.rename(target_dir, backup))) {
    unlink(staging, recursive = TRUE, force = TRUE)
    stop("Eski runtime input alanı güvenli biçimde yedeklenemedi.", call. = FALSE)
  }

  restore <- function() {
    unlink(target_dir, recursive = TRUE, force = TRUE)
    if (dir.exists(backup)) file.rename(backup, target_dir)
    invisible(NULL)
  }

  promoted <- FALSE
  err <- tryCatch({
    kirayi_tazele()
    .cc_codex_guard_check(ownership_guard)
    if (!isTRUE(file.rename(staging, target_dir))) {
      stop("Yeni runtime input alanı atomik olarak terfi ettirilemedi.", call. = FALSE)
    }
    promoted <- TRUE
    .cc_codex_guard_check(ownership_guard)
    NULL
  }, error = function(e) e)

  if (!is.null(err)) {
    # SAHİPLİK DOĞRULANMADAN GERİ YÜKLEME YAPILMAZ. `target_dir` bu noktada
    # `backup` konumuna taşınmış olabilir ve hata, kilidi BAŞKA bir worker'ın
    # devralmasından kaynaklanmış olabilir. O worker bu arada KENDİ `target_dir`
    # ağacını terfi ettirdiyse `restore()` onu siler ve eski girdiyi geri
    # koyardı. Sahiplik kaybedilmişse eski worker `target_dir` üzerinde HİÇBİR
    # işlem yapmaz; `backup` diskte kalır ve bayat runtime temizliğine bırakılır.
    sahiplik_var <- identical(.cc_codex_lock_owner_token(lock_dir), kilit_jetonu)
    if (isTRUE(sahiplik_var)) {
      if (promoted || had_target) restore()
    } else {
      try(
        log_warn(paste(
          "[RUNTIME_WORKDIR] Terfi kilidi sahipliği kaybedildi;",
          "geri yükleme YAPILMADI (yedek korunuyor):", backup
        )),
        silent = TRUE
      )
    }
    unlink(staging, recursive = TRUE, force = TRUE)
    stop(conditionMessage(err), call. = FALSE)
  }
  # Terfi TAMAMLANDI: bu noktadan sonra sahiplik kaybı geri alınamaz, bu yüzden
  # hata yerine uyarı yazılır (dosyalar zaten yerinde).
  kirayi_tazele(zorunlu = FALSE)
  unlink(backup, recursive = TRUE, force = TRUE)
  kirayi_tazele(zorunlu = FALSE)

  old_prefix <- paste0(normalizePath(staging, winslash = "/", mustWork = FALSE), "/")
  new_prefix <- paste0(normalizePath(target_dir, winslash = "/", mustWork = FALSE), "/")
  # Karşılaştırma iki tarafta da AYNI kanonik biçimde yapılır: ham yol
  # normalizePath'ten geçmediğinde Windows 8.3 kısa ad / harf büyüklüğü farkı
  # eşleşmeyi düşürüyor ve yol silinecek staging dizinini göstermeye devam
  # ediyordu (bozuk indirme bağlantısı).
  old_prefix_key <- .cc_codex_path_key(old_prefix)
  remap <- function(x) {
    x <- gsub("\\", "/", as.character(x %||% character(0)), fixed = TRUE)
    vapply(x, function(path) {
      cozulen <- try(normalizePath(path, winslash = "/", mustWork = FALSE), silent = TRUE)
      if (inherits(cozulen, "try-error")) cozulen <- path
      kanonik <- gsub("\\", "/", cozulen, fixed = TRUE)
      if (startsWith(.cc_codex_path_key(kanonik), old_prefix_key)) {
        return(paste0(new_prefix, substring(kanonik, nchar(old_prefix) + 1L)))
      }
      if (startsWith(path, old_prefix)) {
        return(paste0(new_prefix, substring(path, nchar(old_prefix) + 1L)))
      }
      # Tam dosya sistemi yolu loglanmaz: redaksiyon katmanı bilinen sırları
      # maskeler, keyfi yolları maskelemez. Yalnızca kararlı bir tanımlayıcı
      # (dosya adı) yazılır.
      try(log_warn(paste(
        CLAUDE_CODE_LOG_PREFIX,
        "Staging yolu hedefe eşlenemedi; yol olduğu gibi bırakıldı:",
        basename(path)
      )), silent = TRUE)
      path
    }, character(1), USE.NAMES = FALSE)
  }
  sonuc$copy$copied <- remap(sonuc$copy$copied)
  if (length(sonuc$copy$results %||% list())) {
    sonuc$copy$results <- lapply(sonuc$copy$results, function(x) {
      x$dest_path <- remap(x$dest_path)
      x
    })
  }
  sonuc
}

# All selected directories now use the isolated input/output layout. A source
# path that cannot be resolved is rejected before the CLI is launched.
prepare_claude_runtime_workdir <- function(workdir,
                                           user_id = NULL,
                                           runtime_token = NULL,
                                           existing_runtime_workdir = NULL,
                                           prompt = NULL,
                                           explicit_files = character(0),
                                           limits = NULL,
                                           ownership_guard = NULL) {
  if (is.null(workdir) || !nzchar(workdir)) return(.cc_runtime_prepare_result(workdir))

  original_workdir <- as.character(workdir %||% "")[1]
  source_dir <- resolve_claude_runtime_source_dir(original_workdir)
  if (!nzchar(source_dir) || !dir.exists(source_dir)) {
    stop(paste0(
      "Seçilen çalışma dizini çözülemedi veya erişilemiyor: ", original_workdir
    ), call. = FALSE)
  }

  scan <- cc_scan_source_workdir(source_dir, limits = limits)
  preflight <- cc_evaluate_workdir_preflight(scan, limits = limits)
  if (isTRUE(preflight$blocked)) {
    stop(preflight$message %||% "Kaynak klasör taraması başarısız oldu.", call. = FALSE)
  }

  reuse <- isTRUE(.cc_runtime_workdir_reusable(existing_runtime_workdir, user_id))
  runtime_root <- if (reuse) {
    normalizePath(existing_runtime_workdir, winslash = "/", mustWork = FALSE)
  } else {
    candidate <- file.path(cc_runtime_user_dir(user_id), .cc_runtime_workdir_token(runtime_token))
    if (!dir.exists(candidate) && !dir.create(candidate, recursive = TRUE, showWarnings = FALSE)) {
      stop("İzole runtime çalışma alanı oluşturulamadı.", call. = FALSE)
    }
    normalizePath(candidate, winslash = "/", mustWork = FALSE)
  }

  layout <- cc_runtime_ensure_layout(list(
    root = runtime_root,
    input = file.path(runtime_root, "input"),
    output = file.path(runtime_root, "output"),
    metadata = file.path(runtime_root, "metadata"),
    document_support = file.path(runtime_root, "document_support")
  ))

  transfer <- mirror_directory_to_local_workspace(
    source_dir = source_dir,
    target_dir = layout$input,
    prompt = prompt,
    explicit_files = explicit_files,
    limits = limits,
    scan = scan,
    ownership_guard = ownership_guard
  )
  if (!isTRUE(transfer$ok)) {
    stop(transfer$message %||% "Gerekli girdi dosyaları runtime alanına kopyalanamadı.", call. = FALSE)
  }

  .cc_runtime_prepare_result(
    workdir = layout$root,
    source_dir = source_dir,
    mirrored = TRUE,
    reused = reuse,
    layout = layout,
    selection = transfer$selection,
    preflight = preflight,
    scan = scan
  )
}

# Ownership marker updates are serialized, atomically promoted, and fail closed.
cc_claim_runtime_ownership <- function(runtime_workdir, request_id, handoff = NULL) {
  owner <- cc_runtime_owner_file(runtime_workdir)
  request_id <- as.character(request_id %||% "")[1]
  if (!nzchar(owner) || !nzchar(request_id)) return("")
  if (!is.null(handoff)) {
    if (!cc_runtime_handoff_eligible(runtime_workdir, handoff$user_id)) return("")
  } else dir.create(dirname(owner), recursive = TRUE, showWarnings = FALSE)
  lock_dir <- paste0(owner, ".lock")
  # Bu çağrı ana Shiny olay döngüsünde yapılır ve her bekleme TÜM oturumları
  # geciktirir. Sahiplik talebi EN İYİ ÇABA'dır (başarısızlıkta "" döner ve
  # çağıran güvenli yola düşer), bu yüzden ana süreçteki bekleme bütçesi
  # ~250 ms'e (5 x 0.05 sn) indirilmiştir. Tam eşzamansız devralma, çalıştırma
  # yaşam döngüsünün senkron sözleşmesini değiştirmeyi gerektirir; bu PR
  # kapsamında bilinçli olarak yapılmadı.
  kilit_jetonu <- .cc_codex_acquire_dir_lock(lock_dir, attempts = if (is.null(handoff)) 5L else 1L)
  if (!nzchar(kilit_jetonu)) return("")
  # Kilit YALNIZCA okunabilir marker bizim jetonumuzu taşıyorsa bırakılır;
  # okunamayan marker sahiplik kanıtı değildir.
  # BURADA YENİDEN DENEME YOKTUR: bu fonksiyon ANA Shiny olay döngüsünde
  # çalışır ve `on.exit` içindeki her `Sys.sleep()` TÜM oturumları geciktirir.
  # Bırakma başarısız olursa kilit bayat geri kazanımıyla temizlenir; sahiplik
  # talebi zaten EN İYİ ÇABA'dır (bkz. yukarıdaki bütçe notu).
  on.exit(.cc_codex_reap_dir_lock(lock_dir, kilit_jetonu), add = TRUE)

  tmp <- paste0(owner, ".", Sys.getpid(), ".tmp")
  ok <- cc_with_runtime_cleanup_lock(runtime_workdir, fallback = FALSE, attempts = 1L, {
    if (cc_runtime_has_foreign_lease(runtime_workdir, request_id, devral = TRUE)) FALSE else
      tryCatch({
        writeLines(request_id, tmp, useBytes = TRUE)
        if (file.exists(owner) && !isTRUE(unlink(owner, force = TRUE) == 0L)) stop("owner unlink")
        if (!isTRUE(file.rename(tmp, owner))) stop("owner promote")
        if (!identical(readLines(owner, warn = FALSE, n = 1L), request_id)) stop("Sahiplik doğrulanamadı.")
        if (!is.null(handoff)) {
          lease <- cc_runtime_request_lease(runtime_workdir, request_id)
          saveRDS(lease, handoff$journal)
          if (!isTRUE(cc_bind_runtime_lease(lease))) stop("Çalışma kirası alınamadı.")
        }
        TRUE
      }, error = function(e) FALSE)
  })
  unlink(tmp, force = TRUE)
  if (isTRUE(ok)) owner else ""
}

cc_runtime_ownership_is <- function(runtime_workdir, request_id) {
  owner <- cc_runtime_owner_file(runtime_workdir)
  request_id <- as.character(request_id %||% "")[1]
  if (!nzchar(owner) || !nzchar(request_id) || !file.exists(owner)) return(FALSE)
  value <- tryCatch(readLines(owner, warn = FALSE, n = 1L), error = function(e) character(0))
  length(value) == 1L && nzchar(value[1]) && identical(value[1], request_id)
}

# Claim reuse ownership before the original dispatcher schedules any worker.
cc_dispatch_run_preparation <- function(ctx, attempt = 1L) {
  # Tarayıcı kapanınca ayrılan çalıştırmanın yetkili durumu ortak referanstadır.
  run_ref <- cc_run_state_reference(ctx$rv)
  ctx$rv <- run_ref$rv
  existing <- NULL
  if (!is.null(ctx$rv$active_runtime_source) &&
      !is.null(ctx$rv$active_runtime_workdir) &&
      identical(as.character(ctx$rv$active_runtime_source), as.character(ctx$workdir))) {
    existing <- as.character(ctx$rv$active_runtime_workdir)[1]
  }
  ctx$user_id <- mergen_canonical_user_id(ctx$user_id)
  if (ctx$user_id <= 0L) {
    cc_fail_run_preparation(ctx, "Çalışma alanı için kullanıcı doğrulanamadı.")
    return(invisible(FALSE))
  }
  if (nzchar(existing %||% "") && !cc_runtime_handoff_eligible(existing, ctx$user_id)) {
    # Aşağıdaki hazırlığa yalnızca önceden doğrulanmış kaynak proje girer.
    ctx$rv$cli_session_id <- ctx$rv$active_runtime_source <- ctx$rv$active_runtime_workdir <- NULL
    existing <- NULL
    try(showNotification("Önceki çalışma alanı kullanılamıyor. Yeni CLI oturumu açılacak.",
                         type = "warning", session = ctx$session), silent = TRUE)
  }
  if (!is.null(existing) && nzchar(existing)) {
    ctx$lease_journal <- tempfile("runtime_lease_", fileext = ".rds")
    claim <- cc_claim_runtime_ownership(existing, ctx$run_request_id,
      handoff = list(user_id = ctx$user_id, journal = ctx$lease_journal))
    if (!nzchar(claim)) {
      unlink(ctx$lease_journal, force = TRUE)
      # Son denemede de ön denetim ile devir arasında kök silinebilir.
      if (!dir.exists(existing) && !cc_runtime_handoff_eligible(existing, ctx$user_id) &&
          dir.exists(ctx$workdir) && cc_is_active_run(ctx$rv, ctx$run_request_id)) {
        ctx$rv$cli_session_id <- ctx$rv$active_runtime_source <- ctx$rv$active_runtime_workdir <- NULL
        ctx$lease_journal <- NULL
        try(showNotification("Önceki çalışma alanı silindi. Yeni CLI oturumu açılacak.",
                             type = "warning", session = ctx$session), silent = TRUE)
        return(.cc_codex_original_cc_dispatch_run_preparation(ctx))
      }
    }
    if (!nzchar(claim) && attempt < 40L && exists("cc_is_active_run", mode = "function") &&
        cc_is_active_run(ctx$rv, ctx$run_request_id)) {
      # Kısa temizlik kilidi çekişmesi olay döngüsünü bekletmeden yeniden denenir.
      later::later(function() shiny::isolate({
        ctx$rv <- run_ref$rv
        if (cc_is_active_run(ctx$rv, ctx$run_request_id)) {
          sonuc <- try(cc_dispatch_run_preparation(ctx, attempt + 1L), silent = TRUE)
          if (inherits(sonuc, "try-error") && cc_is_active_run(ctx$rv, ctx$run_request_id))
            cc_fail_run_preparation(ctx, conditionMessage(attr(sonuc, "condition")))
        }
      }), delay = 0.25)
      return(invisible(TRUE))
    }
    if (!nzchar(claim)) {
      cc_fail_run_preparation(
        ctx,
        "Yeniden kullanılan çalışma alanının sahipliği güvenli biçimde alınamadı; çalışma başlatılmadı."
      )
      return(invisible(FALSE))
    }
  }
  # İşçi kuyruğuna ulaşmadan reddedilen isteğin kirası ana süreçte kalmasın.
  teslim <- FALSE
  on.exit({
    if (!teslim && !is.null(ctx$lease_journal) && file.exists(ctx$lease_journal)) {
      cc_release_runtime_lease(cc_runtime_request_lease(existing, ctx$run_request_id))
      unlink(ctx$lease_journal, force = TRUE)
    }
  }, add = TRUE)
  teslim <- isTRUE(.cc_codex_original_cc_dispatch_run_preparation(ctx))
  invisible(teslim)
}

cc_scan_runtime_excluded_dirs <- function() c("input", "metadata", "document_support")

# Platform-aware path deduplication preserves distinct case-sensitive files.
deduplicate_claude_code_file_paths <- function(paths) {
  paths <- Filter(nzchar, as.character(paths %||% character(0)))
  if (!length(paths)) return(character(0))
  canonical <- vapply(paths, canonicalize_claude_code_file_path, character(1), USE.NAMES = FALSE)
  canonical <- canonical[nzchar(canonical)]
  canonical[!duplicated(.cc_codex_path_key(canonical))]
}

# Match requested documents by basename or relative-path suffix using platform
# case rules; explicitly requested omissions fail closed instead of disappearing.
cc_select_documents_for_request <- function(prompt,
                                            documents,
                                            explicit_files = character(0),
                                            limits = NULL) {
  documents <- unique(as.character(documents %||% character(0)))
  requested <- unique(c(
    basename(as.character(explicit_files %||% character(0))),
    gsub("\\", "/", as.character(explicit_files %||% character(0)), fixed = TRUE),
    cc_extract_prompt_file_mentions(prompt)
  ))
  requested <- requested[nzchar(requested)]
  requested_documents <- requested[
    tolower(tools::file_ext(requested)) %in% tolower(get_claude_code_binary_doc_extensions())
  ]
  if (!length(documents)) {
    if (length(requested_documents)) {
      stop(paste0(
        "Açıkça istenen dokümanlar seçilen klasörde bulunamadı: ",
        paste(unique(basename(requested_documents)), collapse = ", ")
      ), call. = FALSE)
    }
    return(list(files = character(0), selection_mode = "none", skipped = character(0), truncated = FALSE))
  }

  max_docs <- suppressWarnings(as.integer(cc_runtime_limit("max_documents", 10, limits))[1])
  if (is.na(max_docs) || max_docs < 1L) max_docs <- 1L
  max_doc_bytes <- suppressWarnings(as.numeric(
    cc_runtime_limit("max_document_bytes", 25 * 1024^2, limits)
  )[1])
  if (!is.finite(max_doc_bytes) || max_doc_bytes < 0) max_doc_bytes <- 25 * 1024^2
  max_total_bytes <- suppressWarnings(as.numeric(
    cc_runtime_limit("max_documents_total_bytes", 80 * 1024^2, limits)
  )[1])
  if (!is.finite(max_total_bytes) || max_total_bytes < 0) max_total_bytes <- 80 * 1024^2
  normalized <- gsub("\\", "/", documents, fixed = TRUE)
  candidate_key <- .cc_codex_path_key(normalized)
  base_key <- .cc_codex_path_key(basename(normalized))
  # Yukleme klasorundeki dosyalar diskte depolama onekli durur; kullanici
  # onlari arayuzde gordugu adla anar.
  display_key <- .cc_codex_path_key(.cc_prepare_display_names(normalized))
  request_key <- .cc_codex_path_key(requested)

  .cc_codex_doc_matches <- function(key) {
    vapply(
      seq_along(candidate_key),
      function(i) .cc_prepare_key_matches(
        c(base_key[i], display_key[i], candidate_key[i]), key
      ),
      logical(1)
    )
  }

  selected_idx <- integer(0)
  mode <- "auto"
  if (length(request_key)) {
    # Her (dokuman, anahtar) cifti icin tum dokuman listesini yeniden tarayan
    # eski kurgu O(n^2 * k) idi; anahtar basina TEK tarama ile ayni sonuc.
    eslesme <- rep(FALSE, length(documents))
    for (key in request_key) {
      eslesme <- eslesme | .cc_codex_doc_matches(key)
    }
    selected_idx <- which(eslesme)
    if (length(selected_idx)) mode <- "prompt"
  }

  # Kullanıcı AÇIKÇA bir doküman adı verdiyse ve o ad keşfedilen dokümanların
  # hiçbiriyle eşleşmiyorsa (ör. "missing.pdf" istendi, klasörde yalnızca
  # "other.pdf" var), otomatik sıralı aday kümesine düşmek YANLIŞTIR:
  # hazırlık hiç istenmemiş bir dokümanı çıkarır ve çalıştırma kullanıcının
  # sormadığı içerik için "başarılı" görünür. Bu durum kapalı biçimde
  # reddedilir.
  #
  # Aşırı engellemeyi önlemek için yalnızca GERÇEK doküman uzantısı taşıyan
  # anmalar dikkate alınır; sıradan düzyazıdaki "3.5", "v1.2" gibi noktalı
  # belirteçler bir çalıştırmayı bloke edemez.
  if (length(requested)) {
    dokuman_extleri <- tolower(get_claude_code_binary_doc_extensions())
    istenen_dokuman <- requested[
      tolower(tools::file_ext(requested)) %in% dokuman_extleri
    ]

    if (length(istenen_dokuman)) {
      istenen_anahtar <- .cc_codex_path_key(istenen_dokuman)
      eslesti <- vapply(istenen_anahtar, function(key) any(.cc_codex_doc_matches(key)), logical(1))
      eksik_dokuman <- istenen_dokuman[!eslesti]

      if (length(eksik_dokuman)) {
        stop(paste0(
          "Açıkça istenen dokümanlar seçilen klasörde bulunamadı: ",
          paste(unique(basename(eksik_dokuman)), collapse = ", ")
        ), call. = FALSE)
      }
    }
  }

  if (!length(selected_idx)) selected_idx <- order(candidate_key)

  sizes <- suppressWarnings(as.numeric(file.info(documents)$size))
  chosen <- character(0)
  skipped <- character(0)
  total <- 0
  truncated <- FALSE
  for (pos in seq_along(selected_idx)) {
    i <- selected_idx[pos]
    if (length(chosen) >= max_docs) {
      skipped <- c(skipped, documents[selected_idx[pos:length(selected_idx)]])
      truncated <- TRUE
      break
    }
    if (!is.finite(sizes[i]) || sizes[i] > max_doc_bytes) {
      skipped <- c(skipped, documents[i])
      if (!is.finite(sizes[i])) truncated <- TRUE
      next
    }
    if (total + sizes[i] > max_total_bytes) {
      skipped <- c(skipped, documents[selected_idx[pos:length(selected_idx)]])
      truncated <- TRUE
      break
    }
    chosen <- c(chosen, documents[i])
    total <- total + sizes[i]
  }
  if (!identical(mode, "auto") && length(skipped)) {
    stop(paste0(
      "Açıkça istenen dokümanların tümü güvenli sınırlar içinde hazırlanamadı: ",
      paste(basename(unique(skipped)), collapse = ", ")
    ), call. = FALSE)
  }

  list(files = chosen, selection_mode = mode, skipped = unique(skipped), truncated = truncated)
}

prepare_claude_code_document_context <- function(...) {
  args <- list(...)
  prompt <- as.character(args$prompt %||% "")[1]
  explicit_files <- as.character(args$explicit_files %||% character(0))
  requested <- unique(c(explicit_files, cc_extract_prompt_file_mentions(prompt)))
  requested_documents <- requested[
    tolower(tools::file_ext(requested)) %in% tolower(get_claude_code_binary_doc_extensions())
  ]
  if (length(requested_documents)) {
    runtime <- as.character(args$runtime_workdir %||% "")[1]
    source <- as.character(args$source_workdir %||% "")[1]
    has_candidates <- any(vapply(c(runtime, source), function(path) {
      nzchar(path) && dir.exists(path) && isTRUE(workdir_has_binary_documents(path))
    }, logical(1)))
    if (!has_candidates) {
      cc_select_documents_for_request(prompt, character(0), explicit_files, args$limits)
    }
  }
  result <- do.call(.cc_codex_original_prepare_claude_code_document_context, args)
  selection <- result$document_selection %||% list()
  if (!identical(selection$selection_mode %||% "auto", "auto") &&
      (isTRUE(selection$truncated) || length(selection$skipped %||% character(0)))) {
    stop(paste0(
      "Açıkça istenen dokümanların tümü güvenli sınırlar içinde hazırlanamadı: ",
      paste(basename(selection$skipped %||% character(0)), collapse = ", ")
    ), call. = FALSE)
  }
  result
}

# The worker deliberately catches document preparation exceptions so ordinary
# extractor failures can degrade gracefully. Explicitly requested omissions are
# different: convert that captured error into a blocked preparation result.
cc_prepare_run_workspace <- function(request) {
  result <- .cc_codex_original_cc_prepare_run_workspace(request)
  errors <- paste(
    as.character(result$document_context$extraction_errors %||% character(0)),
    collapse = " | "
  )
  # Ortak önek iki fail-closed durumu da kapsar: istenen doküman sınırlar
  # içinde hazırlanamadı VEYA klasörde hiç bulunamadı.
  if (grepl("Açıkça istenen doküman", errors, fixed = TRUE)) {
    result$ok <- FALSE
    result$blocked <- TRUE
    result$message <- errors
  }
  result
}
