# ==============================================================================
# Dosya Yolu: R/helpers_file_manager_state_runtime.R
# Açıklama: Dosya Yönetimi kalıcı refresh ve dosya state mutasyon yardımcıları.
# ==============================================================================

fm_create_file_action_helpers <- function(
  session,
  ns,
  module_values_provider,
  get_summarization_mode,
  resolve_allowed_extensions,
  show_unsupported_extension_toast,
  register_session_file,
  unregister_session_file,
  detach_in_parent,
  message_data,
  message_trigger,
  fm_debug
) {
  sync_file_to_context <- function(filename, summary = NULL, persisted_path = NULL) {
    module_values <- module_values_provider()
    if (!length(module_values$file_contents)) return(invisible(FALSE))

    updated <- FALSE
    for (id in names(module_values$file_contents)) {
      entry <- module_values$file_contents[[id]]
      if (!identical(entry$name, filename)) next

      if (!is.null(summary)) {
        module_values$file_contents[[id]]$summary <- summary
        fm_debug("sync", sprintf("summary updated for %s", filename))
      }

      if (!is.null(persisted_path) && nzchar(persisted_path)) {
        norm_path <- tryCatch({
          if (exists("normalize_mcp_path", mode = "function")) {
            normalize_mcp_path(persisted_path, must_exist = FALSE)
          } else {
            persisted_path
          }
        }, error = function(e) persisted_path)

        module_values$file_contents[[id]]$persisted_path <- norm_path
        module_values$file_contents[[id]]$datapath <- norm_path
        register_session_file(filename, norm_path)
        fm_debug("sync", sprintf("path updated for %s -> %s", filename, norm_path))
      }

      updated <- TRUE
    }

    invisible(updated)
  }

  # Aynı modülde yalnız sunucunun ürettiği satır kimliği değişir.
  eylem_sablonu <- NULL
  append_uploaded_file_row <- function(file_name, file_size, file_info, file_id) {
    module_values <- module_values_provider()
    if (is.null(eylem_sablonu)) {
      eylem_sablonu <<- fm_build_file_actions_html("MERGEN_SATIR_KIMLIGI", ns)
    }

    module_values$files <- rbind(
      module_values$files,
      fm_build_file_table_row(
        file_name = file_name,
        file_size = file_size,
        file_info = file_info,
        file_id = file_id,
        ns = ns,
        actions_html = gsub("MERGEN_SATIR_KIMLIGI", htmltools::htmlEscape(file_id, attribute = TRUE),
                            eylem_sablonu, fixed = TRUE)
      )
    )

    invisible(TRUE)
  }

  remove_file_by_name <- function(filename, quiet = FALSE, exact_path = NULL) {
    module_values <- module_values_provider()
    if (!length(module_values$file_contents)) return(invisible(FALSE))

    # KESİN YOL varsa ÖNCE onunla eşleştirilir. Yalnızca ada bakmak, AYNI ADLA
    # güncel başka bir yükleme varken BAŞARISIZ olanın yerine ONU kaldırıyordu
    # (geri alma yanlış kaydı siliyordu).
    kesin <- as.character(exact_path %||% "")[1]
    fid <- NULL
    if (length(kesin) == 1L && !is.na(kesin) && nzchar(kesin)) {
      for (id in names(module_values$file_contents)) {
        girdi <- module_values$file_contents[[id]]
        adaylar <- as.character(c(girdi$datapath, girdi$persisted_path, girdi$path))
        if (any(!is.na(adaylar) & nzchar(adaylar) & adaylar == kesin)) {
          fid <- id
          break
        }
      }
    }

    if (is.null(fid)) {
      for (id in names(module_values$file_contents)) {
        if (identical(module_values$file_contents[[id]]$name, filename)) {
          fid <- id
          break
        }
      }
    }

    if (is.null(fid)) return(invisible(FALSE))

    if (!is.null(session$userData$temp_files[[fid]])) {
      try(unlink(session$userData$temp_files[[fid]]), silent = TRUE)
      session$userData$temp_files[[fid]] <- NULL
    }

    module_values$files_in_context[[fid]] <- NULL
    detach_in_parent(filename)

    module_values$file_contents[[fid]] <- NULL
    unregister_session_file(filename)

    rm_idx <- which(
      grepl(paste0('data-file-id=\\"', fid, '\\"'), module_values$files$Islemler) |
        module_values$files$Dosya_Adi == filename
    )

    if (length(rm_idx) > 0) {
      module_values$files <- module_values$files[-rm_idx, , drop = FALSE]
    }

    if (!quiet) {
      showToast(session, paste("Dosya kaldırıldı:", filename), "info")
    }

    invisible(TRUE)
  }

  process_uploaded_file <- function(file_info, generate_message = TRUE) {
    module_values <- module_values_provider()

    normalized_upload <- fm_normalize_uploaded_file_info(file_info)
    file_info <- normalized_upload$file_info
    file_name <- normalized_upload$file_name

    file_size <- as.numeric(file_info$size %||% NA_real_)
    in_path <- as.character(file_info$datapath %||% file_info$path %||% "")

    fm_debug("process_start", sprintf("name=%s path=%s msg=%s", file_name, in_path, generate_message))

    if (!nzchar(file_name) || !nzchar(in_path) || !path_exists_relaxed(in_path)) {
      showToast(session, "Yüklenen dosya yolu okunamadı.", "error")
      fm_debug("process_abort", sprintf("invalid path for %s", file_name))
      return(NULL)
    }

    file_ext <- tolower(tools::file_ext(file_name))

    summarization_mode <- get_summarization_mode()
    allowed_extensions <- resolve_allowed_extensions(
      generate_message = generate_message,
      summarization_mode = summarization_mode
    )

    if (!file_ext %in% allowed_extensions) {
      show_unsupported_extension_toast(
        file_ext = file_ext,
        summarization_mode = summarization_mode
      )
      fm_debug("process_abort", sprintf("unsupported extension: %s", file_ext))
      return(NULL)
    }

    file_id <- paste0(
      "file_",
      floor(as.numeric(Sys.time()) * 1000000),
      "_",
      sample(100000:999999, 1)
    )

    # Yol yukarıda doğrulandı. Ağ paylaşımını ikinci kez sorgulama.
    stable_path <- in_path

    saved <- list(
      name = file_name,
      datapath = stable_path,
      size = file_size,
      type = file_info$type %||% "",
      id = file_id,
      persisted_path = stable_path
    )

    register_session_file(file_name, stable_path)
    fm_debug("process_saved", sprintf("id=%s persisted=%s", file_id, stable_path))

    module_values$file_contents[[file_id]] <- saved
    session$userData$temp_files[[file_id]] <- NULL

    append_uploaded_file_row(
      file_name = file_name,
      file_size = file_size,
      file_info = file_info,
      file_id = file_id
    )

    if (isTRUE(generate_message)) {
      html_message <- sprintf(
        "\U0001F4CE <b>%s</b> yüklendi. Yapay zekâya eklemek için Dosya Yönetimi'nde dosyanın solundaki <i>Model Bağlamı</i> kutusunu işaretleyin. Önizlemek için <a href='#' class='file-link js-file-action' data-action='view' data-file-id='%s'>tıklayın</a>.",
        htmltools::htmlEscape(file_name),
        file_id
      )

      message_data(list(
        content = paste(file_name, "yüklendi."),
        html = html_message,
        type = "system"
      ))
      message_trigger(message_trigger() + 1)
    }

    saved
  }

  list(
    sync_file_to_context = sync_file_to_context,
    append_uploaded_file_row = append_uploaded_file_row,
    remove_file_by_name = remove_file_by_name,
    process_uploaded_file = process_uploaded_file
  )
}

