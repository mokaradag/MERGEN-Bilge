# ============================================================================== 
# Dosya Yolu: R/utils_text_encoding.R
# Açıklama: Kullanıcıya görünen metinler, süreç çıktıları, JSON/DB sınırı ve
#           loglama için ortak UTF-8 normalizasyon yardımcıları.
# ==============================================================================

.text_encoding_win1252_reverse <- local({
  special <- c(
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178
  )
  stats::setNames(0x80:0x9F, as.character(special))
})

.text_encoding_latin_mojibake_leads <- c(
  0x00C2L, 0x00C3L, 0x00C4L, 0x00C5L
)

unicode_to_win1252_byte <- function(codepoint) {
  if (is.na(codepoint)) return(-1L)
  if (codepoint < 0x80L) return(as.integer(codepoint))
  if (codepoint >= 0xA0L && codepoint <= 0xFFL) return(as.integer(codepoint))

  key <- as.character(as.integer(codepoint))

  if (!key %in% names(.text_encoding_win1252_reverse)) {
    return(-1L)
  }

  mapped <- unname(.text_encoding_win1252_reverse[key])
  if (length(mapped) == 1L && !is.na(mapped)) {
    return(as.integer(mapped))
  }

  -1L
}

unicode_to_latin1_byte <- function(codepoint) {
  if (is.na(codepoint) || codepoint < 0L || codepoint > 0xFFL) {
    return(-1L)
  }

  as.integer(codepoint)
}

.should_decode_mojibake_candidate <- function(original_codepoints, decoded) {
  if (!length(original_codepoints) || is.na(decoded) || !nzchar(decoded)) {
    return(FALSE)
  }

  decoded_codepoints <- tryCatch(
    utf8ToInt(decoded),
    error = function(e) integer(0)
  )
  if (length(decoded_codepoints) != 1L) {
    return(FALSE)
  }

  original_lead <- as.integer(original_codepoints[[1]])
  decoded_codepoint <- as.integer(decoded_codepoints[[1]])

  strong_latin_evidence <- original_lead %in% .text_encoding_latin_mojibake_leads
  non_latin_or_symbol_target <- decoded_codepoint > 0x02AFL

  isTRUE(strong_latin_evidence || non_latin_or_symbol_target)
}

.decode_mojibake_sequences_once <- function(text, byte_mapper) {
  if (!is.character(text) || length(text) != 1L || is.na(text) || !nzchar(text)) {
    return(text)
  }

  codepoints <- tryCatch(
    utf8ToInt(text),
    error = function(e) integer(0)
  )
  if (!length(codepoints)) {
    return(text)
  }

  # Ucuz ön denetim: mojibake öncü baytı (0xC2-0xF4) yalnızca U+00C2-U+00F4
  # (Â..ô) karakterlerinden gelir; metinde hiç yoksa döngüye girilmez.
  ondeki <- codepoints >= 0xC2L & codepoints <= 0xF4L
  if (!any(ondeki)) {
    return(text)
  }
  # Çözülecek her dizi, öncü karakterin HEMEN ardından devam baytına (0x80-0xBF)
  # eşlenen bir karakter gerektirir. Bu yalnızca aday konumlarda aynı eşleyiciyle
  # denetlenir; olağan Türkçe metin ("Çalışma", "Öğretmen", "üçüncü") devam
  # baytı üretmediği için karakter karakter döngüye girmeden aynen döner.
  n <- length(codepoints)
  aday <- if (n < 2L) integer(0) else which(ondeki[-n] & codepoints[-1L] >= 0x80L) + 1L
  if (!length(aday)) {
    return(text)
  }
  devam <- vapply(codepoints[aday], byte_mapper, integer(1), USE.NAMES = FALSE)
  if (!any(devam >= 0x80L & devam <= 0xBFL, na.rm = TRUE)) {
    return(text)
  }

  bytes <- vapply(codepoints, byte_mapper, integer(1), USE.NAMES = FALSE)
  output <- character(length(codepoints))
  output_count <- 0L
  changed <- FALSE
  index <- 1L

  while (index <= length(codepoints)) {
    lead <- bytes[[index]]
    width <- if (lead >= 0xC2L && lead <= 0xDFL) {
      2L
    } else if (lead >= 0xE0L && lead <= 0xEFL) {
      3L
    } else if (lead >= 0xF0L && lead <= 0xF4L) {
      4L
    } else {
      0L
    }

    end_index <- index + width - 1L
    if (width > 0L && end_index <= length(bytes)) {
      candidate_bytes <- bytes[index:end_index]
      continuations <- candidate_bytes[-1L]
      valid_continuations <- all(
        continuations >= 0x80L & continuations <= 0xBFL
      )

      if (isTRUE(valid_continuations)) {
        decoded <- tryCatch(
          iconv(
            list(as.raw(candidate_bytes)),
            from = "UTF-8",
            to = "UTF-8",
            sub = NA_character_
          )[[1]],
          error = function(e) NA_character_
        )
        original_codepoints <- codepoints[index:end_index]
        original <- intToUtf8(original_codepoints)
        should_decode <- .should_decode_mojibake_candidate(
          original_codepoints,
          decoded
        )

        if (!is.na(decoded) &&
            nzchar(decoded) &&
            !identical(decoded, original) &&
            isTRUE(should_decode)) {
          output_count <- output_count + 1L
          output[[output_count]] <- enc2utf8(decoded)
          changed <- TRUE
          index <- end_index + 1L
          next
        }
      }
    }

    output_count <- output_count + 1L
    output[[output_count]] <- intToUtf8(codepoints[[index]])
    index <- index + 1L
  }

  if (!isTRUE(changed)) {
    return(text)
  }

  enc2utf8(paste0(output[seq_len(output_count)], collapse = ""))
}

