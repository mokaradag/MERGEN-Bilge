# ==============================================================================
# Dosya Yolu: R/helpers_pk_answer_facts_summary.R
# Açıklama: Olgulardan DETERMİNİSTİK özet üretimi (§5.8 / §5.11).
#
#           İKİ AYRI OKUYUCU, TEK SEÇİM:
#             * `pk_compose_facts_summary()` KULLANICIYA gösterilir; etiket ve
#               R'nin bastığı kanonik DEĞERİ taşır (`block` kipinde model
#               düzyazısı reddedildiğinde görünen metin budur).
#             * `pk_compose_facts_prompt_summary()` İSTEME girer; değer yerine
#               olgunun YUVA jetonunu taşır. Bütçe aşımında pakete değer basan
#               bir özet inince model ya sayıyı hiç anamıyor ya da görünen
#               değeri kopyalayıp protokol ihlali üretiyordu.
#
#           Seçim mantığı ORTAKTIR: iki listenin ayrışması, modelin hiç
#           görmediği bir olguyu anmasına yol açardı.
#
#           Dosya bilerek SAFTIR: Shiny/reactive/DB/ağ/LLM bağımlılığı yoktur.
# ==============================================================================

# Özet için OLGU SEÇİMİ: her ÖLÇÜ için bir birincil olgu, sonra kalan kota.
# Kullanıcıya görünen özet ile İSTEME giden özet AYNI seçimi paylaşır; iki
# listenin ayrışması, modelin hiç görmediği bir olguyu anmasına yol açardı.
.pk_compose_summary_pick <- function(facts, limit) {
  kullanilabilir <- Filter(function(o) is.list(o) && !is.null(o$value), facts %||% list())
  if (!length(kullanilabilir)) return(list(selected = list(), omitted = 0L))

  # SINIR TAM SAYIYA İNDİRGENİR: `as.integer()` sayısal olmayan/`NA` bir değer
  # için `NA_integer_` döner, `max(1L, NA)` yine `NA` kalır ve aşağıdaki
  # `utils::head(..., NA)` HATA fırlatırdı.
  limit <- .pk_compose_int_or(limit, 12L)
  oncelik <- c("sum", "weighted_mean", "latest", "mean", "median", "max", "min")

  sutunlar <- unique(vapply(kullanilabilir, function(o) as.character(o$column)[1], character(1)))
  birincil <- list()
  for (sutun in sutunlar) {
    alt <- Filter(function(o) identical(as.character(o$column)[1], sutun), kullanilabilir)
    sira <- match(vapply(alt, function(o) as.character(o$aggregation)[1], character(1)), oncelik)
    sira[is.na(sira)] <- length(oncelik) + 1L
    sira[vapply(alt, function(o) isTRUE(o$primary), logical(1))] <- 0L
    birincil[[length(birincil) + 1L]] <- alt[[which.min(sira)]]
  }

  secilen <- utils::head(birincil, limit)
  kalan_kota <- limit - length(secilen)
  if (kalan_kota > 0L) {
    kimlikler <- vapply(secilen, function(o) as.character(o$fact_id)[1], character(1))
    digerleri <- Filter(function(o) !(as.character(o$fact_id)[1] %in% kimlikler), kullanilabilir)
    secilen <- c(secilen, utils::head(digerleri, kalan_kota))
  }

  list(selected = secilen, omitted = length(kullanilabilir) - length(secilen))
}