fm_create_refresh_from_user_folder <- function(
  session,
  ns,
  module_values_provider,
  module_user_id_chr,
  is_auth_ready,
  ensure_session_registry,
  attach_in_parent,
  process_uploaded_file_callback,
  refresh_guard,
  fm_debug
) {
  function(trigger = "manual") {
    uid <- module_user_id_chr()

    if (isTRUE(SSO_ENABLED) && !is_auth_ready()) {
      fm_debug("refresh_skip", sprintf("trigger=%s, auth henüz tamamlanmadı", trigger))
      return(invisible(NULL))
    }

    if (!fm_valid_user_id(uid)) {
      fm_debug("refresh_skip", sprintf("trigger=%s, geçersiz user_id=%s", trigger, uid))
      return(invisible(NULL))
    }

    request_id <- refresh_guard$next_id()

    # Tarama süresi ölçümü (envanter artık açılışın kritik yolunda değil).
    scan_started_at <- Sys.time()

    fm_debug("refresh_start", sprintf("trigger=%s request_id=%s", trigger, request_id))

    ensure_session_registry()

    module_values <- module_values_provider()

    previous_state <- list(
      files = module_values$files,
      file_contents = module_values$file_contents,
      files_in_context = module_values$files_in_context,
      session_registry = session$userData$current_session_files
    )

    df <- try(mergen_list_user_files(uid), silent = TRUE)

    if (!refresh_guard$is_latest(request_id)) {
      fm_debug("refresh_skip", sprintf(
        "trigger=%s request_id=%s eski kaldı; yeni yenileme isteği uygulanacak",
        trigger,
        request_id
      ))
      return(invisible(NULL))
    }

    if (inherits(df, "try-error")) {
      cond <- attr(df, "condition")
      msg <- if (inherits(cond, "condition")) conditionMessage(cond) else as.character(df)
      fm_debug("refresh_error", msg)
      fm_debug("refresh_restore", "önceki durum korunuyor")
      return(invisible(NULL))
    }

    source_tag <- attr(df, "source") %||% "unknown"

    if (is.null(df) || nrow(df) == 0) {
      fm_debug("refresh_skip", sprintf("empty result (source=%s), mevcut durum korunuyor", source_tag))
      return(invisible(NULL))
    }

    previously_attached_names <- unique(vapply(
      names(previous_state$files_in_context),
      function(fid) {
        entry <- previous_state$file_contents[[fid]]
        if (is.null(entry) || is.null(entry$name)) "" else as.character(entry$name)
      },
      character(1)
    ))
    previously_attached_names <- previously_attached_names[nzchar(previously_attached_names)]

    tryCatch({
      if (!refresh_guard$is_latest(request_id)) {
        fm_debug("refresh_skip", sprintf(
          "trigger=%s request_id=%s state uygulanmadan eski kaldı",
          trigger,
          request_id
        ))
        return(invisible(NULL))
      }

      module_values <- module_values_provider()

      module_values$files <- fm_empty_files_df()
      module_values$file_contents <- list()
      module_values$files_in_context <- list()
      session$userData$current_session_files <- list()

      fm_debug("refresh_found", sprintf("%d candidate file(s) (source=%s)", nrow(df), source_tag))

      # Boyut ve zamanı tek geçişte al. Okunamayan yollar için UNC yedeği korunur.
      yollar <- gsub("\\", "/", df$path, fixed = TRUE)
      bilgiler <- suppressWarnings(file.info(yollar, extra_cols = FALSE))
      for (i in seq_len(nrow(df))) {
        p <- df$path[i]
        display_name <- df$name[i]
        if (is.na(bilgiler$size[i]) && !path_exists_relaxed(p)) {
          fm_debug("refresh_skip", sprintf("skipping %s (missing on disk)", display_name))
          next
        }

        p_fixed <- yollar[i]
        if (is.na(bilgiler$size[i]) && !file.exists(p_fixed) && !fs::file_exists(p_fixed)) {
          if (grepl("^/[^/]", p_fixed)) {
            p_unc <- paste0("/", p_fixed)
            if (file.exists(p_unc) || fs::file_exists(p_unc)) {
              p_fixed <- p_unc
            }
          }
        }

        p <- p_fixed

        f_size <- bilgiler$size[i]
        if (is.na(f_size)) f_size <- tryCatch({
          s <- fs::file_info(p)$size
          if (is.na(s)) stop("NA size")
          as.numeric(s)
        }, error = function(e) {
          s <- suppressWarnings(file.info(p)$size)
          if (is.na(s)) 0 else as.numeric(s)
        })

        # Desteklenmeyen uzantılı ama diskte gerçekten var olan dosyalar (örn.
        # ajan üretimi .doc) SESSİZCE GİZLENMEZ ve her girişte yanıltıcı
        # "kaydedilemedi" toast'ı üretilmez: tabloya sınırlı işlemli (indir/sil)
        # bir satır eklenir; içerik ayrıştırılmaz, model bağlamına eklenemez.
        dosya_uzantisi <- tolower(tools::file_ext(display_name))
        izinli_uzantilar <- if (exists("fm_normal_allowed_extensions", mode = "function", inherits = TRUE)) {
          fm_normal_allowed_extensions()
        } else {
          character(0)
        }

        if (length(izinli_uzantilar) > 0 && !(dosya_uzantisi %in% izinli_uzantilar)) {
          fid <- paste0("file_", floor(as.numeric(Sys.time()) * 1000000), "_", sample(100000:999999, 1))
          module_values$file_contents[[fid]] <- list(
            name = display_name, datapath = p, size = f_size,
            type = "", id = fid, persisted_path = p, unsupported = TRUE
          )
          module_values$files <- rbind(
            module_values$files,
            fm_build_unsupported_file_table_row(
              file_name = display_name, file_size = f_size,
              file_id = fid, ns = ns, datapath = p
            )
          )
          fm_debug("refresh_file", sprintf(
            "%s desteklenmeyen türde (.%s); sınırlı islemli satır eklendi",
            display_name, dosya_uzantisi
          ))
          next
        }

        finfo <- list(
          name = display_name,
          datapath = p,
          size = f_size,
          mtime = bilgiler$mtime[i],
          type = mime::guess_type(p) %||% tools::file_ext(display_name)
        )

        saved <- process_uploaded_file_callback(finfo)

        module_values <- module_values_provider()

        if (is.null(saved$id) || is.null(module_values$file_contents[[saved$id]])) {
          fm_debug("refresh_file", sprintf("process skipped for %s", display_name))
        }
      }

      module_values <- module_values_provider()

      if (length(previously_attached_names) > 0) {
        for (fid in names(module_values$file_contents)) {
          entry <- module_values$file_contents[[fid]]
          if (is.null(entry) || is.null(entry$name)) next
          if (!entry$name %in% previously_attached_names) next

          module_values$files_in_context[[fid]] <- TRUE
          attach_in_parent(entry)
          session$sendCustomMessage(ns("setAttachState"), list(ids = fid, checked = TRUE))
        }
      }

      fm_debug("refresh_done", sprintf(
        "table rows=%d elapsed_ms=%.0f trigger=%s",
        nrow(module_values$files),
        as.numeric(difftime(Sys.time(), scan_started_at, units = "secs")) * 1000,
        trigger
      ))
    }, error = function(e) {
      if (!refresh_guard$is_latest(request_id)) {
        fm_debug("refresh_error_stale", sprintf(
          "trigger=%s request_id=%s hata verdi ama eski kaldığı için state restore edilmedi: %s",
          trigger,
          request_id,
          conditionMessage(e)
        ))
        return(invisible(NULL))
      }

      module_values <- module_values_provider()

      module_values$files <- previous_state$files
      module_values$file_contents <- previous_state$file_contents
      module_values$files_in_context <- previous_state$files_in_context
      session$userData$current_session_files <- previous_state$session_registry

      fm_debug("refresh_error", conditionMessage(e))
      fm_debug("refresh_restore", "yenileme başarısız; önceki durum geri yüklendi")
      invisible(NULL)
    })
  }
}