decode_win1252_mojibake_once <- function(text) {
  .decode_mojibake_sequences_once(text, unicode_to_win1252_byte)
}

decode_latin1_mojibake_once <- function(text) {
  .decode_mojibake_sequences_once(text, unicode_to_latin1_byte)
}

text_has_mojibake <- function(x) {
  if (is.null(x) || !is.character(x) || !length(x)) {
    return(rep(FALSE, length(x)))
  }

  vapply(x, function(value) {
    if (is.na(value) || !nzchar(value)) {
      return(FALSE)
    }

    utf8_value <- tryCatch(enc2utf8(value), error = function(e) value)
    !identical(decode_win1252_mojibake_once(utf8_value), utf8_value) ||
      !identical(decode_latin1_mojibake_once(utf8_value), utf8_value)
  }, logical(1), USE.NAMES = FALSE)
}

repair_text_mojibake <- function(x, max_passes = 2L) {
  if (is.null(x) || !is.character(x)) return(x)
  if (!length(x)) return(x)

  max_passes <- suppressWarnings(as.integer(max_passes))
  if (is.na(max_passes) || max_passes < 1L) {
    max_passes <- 1L
  }

  vapply(x, function(value) {
    if (is.na(value)) return(NA_character_)

    current <- tryCatch(enc2utf8(value), error = function(e) value)

    for (i in seq_len(max_passes)) {
      next_value <- decode_win1252_mojibake_once(current)
      next_value <- decode_latin1_mojibake_once(next_value)
      if (identical(next_value, current)) {
        break
      }
      current <- next_value
    }

    enc2utf8(current)
  }, character(1), USE.NAMES = FALSE)
}

strip_ansi_sequences <- function(x) {
  if (is.null(x) || !is.character(x)) return(x)
  if (!length(x)) return(x)

  out <- x

  # CSI renk/biçim dizilerini temizle: ESC [ ... final-byte
  out <- gsub("\033\\[[0-9;?]*[ -/]*[@-~]", "", out, perl = TRUE)

  # OSC başlık/link dizisini temizle: ESC ] ... BEL veya ESC \
  out <- gsub("\033\\][^\007]*(\007|\033\\\\)", "", out, perl = TRUE)

  out
}

