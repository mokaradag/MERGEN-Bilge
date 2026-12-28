# Dosya Yolu: R/helpers_image_gallery.R
# Görsel galerisi için yardımcı fonksiyonlar - kullanıcı görsellerini tarama, metadata toplama ve silme işlemleri

#' Kullanıcının tüm görsellerini tara ve metadata topla
#' @param user_id Kullanıcı ID
#' @return data.frame: file_path, chat_id, filename, created_at, file_size, month_key, month_label, description
scan_user_images <- function(user_id) {
  base_dir <- file.path(getwd(), "user_images", as.character(user_id))

  empty_df <- data.frame(
    file_path = character(),
    chat_id = character(),
    filename = character(),
    created_at = as.POSIXct(character()),
    file_size = numeric(),
    month_key = character(),
    month_label = character(),
    description = character(),
    chat_title = character(),
    stringsAsFactors = FALSE
  )

  if (!dir.exists(base_dir)) {
    return(empty_df)
  }

  image_files <- list.files(
    base_dir,
    pattern = "\\.(png|jpg|jpeg|gif|webp)$",
    recursive = TRUE,
    full.names = TRUE,
    ignore.case = TRUE
  )

  if (length(image_files) == 0) {
    return(empty_df)
  }

  month_map <- c(
    "January" = "Ocak", "February" = "Şubat", "March" = "Mart",
    "April" = "Nisan", "May" = "Mayıs", "June" = "Haziran",
    "July" = "Temmuz", "August" = "Ağustos", "September" = "Eylül",
    "October" = "Ekim", "November" = "Kasım", "December" = "Aralık"
  )

  # Veritabanından görsel açıklamalarını ve söyleşi başlıklarını toplu olarak al.
  # Kart render aşamasında her görsel için tekrar DB sorgusu yapılmaz; bu hem
  # Yenile düğmesini hem de galeriden söyleşiye dönüş akışını hızlandırır.
  descriptions_map <- load_image_descriptions_for_user(user_id)
  chat_titles_map <- load_image_chat_titles_for_user(user_id)

  records <- lapply(image_files, function(fp) {
    fi <- file.info(fp)
    if (is.na(fi$mtime) || !isFALSE(fi$isdir)) return(NULL)
    fname <- basename(fp)

    # Dosya yolundan chat_id çıkar: base_dir/chat_id/dosya.png
    relative <- substring(fp, nchar(base_dir) + 2)
    parts <- strsplit(relative, "/", fixed = TRUE)[[1]]
    cid <- if (length(parts) >= 2) parts[1] else NA_character_

    created <- fi$mtime

    mk <- format(created, "%Y-%m")
    eng_month <- format(created, "%B")
    tr_month <- month_map[eng_month]
    if (is.na(tr_month)) tr_month <- eng_month
    ml <- paste0(tr_month, " ", format(created, "%Y"))

    # Açıklamayı dosya adına göre bul
    desc <- descriptions_map[[fname]] %||% ""

    # Söyleşi başlığını toplu yüklenen haritadan bul
    chat_title <- if (!is.na(cid)) {
      chat_titles_map[[as.character(cid)]] %||% ""
    } else ""

    data.frame(
      file_path = fp,
      chat_id = cid,
      filename = fname,
      created_at = created,
      file_size = fi$size,
      month_key = mk,
      month_label = ml,
      description = desc,
      chat_title = chat_title,
      stringsAsFactors = FALSE
    )
  })

  result <- do.call(rbind, records)
  if (is.null(result)) return(empty_df)
  result <- result[order(result$created_at, decreasing = TRUE), , drop = FALSE]
  rownames(result) <- NULL
  eksik <- c(description = isTRUE(attr(descriptions_map, "okuma_hatasi")),
             chat_title = isTRUE(attr(chat_titles_map, "okuma_hatasi")))
  if (any(eksik)) attr(result, "okunamayan_alanlar") <- names(eksik)[eksik]
  return(result)
}


