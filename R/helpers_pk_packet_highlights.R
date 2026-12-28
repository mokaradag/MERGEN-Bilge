# ==============================================================================
# Dosya Yolu: R/helpers_pk_packet_highlights.R
# Açıklama: Analiz paketinin SORUYA göre odaklanan bölümü: filtre adımındaki
#           modelin bildirdiği sütunlar (bkz. helpers_pk_filter_focus.R), öne
#           çıkan kayıtlar ve küratörlü gruplama beyanı olmayan sorgular için
#           çıkarılmış grup kırılımı.
#
# NEDEN: Paket yalnızca sütun dağılımlarını (medyan, yüzdelik) taşıdığında model
# hiçbir projeyi, aktiviteyi ya da kişiyi sayısıyla anamaz; her soruya aynı
# genel istatistik metni çıkar. Öne çıkan kayıtların her sayısı ve tarihi kendi
# yuvasını taşıdığı için cevap somut kayıtlarla verilebilir.
#
# SÖZLEŞME:
#   * Soru metni burada okunmaz; sütun seçimi modelin doğrulanmış bildirimidir,
#     bildirim yoksa ölçüde toplanabilirlik, diğerlerinde sorgunun sütun sırasıdır.
#   * Kayıtlar yetki ve filtre SONRASI çerçeveden gelir, hesaplama içermez.
#   * Toplanabilirliği doğrulanmamış ölçünün toplamı burada da ÜRETİLMEZ.
#   * Veri metinleri `.pk_render_safe_text()` sınırından geçer.
#
# Dosya SAFTIR: Shiny/DB/LLM/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

.PK_HIGHLIGHT_TOP <- 5L         # sorulan uçtan gösterilen kayıt
.PK_HIGHLIGHT_BOTTOM <- 3L      # karşı uçtan gösterilen kayıt
.PK_HIGHLIGHT_TIES <- 10L       # sorulan uçta eşit kayıtların tamamının gösterildiği sınır
.PK_HIGHLIGHT_FULL_SET <- 8L    # bu kadar satıra kadar sonucun tamamı gösterilir
.PK_HIGHLIGHT_LABELS <- 4L
.PK_HIGHLIGHT_MEASURES <- 3L
.PK_HIGHLIGHT_DATES <- 2L
.PK_FOCUS_GROUP_MAX <- 30L      # çıkarılmış kırılımın en çok farklı değeri

# Anlatılabilir ölçü mü? Bayrak (0/1) ve sabit sütunlar kayıt ayırt etmez.
.pk_focus_measure_usable <- function(values, full_set) {
  if (!is.numeric(values) || .pk_precision_loss(values)) return(FALSE)
  sonlu <- .pk_finite_split(values)$finite
  if (!length(sonlu)) return(FALSE)
  if (full_set) return(TRUE)
  length(unique(sonlu)) > 1L && !all(sonlu %in% c(0, 1))
}

#' Öne alınacak sütunlar
#'
#' @param request `pk_filter_focus()` çıktısı; boş liste "bildirim yok" demektir.
#' @return `measures`, `labels`, `dates` (öncelik sırasında), `group_by`, `order`.
pk_packet_focus <- function(request, data, meta, roles, measures) {
  istenen <- as.character(request$columns %||% character(0))
  tam_kume <- nrow(data) <= .PK_HIGHLIGHT_FULL_SET
  # Bildirimdeki sıra korunur; bildirimde bu türden sütun yoksa adaylar kalır.
  sec <- function(adaylar, en_cok) {
    bildirilen <- intersect(istenen, adaylar)
    utils::head(if (length(bildirilen)) bildirilen else adaylar, en_cok)
  }

  olculer <- Filter(function(s) .pk_focus_measure_usable(data[[s]], tam_kume), measures)
  if (length(olculer)) {
    toplanabilir <- vapply(olculer, function(s) {
      .pk_packet_column_spec(meta, s)$additive
    }, logical(1))
    olculer <- olculer[order(!toplanabilir)]
  }

  farkli <- function(s) length(unique(stats::na.omit(as.character(data[[s]]))))
  etiketler <- c(roles$dimension, setdiff(roles$id, roles$inferred_identifiers))
  sayim <- vapply(etiketler, farkli, integer(1))
  gruplanabilir <- etiketler[sayim >= 2L & sayim <= .PK_FOCUS_GROUP_MAX & sayim < nrow(data)]
  etiketler <- etiketler[sayim > (if (tam_kume) 0L else 1L)]
  secilen <- sec(etiketler, .PK_HIGHLIGHT_LABELS)

  list(
    measures = sec(olculer, .PK_HIGHLIGHT_MEASURES),
    labels = secilen,
    dates = sec(roles$date, .PK_HIGHLIGHT_DATES),
    group_by = utils::head(intersect(c(request$group, secilen), gruplanabilir), 1L),
    order = request$order
  )
}