normalize_text_utf8 <- function(x,
                                repair_mojibake = FALSE,
                                strip_ansi = FALSE) {
  if (is.null(x) || !is.character(x)) return(x)
  if (!length(x)) return(x)

  original_na <- is.na(x)
  out <- as.character(x)

  out <- vapply(out, function(value) {
    if (is.na(value)) return(NA_character_)

    converted <- tryCatch({
      valid_utf8 <- iconv(value, from = "UTF-8", to = "UTF-8", sub = NA_character_)
      if (!is.na(valid_utf8)) {
        Encoding(value) <- "UTF-8"
        value
      } else {
        enc2utf8(value)
      }
    }, error = function(e) {
      tryCatch(enc2utf8(value), error = function(e2) value)
    })

    converted <- enc2utf8(converted)

    if (isTRUE(repair_mojibake)) {
      converted <- repair_text_mojibake(converted)
    }

    if (isTRUE(strip_ansi)) {
      converted <- strip_ansi_sequences(converted)
    }

    converted
  }, character(1), USE.NAMES = FALSE)

  out[original_na] <- NA_character_
  out
}

mark_text_utf8 <- function(x) {
  if (is.null(x) || !is.character(x)) return(x)
  if (!length(x)) return(x)

  out <- x
  Encoding(out[!is.na(out)]) <- "UTF-8"
  out
}

normalize_text_frame_utf8 <- function(df,
                                      repair_mojibake = FALSE,
                                      strip_ansi = FALSE) {
  if (!is.data.frame(df)) return(df)

  for (nm in names(df)) {
    if (is.character(df[[nm]])) {
      df[[nm]] <- normalize_text_utf8(
        df[[nm]],
        repair_mojibake = repair_mojibake,
        strip_ansi = strip_ansi
      )
    } else if (is.factor(df[[nm]])) {
      levels(df[[nm]]) <- normalize_text_utf8(
        levels(df[[nm]]),
        repair_mojibake = repair_mojibake,
        strip_ansi = strip_ansi
      )
    } else if (is.list(df[[nm]])) {
      df[[nm]] <- normalize_text_tree_utf8(
        df[[nm]],
        repair_mojibake = repair_mojibake,
        strip_ansi = strip_ansi
      )
    }
  }

  df
}

normalize_text_tree_utf8 <- function(x,
                                     repair_mojibake = FALSE,
                                     strip_ansi = FALSE) {
  if (is.character(x)) {
    return(normalize_text_utf8(
      x,
      repair_mojibake = repair_mojibake,
      strip_ansi = strip_ansi
    ))
  }

  if (is.factor(x)) {
    levels(x) <- normalize_text_utf8(
      levels(x),
      repair_mojibake = repair_mojibake,
      strip_ansi = strip_ansi
    )
    return(x)
  }

  if (is.data.frame(x)) {
    return(normalize_text_frame_utf8(
      x,
      repair_mojibake = repair_mojibake,
      strip_ansi = strip_ansi
    ))
  }

  if (is.list(x)) {
    return(lapply(
      x,
      normalize_text_tree_utf8,
      repair_mojibake = repair_mojibake,
      strip_ansi = strip_ansi
    ))
  }

  x
}

# İşaretsiz metnin yerel olduğu katı serileştirme sınırları içindir.
# ASCII zaten geçerlidir. İkili veya geçersiz verinin yerine karakter koyma.
.strict_text_utf8 <- function(x) {
  if (all(stringi::stri_enc_isascii(x), na.rm = TRUE)) return(x)
  if (any(base::Encoding(x) == "bytes")) {
    stop(errorCondition("Metin ikili veri içeriyor.", class = "mergen_encoding_error"))
  }
  out <- iconv(x, from = "", to = "UTF-8", sub = NA_character_)
  if (any(is.na(out) & !is.na(x)) || !all(validUTF8(out))) {
    stop(errorCondition("Metin UTF-8'e dönüştürülemedi.", class = "mergen_encoding_error"))
  }
  out
}

# Sınıflı metin, veri çerçevesi, boyutlar ve NULL alanları koru.
# Özniteliksiz sayılara ve yalın listelere gereksiz işlem uygulama.
strict_text_tree_utf8 <- function(x) {
  attrs <- attributes(x)
  if (is.null(attrs)) {
    if (is.list(x)) return(lapply(x, strict_text_tree_utf8))
    if (is.character(x)) return(.strict_text_utf8(x))
    return(x)
  }
  if (is.character(x)) {
    x <- .strict_text_utf8(x)
  } else if (is.list(x)) {
    x <- lapply(unclass(x), strict_text_tree_utf8)
  }
  if (!is.null(attrs[["names"]])) attrs$names <- .strict_text_utf8(attrs$names)
  if (!is.null(attrs[["levels"]])) attrs$levels <- .strict_text_utf8(attrs$levels)
  attributes(x) <- attrs
  x
}