#' Kullanıcının görsel içeren söyleşi başlıklarını toplu yükle
#' @param user_id Kullanıcı ID
#' @return İsimli liste: chat_id -> başlık
load_image_chat_titles_for_user <- function(user_id) {
  result_map <- list()

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))

    query <- "
      SELECT ChatID, ChatTitle
      FROM MB_Chats
      WHERE UserID = ? AND IsDeleted = 0
    "

    rows <- DBI::dbGetQuery(
      conn,
      query,
      params = normalize_db_params(list(user_id))
    )

    if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      rows <- normalize_text_frame_utf8(rows, repair_mojibake = TRUE)
    }

    if (nrow(rows) > 0) {
      for (i in seq_len(nrow(rows))) {
        result_map[[as.character(rows$ChatID[i])]] <- rows$ChatTitle[i] %||% ""
      }
    }
  }, error = function(e) {
    result_map <<- structure(list(), okuma_hatasi = TRUE)
    mergen_db_error_warn("[IMAGE_GALLERY] Söyleşi başlığı okunamadı", e)
  })

  result_map
}

#' Kullanıcının tüm görsel mesajlarından açıklamaları toplu yükle
#' @description TEK veritabanı gidiş-dönüşü ile çalışır: her görsel mesajı için
#'   hemen sonrasındaki AI yanıtı, korelasyonlu alt sorgu (SonrakiYanit) ile
#'   aynı sorguda getirilir. Önceki sürüm her görsel için ayrı bir "sonraki
#'   mesaj" sorgusu (N+1) çalıştırıyor ve galeri taramasını görsel sayısıyla
#'   orantılı yavaşlatıyordu.
#' @param user_id Kullanıcı ID
#' @return İsimli liste: dosya_adı -> açıklama
load_image_descriptions_for_user <- function(user_id) {
  result_map <- list()

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))

    # Görsel mesajı + hemen sonrasındaki AI yanıtı tek sorguda.
    # LIKE kalıbında köşeli parantezi escape et (SQL Server uyumluluğu).
    query <- "
      SELECT m.MessageContent, m.ChatID, m.MessageOrder,
             (SELECT TOP 1 m2.MessageContent
                FROM MB_Messages m2
               WHERE m2.ChatID = m.ChatID
                 AND m2.MessageOrder > m.MessageOrder
                 AND m2.MessageType IN ('ai', 'assistant')
                 AND m2.MessageContent NOT LIKE '\\[GÖRSEL:%' ESCAPE '\\'
               ORDER BY m2.MessageOrder ASC) AS SonrakiYanit
      FROM MB_Messages m
      INNER JOIN MB_Chats c ON m.ChatID = c.ChatID
      WHERE c.UserID = ? AND c.IsDeleted = 0
        AND m.MessageType IN ('ai', 'assistant')
        AND m.MessageContent LIKE '\\[GÖRSEL:%' ESCAPE '\\'
    "

    rows <- DBI::dbGetQuery(
      conn,
      query,
      params = normalize_db_params(list(user_id))
    )

    if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      rows <- normalize_text_frame_utf8(rows, repair_mojibake = TRUE)
    }

    if (nrow(rows) > 0) {
      for (i in seq_len(nrow(rows))) {
        content <- rows$MessageContent[i]

        # Dosya adını çıkar
        m <- regmatches(content, regexec("^\\[GÖRSEL:([^\\]]+)\\]\\s*(.*)", content, perl = TRUE))[[1]]
        if (length(m) >= 3) {
          fname <- basename(m[2])
          inline_desc <- trimws(m[3])

          sonraki_yanit <- if ("SonrakiYanit" %in% names(rows)) rows$SonrakiYanit[i] else NA_character_
          sonraki_yanit <- if (is.null(sonraki_yanit) || is.na(sonraki_yanit)) "" else trimws(as.character(sonraki_yanit))

          # Öncelik: sonraki AI yanıtı > inline açıklama (davranış değişmedi)
          if (nzchar(sonraki_yanit)) {
            result_map[[fname]] <- sonraki_yanit
          } else if (nzchar(inline_desc)) {
            result_map[[fname]] <- inline_desc
          }
        }
      }
    }
  }, error = function(e) {
    result_map <<- structure(list(), okuma_hatasi = TRUE)
    mergen_db_error_warn("[IMAGE_GALLERY] Açıklama okunamadı", e)
  })

  return(result_map)
}

#' Görsel dosyasını base64 thumbnail olarak yükle
#' @param file_path Görsel dosya yolu
#' @return Base64 data URL veya NULL
get_image_thumbnail_base64 <- function(file_path) {
  if (is.null(file_path) || !file.exists(file_path)) return(NULL)

  tryCatch({
    img_data <- base64enc::base64encode(file_path)
    ext <- tolower(tools::file_ext(file_path))
    mime <- switch(ext, jpg = "jpeg", jpeg = "jpeg", gif = "gif", webp = "webp", "png")
    paste0("data:image/", mime, ";base64,", img_data)
  }, error = function(e) {
    NULL
  })
}

