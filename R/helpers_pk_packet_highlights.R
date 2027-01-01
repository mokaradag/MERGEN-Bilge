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
    if (length(bildirilen)) utils::head(bildirilen, 8L) else utils::head(adaylar, en_cok)
  }

  istenen_olcu <- intersect(istenen, union(measures, intersect(roles$measure, meta$pre_aggregated_columns)))
  uygun <- function(s) {
    # Sorulan ölçü sabit olduğu için elenmez. Yalnız tanımsız 0/1 bayrağı elenir.
    tanim <- .pk_packet_column_spec(meta, s)
    .pk_focus_measure_usable(data[[s]], tam_kume || (s %in% istenen_olcu &&
      (tanim$additive || identical(tanim$role, "measure") || length(tanim$unit) > 0L || !all(data[[s]] %in% c(0, 1, NA)))))
  }
  olculer <- Filter(function(s) inherits(data[[s]], "integer64") || uygun(s), istenen_olcu)
  if (!length(olculer) && !length(istenen_olcu) && !length(request$group)) {
    olculer <- Filter(uygun, measures)
    toplanabilir <- vapply(olculer, function(s) .pk_packet_column_spec(meta, s)$additive, logical(1))
    olculer <- olculer[order(!toplanabilir)]
  }
  aday <- c(roles$dimension, setdiff(roles$id, roles$inferred_identifiers))
  aday <- union(aday, intersect(istenen, roles$inferred_identifiers))
  etiketler <- intersect(istenen, aday)
  if (!length(etiketler)) etiketler <- Filter(function(s) {
    length(unique(stats::na.omit(data[[s]]))) > (if (tam_kume) 0L else 1L)
  }, aday)
  secilen <- sec(etiketler, .PK_HIGHLIGHT_LABELS)
  grup <- intersect(request$group, names(data))
  if (!length(grup) && !length(meta$default_group_by)) {
    for (s in secilen) {
      n <- length(unique(stats::na.omit(data[[s]])))
      if (n >= 2L && n <= .PK_FOCUS_GROUP_MAX && n < nrow(data)) {
        grup <- s
        break
      }
    }
  }
  list(
    measures = sec(olculer, .PK_HIGHLIGHT_MEASURES),
    requested = istenen_olcu,
    unsorted = isTRUE(request$unsorted) || isTRUE(request$invalid_primary),
    sort = if (length(request$order) && length(istenen) && istenen[1] %in% names(data)) istenen[1],
    labels = secilen,
    categories = intersect(istenen, roles$dimension),
    explicit_group = length(request$group) > 0L,
    identifiers = setdiff(unique(c(roles$id, aday)), secilen),
    dates = sec(roles$date, .PK_HIGHLIGHT_DATES),
    group_by = grup,
    group_order = request$group_order,
    order = if (length(istenen) && istenen[1] %in% names(data)) request$order
  )
}