#' Bütçe aşımında İSTEME giden özet: değer değil YUVA jetonu taşır
#'
#' Zorunlu paket bütçeye sığmadığında pakete deterministik özet inerdi; o özet
#' yalnızca etiket ve BİÇİMLENMİŞ DEĞER basıyordu. Model o durumda ya sayıyı
#' hiç anamıyor ya da görünen değeri kopyalayıp `model_numeric_literal`
#' üretiyordu. Bu sürüm her satırda olgunun YUVASINI verir; değeri yine R basar.
pk_compose_facts_prompt_summary <- function(facts, limit = 12L) {
  if (!exists("pk_fact_reference_token", mode = "function", inherits = TRUE)) {
    return("")
  }
  secim <- .pk_compose_summary_pick(facts, limit)
  if (!length(secim$selected)) return("")

  satirlar <- vapply(secim$selected, function(o) {
    sprintf("- %s · %s: %s", as.character(o$label %||% o$column)[1],
            pk_fact_aggregation_label(o$aggregation),
            pk_fact_reference_token(as.character(o$fact_id)[1]))
  }, character(1))

  # Atlanan sayısı YUVASIZ bir sayı olarak isteme girmez; model onu kopyalardı.
  if (secim$omitted > 0L) {
    satirlar <- c(satirlar, "- _(Diger hesaplanan degerler bu listede yok.)_")
  }

  paste(c("**Hesaplanan degerler (yuvali)**", satirlar), collapse = "\n")
}

# Sorulan ama hesaplanamayan ölçülerin kısa açıklaması. Modele giden teknik not
# kullanıcıya gösterilmez, neden durum kodundan yazılır.
.pk_eksik_hesaplar <- function(facts, packet) {
  toplam <- identical(packet$scope$aggregation, "sum")
  eksik <- Filter(function(o) is.list(o) && is.null(o$value) && o$column %in% packet$focus$requested &&
    o$aggregation %in% c("distribution", "weighted_mean", "latest", if (toplam) "sum"), facts %||% list())
  metin <- vapply(eksik, function(o) {
    islem <- if (identical(o$aggregation, "distribution")) { if (toplam) "toplam" else "özet" } else
      switch(o$aggregation, weighted_mean = "ağırlıklı ortalama", latest = "en yeni değer", "toplam")
    neden <- switch(as.character(o$status %||% "")[1],
      unavailable_no_finite_values = "geçerli değer yok", invalid_weight_set = "ağırlıklar geçersiz",
      weighted_mean_unavailable = "ağırlık bilgisi eksik", ambiguous_latest = "aynı tarihte birden çok değer var",
      grain_violation = "yinelenen satırlar var", unsupported_precision = "sayı hassasiyeti yetersiz",
      non_finite_result = "sonuç sayısal sınırı aşıyor", insufficient_data = "yeterli veri yok", "veri uygun değil")
    paste0(o$label %||% o$column, ": ", islem, " hesaplanamadı, ", neden)
  }, character(1), USE.NAMES = FALSE)
  unique(metin)
}