#' Tek bir görseli sil ve ilgili mesajı güncelle
#' @param file_path Silinecek görsel dosya yolu
#' @param user_id Kullanıcı ID
#' @param chat_id Sohbet ID
#' @return TRUE/FALSE
delete_single_image <- function(file_path, user_id, chat_id) {
  tryCatch({
    # Yol TEK, NA olmayan bir metin olmalıdır. Çok elemanlı bir değerde
    # `normalizePath()`/`startsWith()` vektör döndürüyor, `if` koşulu uzunluk
    # hatası veriyor ve çevreleyen `tryCatch()` bunu sessizce FALSE'a çeviriyordu
    # (kullanıcı nedeni göremeden "Görsel silinemedi." görüyordu).
    file_path <- as.character(file_path %||% "")
    if (length(file_path) != 1L || is.na(file_path) || !nzchar(file_path)) {
      cat("[IMAGE_GALLERY] Geçersiz dosya yolu; silme reddedildi.\n")
      return(FALSE)
    }

    # Dosya yolunu normalize et (URL encoding ve çift slash sorunlarını düzelt)
    file_path <- normalizePath(file_path, mustWork = FALSE)

    # Silme YALNIZCA çağıran kullanıcının kendi görsel klasörüyle sınırlıdır.
    # İstemciden gelen yol doğrulanmadığında başka kullanıcının (veya keyfi bir
    # sunucu dosyasının) silinmesi mümkündü.
    uid <- suppressWarnings(as.character(user_id %||% "")[1])
    if (is.na(uid) || !nzchar(uid) || uid %in% c("0", "unknown", "NA", "null")) {
      cat("[IMAGE_GALLERY] Geçersiz kullanıcı kimliği; silme reddedildi.\n")
      return(FALSE)
    }

    kullanici_koku <- normalizePath(
      file.path(getwd(), "user_images", uid),
      mustWork = FALSE
    )
    kok_slash <- paste0(sub("/+$", "", gsub("\\\\", "/", kullanici_koku)), "/")
    yol_slash <- gsub("\\\\", "/", file_path)

    # Windows'ta `startsWith()` harf büyüklüğüne DUYARLIDIR; aynı dosyaya ait
    # `C:/...` ve `c:/...` biçimleri eşleşmiyor ve arayüz geçerli bir görsel
    # için "Görsel silinemedi." gösteriyordu (mergen_path_inside_root sözleşmesi).
    if (identical(.Platform$OS.type, "windows")) {
      kok_slash <- tolower(kok_slash)
      yol_slash <- tolower(yol_slash)
    }

    if (!startsWith(yol_slash, kok_slash)) {
      cat("[IMAGE_GALLERY] Kullanıcı klasörü dışındaki yol reddedildi:", file_path, "\n")
      return(FALSE)
    }

    if (!file.exists(file_path)) {
      cat("[IMAGE_GALLERY] Görsel zaten mevcut değil:", file_path, "\n")
      return(TRUE)
    }

    # Dosyayı sil ve sonucu kontrol et
    removed <- file.remove(file_path)
    if (!isTRUE(removed)) {
      cat("[IMAGE_GALLERY] Görsel silinemedi (file.remove FALSE döndü):", file_path, "\n")
      return(FALSE)
    }

    # Silme sonrası doğrulama
    if (file.exists(file_path)) {
      cat("[IMAGE_GALLERY] Dosya hâlâ mevcut, Sys.sleep sonrası tekrar deneniyor:", file_path, "\n")
      Sys.sleep(0.2)

      if (file.exists(file_path)) {
        unlink(file_path, force = TRUE)
      }

      if (file.exists(file_path)) {
        cat("[IMAGE_GALLERY] Dosya silinemedi (ikinci deneme):", file_path, "\n")
        return(FALSE)
      }
    }

    cat("[IMAGE_GALLERY] Görsel silindi:", file_path, "\n")

    # `chat_id` İSTEMCİDEN gelir ve ÇOK ELEMANLI olabilir. Ham değer geçildiğinde
    # `update_message_after_image_deletion()` içindeki `if (is.na(chat_id_int))`
    # koşulu "length = 2" hatası veriyor, bu hata İÇ `tryCatch()` ÖNCESİNDE
    # oluştuğu için dış `tryCatch()` tarafından yakalanıyor, fonksiyon FALSE
    # dönüyordu: dosya SİLİNMİŞ olmasına rağmen veritabanı güncellemesi ve klasör
    # temizliği atlanıyor, kullanıcı "Görsel silinemedi." bildirimi görüyordu.
    # Bu yüzden skaler `cid` çağrıdan ÖNCE üretilir.
    cid <- as.character(chat_id %||% "")[1]

    # Veritabanındaki ilgili mesajı güncelle
    update_message_after_image_deletion(file_path, cid)

    # Boş kalan klasörü temizle.
    # `chat_id` yol bileşeni olarak da kullanılıyordu: `chat_id = "../../hedef"`
    # ile `unlink(recursive = TRUE)` kullanıcı görsel kökü DIŞINDAKİ boş bir
    # dizini silebiliyordu (`file_path` doğrulaması bu yolu kapsamıyor). Kimlik
    # yalnızca rakamlardan oluşmalı, yol DOĞRULANMIŞ `uid` ile kurulmalı ve
    # kanonik hâli kullanıcı kökü altında kalmalıdır.
    if (!is.na(cid) && nzchar(cid) && grepl("^[0-9]+$", cid)) {
      chat_dir <- normalizePath(
        file.path(getwd(), "user_images", uid, cid),
        mustWork = FALSE
      )
      chat_slash <- gsub("\\\\", "/", chat_dir)
      if (identical(.Platform$OS.type, "windows")) chat_slash <- tolower(chat_slash)
      if (!startsWith(chat_slash, kok_slash)) {
        cat("[IMAGE_GALLERY] Kullanıcı kökü dışındaki klasör reddedildi:", chat_dir, "\n")
        return(TRUE)
      }
    } else {
      cat("[IMAGE_GALLERY] Geçersiz sohbet kimliği; klasör temizliği atlandı.\n")
      return(TRUE)
    }
    if (dir.exists(chat_dir)) {
      # GİZLİ dosyalar da sayılır: `list.files()` varsayılanı nokta ile başlayan
      # girdileri atlıyor ve içinde dosya bulunan dizin "boş" sayılabiliyordu.
      remaining <- list.files(chat_dir, all.files = TRUE, no.. = TRUE, recursive = FALSE)
      if (length(remaining) == 0) {
        unlink(chat_dir, recursive = TRUE)
        cat("[IMAGE_GALLERY] Boş klasör silindi:", chat_dir, "\n")
      }
    }

    return(TRUE)
  }, error = function(e) {
    cat("[IMAGE_GALLERY] Görsel silme hatası:", e$message, "\n")
    return(FALSE)
  })
}