mark_text_tree_utf8 <- function(x) {
  if (is.character(x)) {
    return(mark_text_utf8(x))
  }

  if (is.factor(x)) {
    levels(x) <- mark_text_utf8(levels(x))
    return(x)
  }

  if (is.data.frame(x)) {
    for (nm in names(x)) {
      if (is.character(x[[nm]])) {
        x[[nm]] <- mark_text_utf8(x[[nm]])
      } else if (is.factor(x[[nm]])) {
        levels(x[[nm]]) <- mark_text_utf8(levels(x[[nm]]))
      } else if (is.list(x[[nm]])) {
        x[[nm]] <- mark_text_tree_utf8(x[[nm]])
      }
    }
    return(x)
  }

  if (is.list(x)) {
    return(lapply(x, mark_text_tree_utf8))
  }

  x
}

normalize_text_for_log <- function(x) {
  normalize_text_utf8(
    x,
    repair_mojibake = TRUE,
    strip_ansi = TRUE
  )
}

# Ham baytların SONUNDAKİ eksik (yarım) UTF-8 dizisinin bayt uzunluğunu döner.
# 0 => kuyruk eksik değildir (geçersiz bayt da 0 döner; kör kırpılmamalıdır).
.mergen_utf8_eksik_kuyruk <- function(ham) {
  n <- length(ham)
  if (n == 0L) return(0L)
  for (geri in 0:min(3L, n - 1L)) {
    b <- as.integer(ham[n - geri])
    if (bitwAnd(b, 0xC0L) == 0x80L) next          # devam baytı: daha geriye bak
    beklenen <- if (bitwAnd(b, 0x80L) == 0x00L) {
      1L
    } else if (bitwAnd(b, 0xE0L) == 0xC0L) {
      2L
    } else if (bitwAnd(b, 0xF0L) == 0xE0L) {
      3L
    } else if (bitwAnd(b, 0xF8L) == 0xF0L) {
      4L
    } else {
      return(0L)                                  # geçersiz baş bayt
    }
    mevcut <- geri + 1L
    return(if (mevcut < beklenen) as.integer(mevcut) else 0L)
  }
  0L
}