# Tek kaydın bir hücresi için olgu; tarih gösterimi gün.ay.yıl biçimindedir.
.pk_highlight_fact <- function(data, row, column, spec, key, scope) {
  if (is.numeric(data[[column]])) {
    olgu <- pk_fact_record(
      kind = "record", column = column, aggregation = "record_value",
      value = as.numeric(data[[column]][row]), spec = spec, scope = scope, group_keys = key
    )
    return(if (is.null(olgu$value)) NULL else olgu)
  }

  tarih <- .pk_as_date_safe(data[[column]][row])
  if (is.null(tarih) || is.na(tarih)) return(NULL)
  olgu <- pk_fact_record(
    kind = "record", column = column, aggregation = "record_date",
    spec = spec, scope = scope, group_keys = key
  )
  olgu$display <- format(tarih, "%d.%m.%Y")
  olgu
}

#' Öne çıkan kayıtlar
#'
#' Küçük sonuç kümesi bütün olarak, büyük küme odak ölçünün iki ucundan verilir;
#' sorulan uç (bildirim yoksa en yüksek) önce ve daha uzun listelenir.
#' Sorulan uçta eşitlik varsa sayısı bildirilir ve eşit kayıtların tamamı verilir;
#' tamamı sığmıyorsa kayıt seçilmez, yalnızca değer ve sayı kalır. Karşı uçta
#' gösterilecekten çok eşit değer varsa o uç atlanır.
pk_packet_highlights <- function(data, meta, focus, scope = NULL) {
  if (!nrow(data) || !length(focus$labels)) return(NULL)
  tam_kume <- nrow(data) <= .PK_HIGHLIGHT_FULL_SET
  olcu <- if (length(focus$measures)) focus$measures[1] else NULL
  if (is.null(olcu) && !tam_kume) return(NULL)

  sira <- seq_len(nrow(data))
  uclar <- list()
  esitlik <- NULL
  if (is.null(olcu)) {
    uclar$tam <- sira
  } else {
    v <- suppressWarnings(as.numeric(data[[olcu]]))
    sonlu <- which(is.finite(v))
    artan <- identical(focus$order, "asc")
    onde <- sonlu[order(v[sonlu], decreasing = !artan)]
    if (tam_kume) {
      uclar$tam <- c(onde, setdiff(sira, onde))
    } else {
      adlar <- if (artan) c("en_dusuk", "en_yuksek") else c("en_yuksek", "en_dusuk")
      esit <- sum(v[sonlu] == v[onde[1]])
      if (esit <= .PK_HIGHLIGHT_TIES) {
        uclar[[adlar[1]]] <- utils::head(onde, max(esit, .PK_HIGHLIGHT_TOP))
      }
      if (esit > 1L) {
        esitlik <- list(end = adlar[1], facts = Filter(Negate(is.null), list(
          .pk_highlight_fact(data, onde[1], olcu, .pk_packet_column_spec(meta, olcu),
                             paste0(adlar[1], "_deger"), scope),
          .pk_count_fact("__esitlik__", "tie_count", esit, "Bu değeri taşıyan kayıt",
                         group_keys = adlar[1], scope = scope)
        )))
      }
      if (sum(v[sonlu] == v[onde[length(onde)]]) <= .PK_HIGHLIGHT_BOTTOM) {
        uclar[[adlar[2]]] <- setdiff(utils::head(rev(onde), .PK_HIGHLIGHT_BOTTOM),
                                     uclar[[adlar[1]]])
      }
    }
  }
  uclar <- Filter(length, uclar)
  if (!length(uclar) && is.null(esitlik)) return(NULL)

  bolumler <- lapply(names(uclar), function(uc) {
    lapply(seq_along(uclar[[uc]]), function(i) {
      satir <- uclar[[uc]][i]
      etiketler <- lapply(focus$labels, function(s) list(
        label = .pk_packet_column_spec(meta, s)$label, text = as.character(data[[s]][satir])
      ))
      olgular <- lapply(c(focus$measures, focus$dates), function(s) .pk_highlight_fact(
        data, satir, s, .pk_packet_column_spec(meta, s), paste0(uc, "_", i), scope
      ))
      list(labels = Filter(function(e) !is.na(e$text) && nzchar(trimws(e$text)), etiketler),
           facts = Filter(Negate(is.null), olgular))
    })
  })
  names(bolumler) <- names(uclar)

  list(
    measure = if (is.null(olcu)) NULL else .pk_packet_column_spec(meta, olcu)$label,
    sections = bolumler,
    ties = esitlik,
    facts = c(esitlik$facts, unlist(lapply(unlist(bolumler, recursive = FALSE, use.names = FALSE),
                                           function(k) k$facts), recursive = FALSE))
  )
}