#' Kullanıcının tüm görsellerini sil
#' @param user_id Kullanıcı ID
#' @return Silinen görsel sayısı
delete_all_user_images <- function(user_id, pending_chats = character(), onayli_yollar = NULL) {
  images <- if (!is.null(onayli_yollar) && !length(onayli_yollar)) data.frame() else scan_user_images(user_id)
  if (!is.null(onayli_yollar) && nrow(images)) {
    images <- images[images$file_path %in% onayli_yollar, , drop = FALSE]
  }
  if (nrow(images) == 0 && !length(pending_chats)) return(0L)

  deleted_count <- 0L
  unique_chats <- union(as.character(images$chat_id[!is.na(images$chat_id)]), pending_chats)
  incomplete <- character()

  for (i in seq_len(nrow(images))) {
    row <- images[i, ]

    tryCatch({
      if (file.exists(row$file_path)) {
        removed <- file.remove(row$file_path)
        if (isTRUE(removed)) {
          deleted_count <- deleted_count + 1L
        }
      }
    }, error = function(e) {
      cat("[IMAGE_GALLERY] Toplu silme hatası:", e$message, "\n")
    })
  }

  # Silinen görsellerin mesajlarını güncelle; yalnızca gerçekten değişenler izlenir
  guncellenen_soylesiler <- character(0)
  for (cid in unique_chats) {
    result <- update_messages_after_bulk_deletion(cid, user_id)
    if (isTRUE(attr(result, "incomplete"))) incomplete <- c(incomplete, cid)
    if (isTRUE(as.logical(result))) {
      guncellenen_soylesiler <- c(guncellenen_soylesiler, as.character(cid))
    }
  }

  # Boş klasörleri temizle
  user_dir <- file.path(getwd(), "user_images", as.character(user_id))
  if (nrow(images) > 0 && dir.exists(user_dir)) {
    chat_dirs <- list.dirs(user_dir, recursive = FALSE, full.names = TRUE)

    for (cd in chat_dirs) {
      remaining <- list.files(cd, recursive = FALSE, all.files = TRUE, no.. = TRUE)
      if (length(remaining) == 0) {
        unlink(cd, recursive = TRUE)
      }
    }

    remaining_dirs <- list.dirs(user_dir, recursive = FALSE)
    if (length(remaining_dirs) == 0) {
      remaining_files <- list.files(user_dir, recursive = FALSE, all.files = TRUE, no.. = TRUE)
      if (length(remaining_files) == 0) {
        unlink(user_dir, recursive = TRUE)
      }
    }
  }

  cat(sprintf("[IMAGE_GALLERY] Toplam %d görsel silindi (kullanıcı: %s)\n", deleted_count, user_id))
  # Mesajı yerinde güncellenen söyleşiler çağırana bildirilir: Söyleşi Geçmişi
  # önbelleğinden yalnızca bunlar düşürülür (sayı sözleşmesi değişmez).
  attr(deleted_count, "chat_ids") <- guncellenen_soylesiler
  attr(deleted_count, "incomplete") <- incomplete
  return(deleted_count)
}