# Tek kaydın bir hücresi için olgu; tarih gösterimi gün.ay.yıl biçimindedir.
.pk_highlight_fact <- function(data, row, column, spec, key, scope) {
  key <- c(key, column)
  if (is.numeric(data[[column]]) && !identical(spec$role, "date")) {
    if (.pk_precision_loss(data[[column]][row])) {
      if (!inherits(data[[column]], "integer64")) return(NULL)
      f <- pk_fact_record("record", column, "record_value", spec = spec, scope = scope, group_keys = key)
      f$display <- pk_fmt_number(data[[column]][row], spec$decimals, spec$unit)
      return(f)
    }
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
  olgu$display <- if (inherits(data[[column]], "POSIXt")) {
    .pk_posix_label(data[[column]][row])
  } else {
    ek <- if (is.character(data[[column]])) .pk_saat_eki(data[[column]][row]) else NA_character_
    # Gece yarısı, saati tutulmayan sütunun dolgusudur.
    if (is.na(ek) || !stringi::stri_detect_charclass(ek, "[1-9]")) format(tarih, "%d.%m.%Y") else paste(format(tarih, "%d.%m.%Y"), ek)
  }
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
  if (!nrow(data)) return(NULL)
  tam_kume <- nrow(data) <= .PK_HIGHLIGHT_FULL_SET
  olcu <- if (length(focus$measures)) focus$measures[1] else NULL
  if (length(focus$sort)) olcu <- focus$sort[1] else if (isTRUE(focus$unsorted)) olcu <- NULL
  if (is.null(olcu) && (!tam_kume || !length(focus$labels))) return(NULL)

  sira <- seq_len(nrow(data))
  uclar <- list()
  esitlik <- NULL
  if (is.null(olcu)) {
    uclar$tam <- sira
  } else {
    if (olcu %in% focus$requested && !is.numeric(data[[olcu]])) return(NULL)
    v <- .pk_sira_anahtari(data[[olcu]], identical(.pk_packet_column_spec(meta, olcu)$role, "date"))
    if (is.list(v) && !inherits(v, "POSIXt")) return(NULL)
    sonlu <- which(if (is.numeric(v) && !inherits(v, "integer64")) is.finite(v) else !is.na(v))
    if (!length(sonlu)) {
      if (!tam_kume) return(NULL)
      focus$sort <- focus$order <- NULL
      focus$unsorted <- TRUE
      return(pk_packet_highlights(data, meta, focus, scope))
    }
    artan <- identical(focus$order, "asc")
    onde <- sonlu[.pk_sira_indeksi(v[sonlu], !artan)]
    adlar <- if (artan) c("en_dusuk", "en_yuksek") else c("en_yuksek", "en_dusuk")
    esit <- sum(v[sonlu] == v[onde[1]])
    if (esit > 1L && !olcu %in% c(focus$measures, focus$dates, focus$requested)) {
      deger <- pk_fact_record("record", olcu, "record_name", scope = scope, group_keys = adlar[1])
      deger$display <- .pk_gorunen_ad(.pk_hucre_etiketi(data[[olcu]][onde[1]], meta$column_meta[[olcu]]))
      esitlik <- list(end = adlar[1], facts = list(deger, .pk_count_fact("__esitlik__", "tie_count", esit,
        "Bu değeri taşıyan kayıt", group_keys = adlar[1], scope = scope)))
    } else if (esit > 1L) {
      esitlik <- list(end = adlar[1], facts = Filter(Negate(is.null), list(
        .pk_highlight_fact(data, onde[1], olcu, .pk_packet_column_spec(meta, olcu),
                           paste0(adlar[1], "_deger"), scope),
        .pk_count_fact("__esitlik__", "tie_count", esit, "Bu değeri taşıyan kayıt",
                       group_keys = adlar[1], scope = scope)
      )))
    }
    if (tam_kume) {
      uclar$tam <- c(onde, setdiff(sira, onde))
    } else {
      karsi <- sum(v[sonlu] == v[onde[length(onde)]])
      if (esit <= .PK_HIGHLIGHT_TIES) {
        # Sığmayan karşı uç eşitleri ilk listeyi satır sırasına göre doldurmaz.
        aday <- if (karsi > .PK_HIGHLIGHT_BOTTOM && esit < length(onde)) utils::head(onde, -karsi) else onde
        uclar[[adlar[1]]] <- utils::head(aday, max(esit, .PK_HIGHLIGHT_TOP))
      }
      if (karsi <= .PK_HIGHLIGHT_BOTTOM) {
        uclar[[adlar[2]]] <- setdiff(utils::head(rev(onde[-seq_len(esit)]), .PK_HIGHLIGHT_BOTTOM),
                                     uclar[[adlar[1]]])
      }
    }
  }
  uclar <- Filter(length, uclar)
  if (!length(uclar) && is.null(esitlik)) return(NULL)

  if (!length(c(focus$labels, focus$dates, focus$identifiers))) {
    if (is.null(esitlik)) return(NULL)
    uclar <- list()
  }
  if (length(focus$labels) && anyDuplicated(data[focus$labels])) {
    kimlik <- intersect(focus$identifiers, .pk_packet_roles(data, meta)$id)
    # Çakışmayı en çok gideren kimlik seçilir. Sütun sırası belirleyici değildir.
    cakisma <- vapply(kimlik, function(k) sum(duplicated(data[c(focus$labels, k)]) | is.na(data[[k]])), numeric(1))
    if (length(kimlik)) focus$labels <- union(focus$labels, kimlik[which.min(cakisma)])
  }
  bolumler <- lapply(names(uclar), function(uc) {
    lapply(seq_along(uclar[[uc]]), function(i) {
      satir <- uclar[[uc]][i]
      adlar <- focus$labels
      if (!any(vapply(adlar, function(s) !is.na(data[[s]][satir]) &&
                      nzchar(trimws(as.character(data[[s]][satir]))), logical(1)))) {
        adlar <- utils::head(Filter(function(s) !is.na(data[[s]][satir]) &&
          nzchar(trimws(as.character(data[[s]][satir]))), focus$identifiers), 1L)
      }
      etiketler <- lapply(adlar, function(s) list(
        label = .pk_packet_column_spec(meta, s)$label, text = .pk_hucre_etiketi(data[[s]][satir], meta$column_meta[[s]])
      ))
      etiketler <- Filter(function(e) !is.na(e$text) && nzchar(trimws(e$text)), etiketler)
      kimlikler <- lapply(seq_along(etiketler), function(j) {
        e <- etiketler[[j]]
        f <- pk_fact_record("record", e$label, "record_name", spec = list(label = e$label),
                            scope = scope, group_keys = c(uc, i, j))
        # Kayıt adının Markdown sözdizimi oluşturmasını engelle.
        # Adı yuva içinde taşı. Ayraçlar ve yinelenen boşluklar kimliği değiştirmesin.
        f$display <- .pk_gorunen_ad(e$text)
        f
      })
      olgular <- lapply(c(focus$measures, focus$dates), function(s) .pk_highlight_fact(
        data, satir, s, .pk_packet_column_spec(meta, s), paste0(uc, "_", i), scope
      ))
      list(labels = etiketler, names = Filter(Negate(is.null), kimlikler),
           facts = Filter(Negate(is.null), olgular))
    })
  })
  names(bolumler) <- names(uclar)

  list(
    measure = if (is.null(olcu)) NULL else .pk_packet_column_spec(meta, olcu)$label,
    sections = bolumler,
    ties = esitlik,
    facts = c(esitlik$facts, unlist(lapply(unlist(bolumler, recursive = FALSE, use.names = FALSE),
                                           function(k) c(k$facts, k$names)), recursive = FALSE))
  )
}

# Sıralama anahtarı yalnızca seçim içindir. Sunulan olguların sahibi değişmez.
.pk_odak_grup_sirasi <- function(data, meta, sut, anahtar, sirali, engel) {
  spec <- .pk_packet_column_spec(meta, sut)
  artan <- identical(meta$focus_order, "asc")
  hedef <- if ((spec$aggregate %||% "") %in% c("weighted_mean", "latest", "mean", "median", "min", "max")) {
    spec$aggregate
  } else if (spec$additive) "sum" else if (artan) "min" else "max"
  # Özet satırları yeniden toplanmaz. `integer64` tam değeriyle sıralanır.
  if (identical(meta$summary_kind, "sum") && !anyDuplicated(anahtar) && inherits(data[[sut]], "integer64")) {
    x <- data[[sut]][match(sirali, anahtar)]
    if (all(is.na(x))) return(NULL)
    indis <- .pk_sira_indeksi(x, !artan)
    sira <- structure(sirali[indis], esit = sum(x == x[indis[1]], na.rm = TRUE))
    if (anyNA(x)) attr(sira, "eksik") <- TRUE
    return(sira)
  }
  hizli <- identical(hedef, "sum") && !engel && !.pk_precision_loss(data[[sut]])
  if (length(sirali) <= .PK_FOCUS_GROUP_MAX && hedef %in% c("min", "max", "median", "mean") && !engel && !.pk_precision_loss(data[[sut]])) {
    kod <- structure(match(anahtar, sirali), class = "factor", levels = sirali)
    hesapla <- switch(hedef, min = min, max = max, median = stats::median, mean = mean)
    deger <- vapply(split(as.numeric(data[[sut]]), kod), function(x) {
      x <- x[is.finite(x)]
      if (length(x)) hesapla(x) else NA_real_
    }, numeric(1), USE.NAMES = FALSE)
  } else if (hizli && length(sirali) <= .PK_FOCUS_GROUP_MAX) {
    # Az grupta tek indis vektörü yeterlidir. Boş grubu sıfıra dönüştürme.
    kod <- structure(match(anahtar, sirali), class = "factor", levels = sirali)
    deger <- vapply(split(as.numeric(data[[sut]]), kod), function(x) {
      sonlu <- is.finite(x)
      if (any(sonlu)) sum(x[sonlu]) else NA_real_
    }, numeric(1), USE.NAMES = FALSE)
  } else if (length(sirali) > .PK_FOCUS_GROUP_MAX) {
    # Yüksek kardinalitede her grup için paket ve satır kopyası oluşturma.
    if (!hizli) return(NULL)
    x <- as.numeric(data[[sut]])
    al <- is.finite(x)
    if (!any(al)) return(NULL)
    # Tek gözlemli grupları doğrudan ata. Diğerlerinde yayımlanan olguyla aynı toplamı kullan.
    grup <- match(anahtar[al], sirali)
    deger <- rep(NA_real_, length(sirali))
    deger[grup] <- x[al]
    coklu <- tabulate(grup, length(sirali)) > 1L
    if (any(coklu)) {
      # Sıralı grup indislerini yeniden metne çevirip sıralamadan böl.
      cok <- coklu[grup]
      kod <- structure(cumsum(coklu)[grup[cok]], class = "factor", levels = as.character(seq_len(sum(coklu))))
      deger[coklu] <- vapply(split(x[al][cok], kod), sum, numeric(1), USE.NAMES = FALSE)
    }
  } else {
    indeks <- split(seq_along(anahtar), anahtar)
    deger <- vapply(sirali, function(k) {
      f <- .pk_group_measure_facts(data, indeks[[k]], sut, spec, NULL, k, engel)
      sec <- Filter(function(x) identical(x$aggregation, hedef), f)
      if (length(sec)) sec[[1]]$value %||% NA_real_ else NA_real_
    }, numeric(1))
  }
  deger[!is.finite(deger)] <- NA_real_
  if (all(is.na(deger))) return(NULL)
  indis <- order(deger, decreasing = !artan, na.last = TRUE)
  sira <- sirali[indis]
  attr(sira, "esit") <- sum(deger == deger[indis[1]], na.rm = TRUE)
  if (anyNA(deger)) attr(sira, "eksik") <- TRUE
  sira
}

#' Doğrulanmış soru kırılımını varsayılan gruplamanın önüne al
pk_packet_focus_groups <- function(data, meta, focus, scope, top_n, aggregate_blocked) {
  if (!length(focus$group_by)) return(list())

  meta$default_group_by <- focus$group_by
  meta$default_measures <- setdiff(unique(c(focus$measures, focus$requested)), meta$pre_aggregated_columns)
  meta$focus_order <- focus$order
  meta$focus_sort <- focus$sort
  meta$focus_group_order <- focus$group_order
  meta$focus_group <- TRUE
  kirilim <- pk_packet_groups(data, meta, scope, top_n, aggregate_blocked = aggregate_blocked)

  # Olguların sunumu mevcut istem bütçesiyle sınırlıdır.
  anlatilan <- c("sum", "mean", "weighted_mean", "latest", "min", "max", "median", "p05", "p25", "p75", "p95")
  kirilim$top <- lapply(kirilim$top, function(g) {
    if (identical(meta$summary_kind, "sum")) return(g)
    degerli <- Filter(function(o) !is.null(o$value) || (o$column %in% focus$requested && o$aggregation %in% c("sd", "iqr_outliers", "distribution")) || o$aggregation %in% c("latest", "weighted_mean"), g$facts)
    g$facts <- Filter(function(o) o$aggregation %in% anlatilan ||
      (is.null(meta$summary_kind) && o$column %in% focus$requested && o$aggregation %in% c("sd", "iqr_outliers", "distribution")), degerli)
    g
  })
  kirilim
}

# Tek gözlemli ölçüde medyan/en düşük/en yüksek aynı sayının tekrarıdır; model
# bunu "yalnızca bir kayıt var" diye anlatıyordu. Değer tek satırda verilir.
.pk_focus_single_line <- function(facts, aggregation = NULL) {
  if (any(vapply(facts, function(o) o$aggregation %in% c("latest", "weighted_mean") &&
                 is.null(o$value), logical(1)))) return(NULL)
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
    !is.null(o$value) || o$column %in% focus$requested || !identical(o$status, PK_FACT_INSUFFICIENT)
  }, facts)
  if (facts[[1]]$column %in% c(focus$requested, focus$measures)) return(degerli)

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
      etiket <- vapply(kayit$names, function(f) sprintf(
        "%s: %s %s", .pk_render_safe_text(f$label, 60L), f$display,
        pk_fact_reference_token(f$fact_id)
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