read_text_lines_utf8 <- function(path,
                                 encodings = c("UTF-8", "WINDOWS-1254", "CP1254", "latin1"),
                                 repair_mojibake = FALSE,
                                 max_bytes = NULL) {
  if (!file.exists(path)) {
    return(character(0))
  }

  raw_size <- suppressWarnings(file.info(path)$size[1])
  if (is.na(raw_size) || raw_size <= 0) {
    return(character(0))
  }

  read_size <- raw_size
  if (!is.null(max_bytes)) {
    read_size <- min(raw_size, suppressWarnings(as.numeric(max_bytes)))
  }

  con <- file(path, open = "rb")
  on.exit(close(con), add = TRUE)

  raw_content <- readBin(con, what = "raw", n = read_size)
  kesildi <- !is.null(max_bytes) && read_size < raw_size

  # Faz sırası: (0) TERCİH EDİLEN kodlama kırpmasız, (0b) tercih edilen kodlama
  # yalnızca GERÇEKTEN eksik çok baytlı kuyruk kırpılarak, (1) kalan kodlamalar
  # kırpmasız, (2) kesilmiş okumada tüm kodlamalar kör kırpmayla, (3) son çare
  # ilk adayla kayıplı dönüşüm.
  #
  # Faz 0b olmadan, UTF-8 dosyası son çok baytlı karakterin ORTASINDAN
  # kesildiğinde UTF-8 başarısız oluyor ve akış hemen WINDOWS-1254/latin1'e
  # düşüyordu; bu tek baytlı kodlamalar genelde başarılı olduğu için SAKLANAN
  # ÖNEKİN TAMAMI yanlış çözülüyordu. Kör kırpma faz 2'de kalır: kesik bir
  # CP1254 dosyasının son GEÇERLİ baytı (ör. 0xFE = ş) düşürülüp metin UTF-8
  # sayılmamalıdır (0xFE geçerli bir UTF-8 baş baytı değildir, bu yüzden faz 0b
  # onu kırpmaz).
  n_enc <- length(encodings)
  kirpma_var <- kesildi && n_enc > 0L
  eksik_kuyruk <- if (kirpma_var) .mergen_utf8_eksik_kuyruk(raw_content) else 0L
  faz0b <- kirpma_var && eksik_kuyruk > 0L &&
    identical(toupper(encodings[1]), "UTF-8")

  adaylar <- c(
    encodings[1],
    if (faz0b) encodings[1] else NULL,
    if (n_enc > 1L) encodings[-1] else NULL,
    if (kirpma_var) encodings else NULL,
    if (kirpma_var) encodings[1] else NULL
  )
  kirp <- c(
    FALSE,
    if (faz0b) TRUE else NULL,
    if (n_enc > 1L) rep(FALSE, n_enc - 1L) else NULL,
    if (kirpma_var) rep(TRUE, n_enc) else NULL,
    if (kirpma_var) FALSE else NULL
  )
  kayipli <- c(
    FALSE,
    if (faz0b) FALSE else NULL,
    if (n_enc > 1L) rep(FALSE, n_enc - 1L) else NULL,
    if (kirpma_var) rep(FALSE, n_enc) else NULL,
    if (kirpma_var) TRUE else NULL
  )
  # Faz 0b YALNIZCA doğrulanmış eksik kuyruğu düşürür; kör kırpmaya dönüşmez.
  tam_kirpma <- c(
    FALSE,
    if (faz0b) FALSE else NULL,
    if (n_enc > 1L) rep(FALSE, n_enc - 1L) else NULL,
    if (kirpma_var) rep(TRUE, n_enc) else NULL,
    if (kirpma_var) FALSE else NULL
  )
  secilen <- NA_character_

  for (i in seq_along(adaylar)) {
    encoding_name <- adaylar[i]
    sub_degeri <- if (isTRUE(kayipli[i])) "" else NA_character_

    txt <- try(
      iconv(list(raw_content), from = encoding_name, to = "UTF-8", sub = sub_degeri)[[1]],
      silent = TRUE
    )
    if (inherits(txt, "try-error")) txt <- NA_character_

    if (is.na(txt) && isTRUE(kirp[i]) && !isTRUE(tam_kirpma[i])) {
      # Faz 0b: yalnızca doğrulanmış eksik UTF-8 kuyruğu düşürülür.
      kirpik <- try(
        iconv(
          list(raw_content[seq_len(length(raw_content) - eksik_kuyruk)]),
          from = encoding_name, to = "UTF-8", sub = NA_character_
        )[[1]],
        silent = TRUE
      )
      txt <- if (inherits(kirpik, "try-error")) NA_character_ else kirpik
    } else if (is.na(txt) && isTRUE(kirp[i])) {
      for (k in seq_len(min(3L, length(raw_content) - 1L))) {
        kirpik <- try(
          iconv(
            list(raw_content[seq_len(length(raw_content) - k)]),
            from = encoding_name, to = "UTF-8", sub = NA_character_
          )[[1]],
          silent = TRUE
        )
        if (inherits(kirpik, "try-error")) kirpik <- NA_character_
        txt <- kirpik
        if (!is.na(txt)) break
      }
    }

    if (!is.na(txt) && nzchar(txt)) {
      secilen <- txt
      break
    }
  }

  if (is.na(secilen)) {
    return(character(0))
  }

  bom <- intToUtf8(0xFEFF)
  if (startsWith(secilen, bom)) {
    secilen <- substring(secilen, 2L)
  }

  secilen <- normalize_text_utf8(secilen, repair_mojibake = repair_mojibake)
  lines <- strsplit(secilen, "\\r\\n|\\n|\\r", perl = TRUE)[[1]]
  normalize_text_utf8(lines, repair_mojibake = repair_mojibake)
}