#' Görsel silindikten sonra ilgili mesajı güncelle
#' @param image_path Silinen görselin dosya yolu
#' @param chat_id Sohbet ID
update_message_after_image_deletion <- function(image_path, chat_id) {
  # SKALERLEŞTİRME önce yapılır: `chat_id` istemciden çok elemanlı gelebiliyor ve
  # `is.na(chat_id) || ...` ile `if (is.na(chat_id_int))` koşulları "length = 2"
  # hatası fırlatıyordu. Hata aşağıdaki `tryCatch()` ÖNCESİNDE oluştuğu için
  # çağıranın silme akışı yarıda kalıyordu.
  cid <- as.character(chat_id %||% "")[1]
  if (is.na(cid) || !nzchar(cid)) return(invisible(NULL))

  # chat_id'yi integer'a çevir (DB için)
  chat_id_int <- suppressWarnings(as.integer(cid))
  if (is.na(chat_id_int)) return(invisible(NULL))

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))

    filename <- basename(image_path)

    query <- "SELECT MessageID, MessageContent FROM MB_Messages WHERE ChatID = ? AND MessageType IN ('ai', 'assistant') AND MessageContent LIKE ?"
    search_pattern <- paste0("%", filename, "%")

    rows <- DBI::dbGetQuery(
      conn,
      query,
      params = normalize_db_params(list(chat_id_int, search_pattern))
    )

    if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      rows <- normalize_text_frame_utf8(rows, repair_mojibake = TRUE)
    }

    if (nrow(rows) > 0) {
      for (j in seq_len(nrow(rows))) {
        old_content <- rows$MessageContent[j]
        new_content <- gsub(
          "^\\[GÖRSEL:[^\\]]*\\]",
          "[İlgili görsel kullanıcı tarafından silinmiştir]",
          old_content,
          perl = TRUE
        )

        if (new_content != old_content) {
          if (exists("normalize_db_visible_value", mode = "function", inherits = TRUE)) {
            new_content <- normalize_db_visible_value(new_content)
          } else if (exists("normalize_text_utf8", mode = "function", inherits = TRUE)) {
            new_content <- normalize_text_utf8(new_content, repair_mojibake = TRUE)
          } else {
            new_content <- enc2utf8(new_content)
          }

          update_q <- "UPDATE MB_Messages SET MessageContent = ? WHERE MessageID = ?"

          DBI::dbExecute(
            conn,
            update_q,
            params = normalize_db_params(
              list(new_content, rows$MessageID[j])
            )
          )

          cat(sprintf("[IMAGE_GALLERY] Mesaj güncellendi (MessageID: %s)\n", rows$MessageID[j]))
        }
      }
    }
  }, error = function(e) {
    cat("[IMAGE_GALLERY] Mesaj güncelleme hatası:", e$message, "\n")
  })

  invisible(NULL)
}