#' Olgulardan deterministik kısa özet
#'
#' `block` kipinde (§5.11) model düzyazısı reddedildiğinde kullanıcıya
#' gösterilecek metin budur: yalnızca R'nin hesapladığı değerler. Her ÖLÇÜ için
#' önce bir birincil olgu seçilir; aksi hâlde ilk ölçünün istatistikleri
#' bütçenin tamamını yiyor ve sonraki ölçüler sessizce kayboluyordu.
#' @param attachment_available Özet sayfası olan çalışma kitabı sunuluyor mu? `inline_table`
#'   kipinde `pk_compose_block()` hiç artefakt üretmez; bu metin blok kipinde
#'   köken doğrulaması model prozasını reddettiğinde kullanıldığı için,
#'   kullanıcı VAR OLMAYAN bir `Özet` sayfasına yönlendiriliyordu.
pk_compose_facts_summary <- function(facts, limit = 12L,
                                     attachment_available = FALSE, packet = NULL) {
  secim <- .pk_compose_summary_pick(facts, limit)
  limit <- .pk_compose_int_or(limit, 12L)
  secilen <- secim$selected
  bolumler <- packet$highlights$sections
  kayitlar <- unlist(bolumler, recursive = FALSE, use.names = FALSE)
  uclar <- rep(names(bolumler) %||% character(0), lengths(bolumler))
  somut <- vapply(utils::head(kayitlar, limit), function(k) {
    ad <- vapply(k$names, function(f) if (length(f$label %||% f$column)) paste0(.pk_etiket_gosterimi(f$label %||% f$column), ": ", f$display) else f$display, character(1))
    bilgi <- vapply(k$facts, function(f) paste(f$label, f$display), character(1))
    paste0("- ", paste(c(ad, bilgi), collapse = " · "))
  }, character(1))
  # Karşı uç, sorulan ucun devamı gibi okunmasın.
  for (uc in c("en_dusuk", "en_yuksek")) {
    ilk <- match(uc, utils::head(uclar, limit))
    if (!is.na(ilk)) somut[ilk] <- paste0("\n", if (uc == "en_dusuk") "En düşük kayıtlar:\n\n" else "En yüksek kayıtlar:\n\n", somut[ilk])
  }
  # Araya paragraf girmezse genel değerler son ucun maddeleri sayılır.
  genel <- if (any(utils::head(uclar, limit) %in% c("en_dusuk", "en_yuksek"))) "\nGenel değerler:\n"
  if (isTRUE(packet$focus$explicit_group) && length(packet$groups$top)) {
    genel <- NULL
    somut <- vapply(utils::head(packet$groups$top, limit), function(g) {
      olgular <- .pk_compose_summary_pick(g$facts, max(3L, length(packet$focus$requested)))$selected
      deger <- vapply(olgular, function(f) paste(f$label, pk_fact_aggregation_label(f$aggregation), f$display), character(1))
      deger <- c(deger, .pk_eksik_hesaplar(g$facts, packet))
      etiket <- .pk_etiket_gosterimi(g$group)
      paste0("- ", etiket, " · ",
        if (!length(deger) && identical(packet$scope$aggregation, "sum")) "Toplam hesaplanamadı" else
        if (length(deger)) paste(deger, collapse = " · ") else paste(g$rows, "kayıt"))
    }, character(1))
    kalan <- length(packet$groups$top) + (packet$groups$other_groups %||% 0L) - length(somut)
    if (isTRUE(packet$groups$tie_count > 1L))
      somut <- c(sprintf("- İlk sırayı paylaşan grup sayısı: %d", packet$groups$tie_count), somut)
    if (kalan > 0L) somut <- c(somut, sprintf("- %d grup daha gösterilmedi.", kalan))
  } else {
    if (length(packet$highlights$ties$facts) == 2L) {
      bag <- packet$highlights$ties
      somut <- c(sprintf("- %s %s · %s kayıt", if (identical(bag$end, "en_dusuk")) "En düşük" else "En yüksek",
                         bag$facts[[1]]$display, bag$facts[[2]]$display), somut)
    }
    eksik <- .pk_eksik_hesaplar(facts, packet)
    if (length(eksik)) {
      somut <- c(somut, genel, paste("-", eksik))
      genel <- NULL
    }
  }
  uyarilar <- vapply(packet$warnings, function(x) .pk_footer_sanitize(x, 400L, duz = TRUE), character(1))
  if (!length(secilen) && !length(somut)) return(paste(uyarilar, collapse = "\n"))

  satirlar <- vapply(secilen, function(o) {
    sprintf("- %s · %s: %s", as.character(o$label %||% o$column)[1],
            pk_fact_aggregation_label(o$aggregation), as.character(o$display)[1])
  }, character(1))

  atlanan <- secim$omitted
  if (atlanan > 0L) {
    satirlar <- c(satirlar, if (isTRUE(attachment_available)) {
      sprintf("- _(%s hesaplanan değer daha var; tamamı ek dosyanın Özet sayfasındadır.)_",
              pk_fmt_number(atlanan, 0L))
    } else {
      sprintf("- _(%s hesaplanan değer daha var; bu yanıtta gösterilmedi.)_",
              pk_fmt_number(atlanan, 0L))
    })
  }

  metin <- paste(c("**Hesaplanan değerler**", somut, if (length(satirlar)) genel, satirlar, uyarilar), collapse = "\n")
  if (!exists(".pk_answer_cap", mode = "function")) return(metin)
  # Kesim hiçbir değerin sayısını biriminden ayırmasın.
  .pk_answer_cap(metin, c(facts, packet$highlights$facts,
                          unlist(lapply(packet$groups$top, `[[`, "facts"), recursive = FALSE)))
}