#' Gruplama beyanı olmayan sorgu için çıkarılmış kırılım
#'
#' Beyan varsa o geçerlidir. Çıkarılan kırılım yalnızca karşılaştırmaya yarayan
#' olguları taşır; doğrulanmamış toplam zaten değersiz gelir ve elenir.
pk_packet_focus_groups <- function(data, meta, focus, scope, top_n, aggregate_blocked) {
  if (!length(focus$group_by) || !length(focus$measures)) return(list())

  meta$default_group_by <- focus$group_by
  meta$default_measures <- focus$measures
  kirilim <- pk_packet_groups(data, meta, scope, top_n, aggregate_blocked = aggregate_blocked)

  # Ortanca yalnızca toplamı verilemeyen ölçüde taşınır; istem boyu sınırlı kalır.
  anlatilan <- c("sum", "mean", "weighted_mean", "latest", "max")
  kirilim$top <- lapply(kirilim$top, function(g) {
    degerli <- Filter(function(o) !is.null(o$value), g$facts)
    toplamli <- vapply(Filter(function(o) identical(o$aggregation, "sum"), degerli),
                       function(o) o$column, character(1))
    g$facts <- Filter(function(o) {
      o$aggregation %in% anlatilan ||
        (identical(o$aggregation, "median") && !(o$column %in% toplamli))
    }, degerli)
    g
  })
  kirilim
}

# Tek gözlemli ölçüde medyan/en düşük/en yüksek aynı sayının tekrarıdır; model
# bunu "yalnızca bir kayıt var" diye anlatıyordu. Değer tek satırda verilir.
.pk_focus_single_line <- function(facts, aggregation = NULL) {
  if (!identical(as.numeric(facts[[1]]$n_finite %||% NA_integer_)[1], 1)) return(NULL)
  olgu <- Filter(function(o) {
    !is.null(o$value) && o$aggregation %in% c("sum", "latest", "max")
  }, facts)
  if (!length(olgu)) return(NULL)
  sprintf("  - %s: %s %s", if (identical(aggregation, "sum")) "Toplam" else "Değer",
          olgu[[1]]$display, pk_fact_reference_token(olgu[[1]]$fact_id))
}

# Odak dışı ölçüler dağılım ayrıntısı olmadan basılır; değer taşımayan olgular
# tek tek değil SINIRLILIKLAR bölümünde söylenir.
.pk_focus_fact_lines <- function(facts, focus) {
  if (is.null(focus) || !length(facts)) return(facts)
  degerli <- Filter(function(o) {
    !is.null(o$value) || !identical(o$status, PK_FACT_INSUFFICIENT)
  }, facts)
  if (facts[[1]]$column %in% focus$measures) return(degerli)

  ozet <- c("sum", "mean", "weighted_mean", "latest", "median", "min", "max", "distribution")
  Filter(function(o) o$aggregation %in% ozet, degerli)
}

.pk_render_highlights <- function(packet) {
  o <- packet$highlights
  if (is.null(o)) return(NULL)

  baslik <- c(
    tam = "Sonucun tamamı",
    en_yuksek = sprintf("%s en yüksek kayıtlar", .pk_render_safe_text(o$measure, 120L)),
    en_dusuk = sprintf("%s en düşük kayıtlar", .pk_render_safe_text(o$measure, 120L))
  )
  esitlik <- if (length(o$ties$facts) == 2L) sprintf(
    "- %s: %s %s, bu değeri taşıyan kayıt sayısı: %s %s",
    if (identical(o$ties$end, "en_dusuk")) "En düşük değer" else "En yüksek değer",
    o$ties$facts[[1]]$display, pk_fact_reference_token(o$ties$facts[[1]]$fact_id),
    o$ties$facts[[2]]$display, pk_fact_reference_token(o$ties$facts[[2]]$fact_id)
  )
  satirlar <- unlist(lapply(names(o$sections), function(uc) {
    c(paste0("- ", baslik[[uc]]), vapply(o$sections[[uc]], function(kayit) {
      etiket <- vapply(kayit$labels, function(e) sprintf(
        "%s: %s", .pk_render_safe_text(e$label, 60L), .pk_render_safe_text(e$text, 100L)
      ), character(1))
      deger <- vapply(kayit$facts, function(f) sprintf(
        "%s: %s %s", .pk_render_safe_text(f$label, 60L), f$display,
        pk_fact_reference_token(f$fact_id)
      ), character(1))
      paste0("  - ", paste(c(etiket, deger), collapse = " | "))
    }, character(1)))
  }), use.names = FALSE)

  paste(c("### ÖNE ÇIKAN KAYITLAR (tüm satırlar taranarak seçildi; adlarıyla anılabilir)", esitlik, satirlar),
        collapse = "\n")
}