#' Toplu silme sonrası sohbetteki tüm görsel mesajlarını güncelle
#' @param chat_id Sohbet ID
update_messages_after_bulk_deletion <- function(chat_id, user_id) {
  if (is.null(chat_id) || length(chat_id) != 1L || is.na(chat_id)) return(invisible(NULL))

  chat_id_int <- suppressWarnings(as.integer(chat_id))
  if (is.na(chat_id_int)) return(invisible(NULL))

  degisti <- FALSE
  incomplete <- FALSE

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))

    # `[` SQL Server LIKE kalıbında karakter kümesi açar; meta veri sorgusuyla
    # aynı biçimde kaçırılır (kaçırılmazsa hiçbir görsel mesajı eşleşmez).
    query <- "SELECT MessageID, MessageContent FROM MB_Messages WHERE ChatID = ? AND EXISTS (SELECT 1 FROM MB_Chats c WHERE c.ChatID = MB_Messages.ChatID AND c.UserID = ? AND c.IsDeleted = 0) AND MessageType IN ('ai', 'assistant') AND MessageContent LIKE '\\[GÖRSEL:%' ESCAPE '\\'"

    rows <- DBI::dbGetQuery(
      conn,
      query,
      params = normalize_db_params(list(chat_id_int, user_id))
    )

    if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      rows <- normalize_text_frame_utf8(rows, repair_mojibake = TRUE)
    }

    if (nrow(rows) > 0) {
      for (j in seq_len(nrow(rows))) {
        old_content <- rows$MessageContent[j]
        image_match <- regmatches(
          old_content,
          regexec("\\[GÖRSEL:([^\\]]+)\\]", old_content, perl = TRUE)
        )[[1]]

        if (length(image_match) >= 2) {
          img_path <- image_match[2]

          # Görselin hâlâ var olup olmadığını kontrol et
          resolved <- db_message_resolve_image_path(img_path, user_id)

          # Dosya artık yoksa mesajı güncelle
          if (is.null(resolved)) {
            new_content <- gsub(
              "^\\[GÖRSEL:[^\\]]*\\]",
              "[İlgili görsel kullanıcı tarafından silinmiştir]",
              old_content,
              perl = TRUE
            )

            if (new_content != old_content) {
              if (exists("normalize_db_visible_value", mode = "function", inherits = TRUE)) {
                new_content <- normalize_db_visible_value(new_content)
              } else if (exists("normalize_text_utf8", mode = "function", inherits = TRUE)) {
                new_content <- normalize_text_utf8(new_content, repair_mojibake = TRUE)
              } else {
                new_content <- enc2utf8(new_content)
              }

              update_q <- "UPDATE MB_Messages SET MessageContent = ? WHERE MessageID = ?"

              etkilenen <- DBI::dbExecute(
                conn,
                update_q,
                params = normalize_db_params(
                  list(new_content, rows$MessageID[j])
                )
              )
              # Yalnızca satır gerçekten güncellendiyse değişim sayılır; önceki
              # başarı sonraki sıfır satırlı/başarısız güncellemeyle silinmez.
              if (isTRUE(suppressWarnings(as.numeric(etkilenen)[1]) > 0)) degisti <- TRUE
            }
          }
        }
      }
    }
  }, error = function(e) {
    incomplete <<- TRUE
    cat("[IMAGE_GALLERY] Toplu mesaj güncelleme hatası:",
        if (exists("mergen_db_error_log_summary", mode = "function", inherits = TRUE))
          mergen_db_error_log_summary(e) else class(e)[1], "\n")
  })

  if (incomplete) attr(degisti, "incomplete") <- TRUE
  invisible(degisti)
}

#' Görsel dosya yolundan sohbet başlığını bul
#' @param chat_id Sohbet ID
#' @param user_id Kullanıcı ID
#' @return Sohbet başlığı veya NULL
get_chat_title_for_image <- function(chat_id, user_id) {
  if (is.na(chat_id) || is.null(chat_id)) return(NULL)

  chat_id_int <- suppressWarnings(as.integer(chat_id))
  if (is.na(chat_id_int)) return(NULL)

  tryCatch({
    conn_info <- get_connection()
    conn <- conn_info$conn
    on.exit(release_connection(conn_info))

    query <- "SELECT ChatTitle FROM MB_Chats WHERE ChatID = ? AND UserID = ? AND IsDeleted = 0"

    result <- DBI::dbGetQuery(
      conn,
      query,
      params = normalize_db_params(list(chat_id_int, user_id))
    )

    if (exists("normalize_text_frame_utf8", mode = "function", inherits = TRUE)) {
      result <- normalize_text_frame_utf8(result, repair_mojibake = TRUE)
    }

    if (nrow(result) > 0) result$ChatTitle[1] else NULL
  }, error = function(e) {
    NULL
  })
}