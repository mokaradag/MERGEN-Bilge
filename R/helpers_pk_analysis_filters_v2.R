# ==============================================================================
# Dosya Yolu: R/helpers_pk_analysis_filters_v2.R
# Açıklama: Proje ve Kaynak Analizi v2 filtre yürütücüsü.
#
#           Derleyici (helpers_pk_filter_compile.R) ve politika
#           (helpers_pk_filter_policy.R) saf katmanlardır; bu dosya ikisini
#           birleştirip v1 ile AYNI dönüş şeklini üretir. Böylece modül tarafı
#           tek bir `apply_smart_filters()` sözleşmesiyle çalışmaya devam eder.
#
#           v1'den ayrılan noktalar (tümü MERGEN_PK_ENGINE=v2 arkasında):
#             * D5 — `filter_expression` ASLA değerlendirilmez; `eval(parse())`
#                    yolu yoktur. Alan gelirse tipli bir düşürme kaydı üretilir.
#             * D12 — ölü "genel soru" muhafızı yoktur.
#             * D1/D2/D3 — derleyici üzerinden.
#             * D4 — politika üzerinden; karar öznitelik olarak taşınır.
# ==============================================================================

# Politika kararı ve köken bilgisi çağırana ÖZNİTELİK ile taşınır; dönüş tipi
# (data.frame) v1 ile birebir aynı kalır.
PK_FILTER_V2_ATTR <- "pk_filter_v2"

# Politika sonrası GERÇEKTEN yürürlükte kalan yaprakları döndürür.
# UYGULANAN FİLTRE KAYDI, AÇIK MANTIK GRUBU YAPRAKLARINI DA KAPSAR.
#
# `derleme$groups` artık grup ağacından gelen yaprakları da GERÇEK sütun
# adlarıyla taşır (bkz. `.pk_filter_tree_groups()`), bu yüzden bu fonksiyon
# tek kaynaktan okumaya devam eder ve `(Proje=A OR Proje=B) AND Yil=2024`
# isteğinde proje kısıtı da paket/telemetri/köken alt bilgisine girer.
.pk_v2_retained_leaves <- function(groups, dropped_columns = character(0)) {
  dropped_columns <- as.character(dropped_columns %||% character(0))
  kalan <- Filter(function(g) !(g$column %in% dropped_columns), groups %||% list())
  yapraklar <- unlist(lapply(kalan, function(g) g$applied), recursive = FALSE) %||% list()
  if (any(vapply(kalan, function(g) isTRUE(g$from_logic_group), logical(1))))
    attr(yapraklar, "nested") <- TRUE
  yapraklar
}

# Toplulaştırma belirteci — AŞAĞIDAKİ ANA YOLLA AYNI normalleştirme.
#
# İki farklı katlama kullanılırsa boş sonuçtaki `count` dalı ile dolu sonuçtaki
# `count` dalı ayrışabilir; tek yardımcıda toplanır.
.pk_v2_agg_token <- function(aggregation) {
  ham <- as.character(aggregation %||% "")[1]
  if (is.na(ham)) return("")
  if (exists("pk_ascii_token", mode = "function", inherits = TRUE)) {
    return(pk_ascii_token(ham))
  }
  chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", trimws(ham))
}

# Desteklenen toplulaştırmalar; bunun dışındaki bir değer SESSİZCE ham satır
# listesine düşmez, tipli bir red üretir.
PK_FILTER_V2_AGGREGATIONS <- c("list", "none", "count", "sum", "group_by")

# Sorgusuz eski çağrılar dışında ölçülerin toplanabilirliği beyan gerektirir.
# `pk_meta_aggregate_for()` tek yetkilidir ve "sum" demediği sütun toplanmaz.
.pk_v2_additive_columns <- function(query, numeric_columns) {
  numeric_columns <- as.character(numeric_columns %||% character(0))
  if (!length(numeric_columns)) return(character(0))

  meta <- if (is.list(query)) (query$meta %||% query) else NULL
  sutun_meta <- if (is.list(meta)) meta$column_meta else NULL
  if (!is.list(sutun_meta) || !length(sutun_meta)) {
    return(if (is.null(query)) numeric_columns else character(0))
  }

  # KAPALI BAŞARISIZ: metadata kararını verecek erişimci YOKSA hiçbir sütun
  # toplanabilir SAYILMAZ. Eskiden TÜM sayısal sütunlar dönüyordu; yani
  # metadata sözleşmesi tam da uygulanamadığı anda oran/yüzde/ID sütunları da
  # toplanıyor ve uydurma bir toplam üretiliyordu.
  if (!exists("pk_meta_aggregate_for", mode = "function", inherits = TRUE)) {
    return(character(0))
  }

  Filter(function(sutun) {
    if (!(sutun %in% names(sutun_meta))) return(FALSE)
    identical(tryCatch(pk_meta_aggregate_for(query, sutun), error = function(e) "none"), "sum")
  }, numeric_columns)
}

# Sütun bir ölçü ya da tarih mi? Bildirimi olmayan sütunda veri türü esastır.
.pk_sira_olcusu <- function(sutun, data, query) {
  rol <- query$meta$column_meta[[sutun]]$role
  if (length(rol)) rol %in% c("measure", "date") else
    is.numeric(data[[sutun]]) || inherits(data[[sutun]], c("Date", "POSIXt"))
}

#' Satırları koruyan v2 filtre yürütmesi
#'
#' Yetkili satırlar bir kez süzülür. Özet, sunum için ayrıca taşınır.
pk_apply_row_filters_v2 <- function(data, filter_instructions, query = NULL) {
  talimat <- if (is.list(filter_instructions)) filter_instructions else list()
  agg <- .pk_v2_agg_token(talimat$aggregation)
  ham <- as.character(unlist(talimat$group_column, use.names = FALSE))
  ham <- unique(ham[!is.na(ham) & nzchar(trimws(ham))])
  grup <- vapply(ham, function(ad) {
    aday <- names(data)
    if (ad %in% aday) i <- which(aday == ad) else i <- which(trimws(aday) == trimws(ad))
    if (length(i) == 1L) aday[i] else NA_character_
  }, character(1), USE.NAMES = FALSE)
  if (length(grup)) talimat$focus$group <- talimat$group_column <- grup
  else talimat$group_column <- NULL
  if (identical(agg, "count") && length(grup)) {
    agg <- talimat$aggregation <- "group_by"
  }
  duz <- talimat
  duz$aggregation <- "list"
  sonuc <- pk_apply_smart_filters_v2(data, duz, query)
  karar <- attr(sonuc, PK_FILTER_V2_ATTR, exact = TRUE)
  karar$focus <- talimat$focus
  if (anyNA(grup) || anyDuplicated(names(data)) || anyDuplicated(grup) ||
      (length(grup) > 1L && !agg %in% c("", "none", "list"))) {
    karar$action <- "refuse"
    karar$refusal_message <- "İstenen kırılımın tüm sütunları doğrulanamadı."
    sonuc <- sonuc[0, , drop = FALSE]
  }
  if (length(talimat$focus$columns) && length(talimat$focus$order) && !isTRUE(talimat$focus$count_order)) {
    sut <- talimat$focus$columns[1]
    if (identical(query$meta$column_meta[[sut]]$role, "measure") && !is.numeric(data[[sut]])) {
      karar$focus$order <- NULL
      karar$focus$unsorted <- TRUE
      karar$disclosures <- c(karar$disclosures, "Sayısal olmayan ölçü sıralanamadı.")
    }
    if (identical(query$meta$column_meta[[sut]]$role, "date")) karar$focus$date_sort <- TRUE
  }
  if (!identical(karar$action, "refuse") && nzchar(agg) && !agg %in% c("list", "none")) {
    ozet <- .pk_filtre_ozeti(sonuc, talimat, query)
    if (is.data.frame(ozet) && agg %in% c("sum", "group_by")) {
      if (agg == "sum") {
        eksik <- setdiff(talimat$focus$columns, names(ozet))
        eksik <- Filter(function(s) identical(query$meta$column_meta[[s]]$role, "measure"), eksik)
        if (length(eksik)) {
          karar$sum_warning <- paste("Toplamı hesaplanamayan ölçüler:", paste(eksik, collapse = ", "))
          karar$disclosures <- c(karar$disclosures, karar$sum_warning)
        }
        tasan <- names(Filter(function(x) is.na(x) || is.infinite(x), attr(ozet, "pk_totals")))
        tasan <- Filter(function(s) any(is.finite(ozet[[s]])), tasan)
        if (length(tasan)) karar$disclosures <- c(karar$disclosures, paste(
          "Genel toplam sayısal sınırı aştığı için hesaplanmadı:", paste(tasan, collapse = ", ")))
      }
      # Sıralama sütunu özette yoksa ya da birden çok ölçü adaysa yön başka sütuna aktarılmaz.
      # Sayım özetinde ad sütunu sırayı belirlemez, yalnız ölçü ve tarih belirsizlik yaratır.
      belirsiz <- if (length(karar$focus$columns)) !karar$focus$columns[1] %in% names(ozet) &&
        (agg == "sum" || .pk_sira_olcusu(karar$focus$columns[1], data, query))
        else agg == "sum" && length(setdiff(names(ozet), grup)) > 1L
      if (length(karar$focus$order) && !isTRUE(karar$focus$count_order) && belirsiz) {
        karar$focus$order <- karar$focus$date_sort <- NULL
        karar$focus$unsorted <- TRUE
        karar$disclosures <- c(karar$disclosures, "Gruplar istenen sütuna göre sıralanamadı.")
      }
      sutunlar <- c(setdiff(names(ozet), grup), grup)
      if (!isTRUE(karar$focus$count_order) && length(karar$focus$order) && length(karar$focus$columns) &&
          karar$focus$columns[1] %in% sutunlar) sutunlar <- unique(c(karar$focus$columns[1], sutunlar))
      if (identical(agg, "sum") || length(karar$focus$order)) karar$focus$columns <- sutunlar
      karar$focus$group <- grup
      sayima_gore <- agg == "sum" && length(karar$focus$group_order) && length(attr(ozet, "pk_rows"))
      if ((sayima_gore || length(karar$focus$order)) && exists(".pk_sira_anahtari", mode = "function")) {
        if (sayima_gore) {
          sira <- order(attr(ozet, "pk_rows"), decreasing = identical(karar$focus$group_order, "desc"))
        } else if (agg == "group_by" && !identical(sutunlar[1], grup) && anyDuplicated(ozet[[sutunlar[1]]])) {
          adet <- ozet[[sutunlar[1]]]
          sira <- order(if (identical(karar$focus$order, "desc")) -adet else adet, .pk_join_key(ozet, grup))
        } else {
          sira <- .pk_sira_indeksi(.pk_sira_anahtari(ozet[[sutunlar[1]]], isTRUE(karar$focus$date_sort)),
                                   identical(karar$focus$order, "desc"))
        }
        ozet <- ozet[sira, , drop = FALSE]
        if (length(attr(ozet, "pk_rows"))) {
          attr(ozet, "pk_rows") <- attr(ozet, "pk_rows")[sira]
          attr(ozet, "pk_finite") <- lapply(attr(ozet, "pk_finite"), function(x) x[sira])
        }
      }
    }
    if (is.character(ozet)) {
      karar$disclosures <- c(karar$disclosures, paste("İstenen özetleme uygulanamadı.", ozet))
      # Kayıtlar korunuyorsa sonuç hata değildir. Özet açıklama olarak eklenir.
      if (isTRUE(attr(ozet, "kayitlar_korunur"))) karar$sum_warning <- paste("İstenen özetleme uygulanamadı.", ozet)
      else karar$aggregation_error <- ozet
      if (!identical(agg, "sum")) {
        karar$action <- "refuse"
        karar$refusal_message <- ozet
        sonuc <- sonuc[0, , drop = FALSE]
      }
    } else if (identical(agg, "sum") || !nrow(sonuc) ||
               (exists("pk_row_cap_stage", mode = "function") &&
                identical(pk_row_cap_stage(sonuc, query_meta = query$meta)$status, "too_large"))) {
      karar$aggregation <- agg
      if (identical(agg, "group_by")) karar$focus$columns <- sutunlar
      sonuc <- ozet
    } else {
      karar$summary <- ozet
      karar$summary_kind <- agg
    }
  }
  attr(sonuc, PK_FILTER_V2_ATTR) <- karar
  sonuc
}

#' v2 filtre yürütmesi
#'
#' @return v1 ile aynı şekilde bir data.frame; `attr(x, PK_FILTER_V2_ATTR)`
#'   politika kararını, ifşaları ve köken kayıtlarını taşır.
pk_apply_smart_filters_v2 <- function(data, filter_instructions, query = NULL) {
  filter_instructions <- if (is.list(filter_instructions)) filter_instructions else list()

  filters <- filter_instructions$filters %||% list()
  aggregation <- filter_instructions$aggregation
  sonuc_ekle <- function(df, matched_rows, karar) {
    attr(df, PK_FILTER_V2_ATTR) <- karar
    df
  }

  bos_karar <- list(
    action = "proceed", refusal_message = NULL, disclosures = character(0),
    dropped = list(), noop_columns = character(0), applied = list(),
    matched_rows = 0L, primary_column = NULL
  )

  if (nrow(data) == 0L) {
    # BOŞ SONUÇTA DA `count` OTORİTER CEVABI SIFIRDIR.
    #
    # Bu erken dönüş toplulaştırma anahtarından ÖNCE çalışıyordu; geçerli bir
    # `aggregation = "count"` isteği sıfır satır/sıfır sütunluk bir çerçeveye
    # düşüyor ve aşağı akış bunu "veri yok/kullanılamaz" diye anlatıyordu.
    # Oysa sorunun DOĞRU cevabı `Adet = 0`dır.
    bos_agg <- .pk_v2_agg_token(aggregation)

    if (identical(bos_agg, "count")) {
      return(sonuc_ekle(.pk_filtre_ozeti(data, filter_instructions, query), 0L, bos_karar))
    }

    # TOPLULAŞTIRMA ANAHTARI BOŞ SONUÇTA DA DOĞRULANIR.
    #
    # Eskiden `count` dışındaki HER değer (geçerli `sum`/`group_by` ya da
    # tamamen tanınmayan bir anahtar) sıfır sütunlu bir `data.frame()` ile
    # dönüyordu: istek ne doğrulanıyor ne de beklenen biçimi taşıyordu, üstelik
    # toplulaştırmasız yol da ORİJİNAL sütun şemasını kaybediyordu. Artık
    # tanınmayan anahtar dolu sonuçtaki ile AYNI biçimde REDDEDİLİR ve
    # toplulaştırmasız boş sonuç sütun şemasını KORUR.
    if (nzchar(bos_agg) && !(bos_agg %in% PK_FILTER_V2_AGGREGATIONS)) {
      bos_red <- bos_karar
      bos_red$action <- "refuse"
      bos_red$refusal_message <- paste0(
        "İstediğiniz özetleme biçimini uygulayamadım. Sayma, toplama ya da ",
        "gruplama biçiminde sorarsanız yanıtlayabilirim."
      )
      return(sonuc_ekle(data[0, , drop = FALSE], 0L, bos_red))
    }

    return(sonuc_ekle(data[0, , drop = FALSE], 0L, bos_karar))
  }

  # D5: filter_expression bilerek YOK SAYILIR. v1'de bu alan
  # `subset(dt, eval(parse(text = expr_str)))` ile çalıştırılıyordu; ifade
  # metni LLM üretimi olduğundan bu, prompt enjeksiyonuyla erişilebilen
  # RCE biçimli bir yoldu.
  # BOŞ DİZİ DÜŞÜRME KAYDI ÜRETMEZ.
  #
  # LLM `filter_expression: []` döndürdüğünde jsonlite bunu `list()` /
  # `character(0)` yapar; `as.character(...)[1]` `NA_character_` üretir ve
  # `nzchar(NA)` R'de TRUE'dur. Sonuç: HİÇ ifade verilmemişken kullanıcıya
  # "çalıştırılabilir ifade düşürüldü" diye bir bozulma bildiriliyordu.
  ifade_dusurmesi <- list()
  ifade <- tryCatch(as.character(filter_instructions$filter_expression),
                    error = function(e) character(0))
  ifade <- ifade[!is.na(ifade) & nzchar(trimws(ifade))]
  if (length(ifade)) {
    ifade_dusurmesi <- list(list(
      leaf = list(column = "filter_expression", values = character(0)),
      reason = "çalıştırılabilir ifade v2 motorunda kabul edilmez"
    ))
    cat("[SMART_FILTER_V2] filter_expression yok sayildi (D5: eval(parse) kaldirildi).\n")
  }

  # --- Faz 4 (§5.4): VARLIK ÇÖZÜMLEME -------------------------------------
  # Filtre planı doğrulandıktan SONRA, derlemeden ÖNCE. Bulanıklık HANGİ
  # DEĞERİN filtreleneceğini çözer, hangi satırın değil; bu yüzden derleyiciye
  # her zaman KANONİK değerler gider. Belirsiz/çözümlenemeyen bir ÖZNE analizi
  # DURDURUR: yanlış bir varlık üzerinden üretilmiş sayı, hiç yanıt
  # vermemekten daha zararlıdır.
  cozumleme <- NULL
  if (exists("pk_entity_resolve_filter_plan", mode = "function")) {
    cozumleme <- tryCatch(
      pk_entity_resolve_filter_plan(
        data = data, filters = filters, query = query,
        chat_history = filter_instructions$chat_history,
        prior_context = filter_instructions$prior_entity_context
      ),
      error = function(e) {
        # KAPALI BAŞARISIZ: çözümleyici hatası "çözümleme yokmuş gibi devam et"
        # ANLAMINA GELMEZ. Geçici bir bağımlılık/yapılandırma hatası, HANGİ
        # DEĞERİN filtreleneceğini sessizce değiştirir (kanonik değer yerine ham
        # LLM değeri) ve kullanıcı bunu göremez. Analiz durdurulur.
        cat(sprintf("[SMART_FILTER_V2] Varlik cozumleme HATASI: %s\n",
                    conditionMessage(e)))
        list(
          action = "halt",
          filters = filters,
          decisions = list(),
          disclosures = character(0),
          message_tr = paste0(
            "Sorunuzdaki proje, kişi ya da masraf yeri adını doğrulayamadım; ",
            "yanlış bir sonuç vermemek için durdum. Lütfen tekrar deneyin."
          )
        )
      }
    )
  }

  if (!is.null(cozumleme)) {
    filters <- cozumleme$filters

    if (identical(cozumleme$action, "halt")) {
      karar <- bos_karar
      karar$action <- "refuse"
      karar$refusal_message <- cozumleme$message_tr
      karar$disclosures <- cozumleme$disclosures
      karar$entity_decisions <- cozumleme$decisions
      karar$matched_rows <- 0L
      return(sonuc_ekle(data[0, , drop = FALSE], 0L, karar))
    }
  }

  derleme <- pk_filter_compile(data, filters, query = query)
  politika <- pk_filter_zero_match_policy(data, filters, derleme, query)

  # Sıfır eşleşme nedeniyle DÜŞÜRÜLEN ikincil sütunlar da köken kaydına girer;
  # böylece Faz 0'ın gözlem hattı bunları kullanıcıya görünen alt bilgide
  # "düşürülen filtre" uyarısı olarak yayımlar.
  sifir_dusurmeleri <- list()
  if (identical(politika$action, "dropped_secondary")) {
    # NEDEN SÜTUNA GÖRE SEÇİLİR: `dropped_columns` iki farklı nedeni birleştirir.
    # Sabit "hiçbir kayıtla eşleşmedi" gerekçesi, yalnızca aynı mantık grubunda
    # olduğu için çıkarılan sütunlar hakkında YANLIŞ bilgi veriyor ve politika
    # katmanının ürettiği ifşa metniyle çelişiyordu.
    yan_hasar_sutunlari <- as.character(politika$group_collateral_columns %||% character(0))
    sifir_dusurmeleri <- lapply(politika$dropped_columns, function(sutun) {
      list(
        leaf = list(column = sutun, values = character(0)),
        reason = if (sutun %in% yan_hasar_sutunlari) {
          "aynı mantık grubunda yer aldığı için uygulanmadı"
        } else {
          "hiçbir kayıtla eşleşmediği için uygulanmadı"
        }
      )
    })
  }

  dusenler <- c(derleme$dropped, ifade_dusurmesi, sifir_dusurmeleri)

  karar <- list(
    action = politika$action,
    refusal_message = politika$refusal_message,
    disclosures = c(
      politika$disclosures,
      if (is.null(cozumleme)) character(0) else cozumleme$disclosures
    ),
    entity_decisions = if (is.null(cozumleme)) list() else cozumleme$decisions,
    dropped = dusenler,
    dropped_columns = politika$dropped_columns,
    noop_columns = derleme$noop_columns,
    primary_column = politika$primary_column,
    # RAPORLANAN FİLTRELER = POLİTİKADAN SONRA GERÇEKTEN KALANLAR.
    #
    # Eskiden burada derleyicinin uyguladığı TÜM yapraklar bildiriliyordu;
    # oysa sıfır eşleşme politikası bir kısmını sonradan DÜŞÜRÜP maskeyi
    # yeniden derliyor. Köken alt bilgisi/telemetri bu yüzden uygulanmamış bir
    # filtreyi uygulanmış gibi gösterebiliyordu.
    applied = .pk_v2_retained_leaves(derleme$groups, politika$dropped_columns),
    groups = derleme$groups
  )

  if (identical(politika$action, "refuse")) {
    karar$matched_rows <- 0L
    return(sonuc_ekle(data[0, , drop = FALSE], 0L, karar))
  }

  maske <- politika$mask
  if (is.null(maske)) maske <- rep(TRUE, nrow(data))
  filtrelenmis <- data[maske, , drop = FALSE]
  eslesen <- nrow(filtrelenmis)
  karar$matched_rows <- eslesen

  cat(sprintf(
    "[SMART_FILTER_V2] Filtre grubu: %d | eslesen satir: %d / %d\n",
    length(derleme$groups), eslesen, nrow(data)
  ))

  # BOŞ DEĞER "TOPLULAŞTIRMA YOK" DEMEKTİR; tanınmayan biçim DEĞİLDİR.
  #
  # Ayrıştırıcı `simplifyVector = FALSE` kullandığı için model `"aggregation": []`
  # ya da `""` döndürdüğünde değer BOŞ LİSTE/BOŞ DİZE olarak gelir. Eski kapı
  # yalnızca `NULL` denetliyordu: boş değer enum denetimine düşüp isteğin
  # TAMAMINI "İstenen özetleme biçimi (`NA`) desteklenmiyor" ile reddediyordu.
  # Doğru davranış, alanın hiç gelmemesiyle AYNI: toplulaştırmasız satır listesi.
  agg <- .pk_v2_agg_token(aggregation)
  if (nzchar(agg) && !agg %in% c("list", "none")) {
    ozet <- .pk_filtre_ozeti(filtrelenmis, filter_instructions, query)
    if (!is.character(ozet)) return(sonuc_ekle(ozet, eslesen, karar))
    karar$action <- "refuse"
    karar$refusal_message <- ozet
    karar$matched_rows <- 0L
    return(sonuc_ekle(data[0, , drop = FALSE], 0L, karar))
  }
  sonuc_ekle(as.data.frame(filtrelenmis), eslesen, karar)
}

# Özetin girdisi yalnızca doğrulanmış çalışma kümesidir.
.pk_filtre_ozeti <- function(filtrelenmis, filter_instructions, query) {
  agg <- .pk_v2_agg_token(filter_instructions$aggregation)
  filters <- filter_instructions$filters
  eslesen <- nrow(filtrelenmis)
  meta <- query$meta %||% query
  adlar <- union(names(filtrelenmis), names(meta$column_meta))
  sayac <- tail(make.unique(c(adlar, "Adet")), 1L)
  group_col <- local({
    ham <- filter_instructions$group_column
    if (is.null(ham)) return(NULL)
    duz <- unlist(ham, use.names = FALSE)
    duz <- as.character(duz)
    duz <- duz[!is.na(duz) & nzchar(trimws(duz))]
    if (length(duz) != 1L) return(NULL)
    if (duz[1] %in% names(filtrelenmis)) return(duz[1])
    trimws(duz[1])
  })

  if (!(agg %in% PK_FILTER_V2_AGGREGATIONS)) {
    return(paste0(
      "İstediğiniz özetleme biçimini uygulayamadım. Sayma, toplama ya da ",
      "gruplama biçiminde sorarsanız yanıtlayabilirim."
    ))
  }

  if (identical(agg, "count")) {
    aciklama <- if (length(filters) > 0) "Filtrelenen Kayıt Sayısı" else "Toplam Kayıt Sayısı"
    ozet <- data.frame(Sonuc = aciklama, Adet = eslesen, stringsAsFactors = FALSE)
    names(ozet)[2] <- sayac
    return(ozet)
  }

  if (identical(agg, "sum")) {
    # TOPLAMA YALNIZCA METADATA'NIN TOPLANABİLİR (additive) İLAN ETTİĞİ
    # ÖLÇÜLERE UYGULANIR.
    #
    # Eskiden her sayısal sütun toplanıyordu; oran, yüzde, birim fiyat,
    # stok/anlık bakiye ve ID benzeri sütunlar da dâhil. Bunların toplamı
    # ANLAMSIZDIR ve model bu sayıyı gerçek bir ölçü gibi aktarır.
    if (length(unlist(filter_instructions$group_column)) && is.null(group_col))
      return("Bu toplam için tek geçerli kırılım belirtin.")
    if (length(meta$grain_columns)) {
      if (!exists("pk_packet_coverage", mode = "function")) return("Kayıt tekilliği doğrulanamadı.")
      kapsama <- pk_packet_coverage(filtrelenmis, meta, grain_only = TRUE)
      if (length(kapsama$grain_missing_columns) || isTRUE(kapsama$duplicate_rows_at_grain > 0L)) {
        return("Kayıt tekilliği doğrulanamadığı için toplam verilmedi.")
      }
    }
    sayisal <- names(filtrelenmis)[vapply(filtrelenmis, is.numeric, logical(1))]
    # Kırılım sütunu aynı sorguda hem anahtar hem ölçü olamaz.
    toplanabilir <- setdiff(.pk_v2_additive_columns(query, sayisal), c(query$pre_aggregated_columns, group_col))
    if (isTRUE(filter_instructions$focus$invalid_primary) || isTRUE(filter_instructions$focus$invalid_measure)) return("İstenen ana ölçü doğrulanamadı.")
    odak <- setdiff(filter_instructions$focus$columns, group_col)
    if (length(odak) && !odak[1] %in% sayisal &&
        (identical(meta$column_meta[[odak[1]]]$role, "measure") || !odak[1] %in% names(filtrelenmis)))
      return("İstenen ana ölçü sayısal değil.")
    istenen <- intersect(odak, sayisal)
    if (length(istenen)) {
      if (!istenen[1] %in% toplanabilir) {
        ret <- "İstenen ana ölçü toplanabilir değil."
        sut <- istenen[1]
        # Yalnız tek, açıkça tanımlı ve satır sınırındaki ölçünün dağılımı güvenlidir.
        if (!is.null(group_col) || length(odak) != 1L || sut %in% query$pre_aggregated_columns ||
            !identical(meta$column_meta[[sut]]$role, "measure") ||
            !exists("pk_row_cap_stage", mode = "function") ||
            !identical(pk_row_cap_stage(filtrelenmis, query_meta = meta)$status, "ok")) return(ret)
        return(tryCatch({
          x <- filtrelenmis[[sut]]
          if (.pk_precision_loss(x)) return(ret)
          spec <- .pk_packet_column_spec(meta, sut)
          olgular <- pk_measure_facts(x, sut, spec, aggregate_blocked = TRUE)
          orta <- Filter(function(o) identical(o$aggregation, "median") && !is.null(o$value), olgular)
          if (length(orta) != 1L) return(ret)
          structure(paste0(ret, " Kayıt sayısı: ", eslesen, ". Geçerli değer sayısı: ", orta[[1]]$n_finite,
                           ". Medyan: ", orta[[1]]$display, "."), kayitlar_korunur = TRUE)
        }, error = function(e) ret))
      }
      toplanabilir <- intersect(istenen, toplanabilir)
    }

    if (!length(toplanabilir)) {
      return(paste0(
        "Bu analizde toplanabilecek bir ölçü tanımlı değil. Oran ya da birim ",
        "değerleri toplamak yanıltıcı olurdu; sayma ya da gruplama ",
        "isteyebilirsiniz."
      ))
    }

    # HİÇ SONLU GÖZLEM YOKKEN SIFIR ÜRETİLMEZ.
    #
    # `sum(x, na.rm = TRUE)` tamamı `NA` olan bir sütun için 0 döner ve bu
    # çerçeve aşağı akışta GÖZLENMİŞ bir toplam gibi kullanılır; kullanıcı
    # gerçek bir sıfır görür. Paket istatistiği sözleşmesi (`PK_FACT_NO_FINITE`)
    # sonlu gözlemi olmayan ölçüyü KULLANILAMAZ sayar; bu yol da aynı
    # sözleşmeye uyar ve `NA` bildirir.
    #
    # `integer64` SÜTUNU `as.numeric()` İLE ÇEVRİLMEZ.
    #
    # `bit64::integer64` bir double içinde saklanır; `is.numeric()` TRUE
    # döner, bu yüzden sütun buraya kadar gelir. Ama `as.numeric()` 2^53
    # üstündeki her değeri en yakın temsil edilebilir double'a YUVARLAR
    # (`9007199254740993` -> `9007199254740992`) ve toplam SESSİZCE yanlış
    # çıkar. `integer64` tipinde `Inf`/`NaN` yoktur; geçerlilik ölçütü
    # yalnızca `is.na()`'dır ve `sum()` bit64'ün kendi yöntemine dağıtılarak
    # kesinliği korur.
    tasma <- FALSE
    topla <- function(sut) {
      if (inherits(sut, "integer64")) {
        gecerli <- sut[!is.na(sut)]
        if (!length(gecerli)) return(sut[NA_integer_])
        toplam <- suppressWarnings(sum(gecerli))
        if (is.na(toplam)) tasma <<- TRUE
        return(toplam)
      }
      ham <- suppressWarnings(as.numeric(sut))
      sonlu <- ham[!is.na(ham) & is.finite(ham)]
      if (!length(sonlu)) return(NA_real_)
      sum(sonlu)
    }
    if (!is.null(group_col)) {
      if (!group_col %in% names(filtrelenmis) || group_col %in% toplanabilir)
        return("İstenen kırılım bu toplam için geçerli değil.")
      if (inherits(filtrelenmis[[group_col]], "POSIXlt")) filtrelenmis[[group_col]] <- as.POSIXct(filtrelenmis[[group_col]])
      dt <- data.table::as.data.table(filtrelenmis[c(group_col, toplanabilir)])
      data.table::setnames(dt, c("grup", paste0("v", seq_along(toplanabilir))))
      # Sayımlar toplamla aynı gruplamada üretilir. Ayrı eşleştirme 64 bit ve
      # tarih-saat anahtarlarında grupları birbirine karıştırabilir.
      hesap <- as.data.frame(dt[, c(lapply(.SD, topla), list(.N), lapply(.SD, function(x) sum(is.finite(x)))), by = "grup"])
      n_olcu <- length(toplanabilir)
      ozet <- hesap[seq_len(n_olcu + 1L)]
      names(ozet) <- c(group_col, toplanabilir)
      attr(ozet, "pk_kind") <- "sum"
      grup_tasma <- tasma
      attr(ozet, "pk_totals") <- lapply(filtrelenmis[toplanabilir], topla)
      if (grup_tasma || any(vapply(ozet[toplanabilir], function(x) any(is.infinite(x)), logical(1))))
        return("Sayısal taşma nedeniyle grup toplamı hesaplanamadı.")
      if (!any(vapply(ozet[toplanabilir], function(x) any(is.finite(x)), logical(1))))
        return("Geçerli gözlem olmadığı için toplam hesaplanamadı.")
      attr(ozet, "pk_rows") <- hesap[[n_olcu + 2L]]
      attr(ozet, "pk_finite") <- stats::setNames(as.list(hesap[n_olcu + 2L + seq_len(n_olcu)]), toplanabilir)
      return(ozet)
    }
    toplamlar <- lapply(filtrelenmis[toplanabilir], topla)
    if (tasma || any(vapply(toplamlar, is.infinite, logical(1)))) return("Sayısal taşma nedeniyle toplam hesaplanamadı.")
    if (all(vapply(toplamlar, function(x) is.na(x) || !is.finite(x), logical(1)))) {
      return("Geçerli gözlem olmadığı için toplam hesaplanamadı.")
    }
    names(toplamlar) <- toplanabilir
    # `check.names = FALSE`: boşluklu ya da Türkçe bir ölçü adını
    # `make.names()` YENİDEN YAZAMAZ; başlık kaynak sütuna eşlenebilir kalır.
    ozet <- as.data.frame(toplamlar, stringsAsFactors = FALSE, check.names = FALSE)
    attr(ozet, "pk_rows") <- eslesen
    attr(ozet, "pk_finite") <- lapply(filtrelenmis[toplanabilir], function(x) sum(is.finite(x)))
    return(ozet)
  }

  if (identical(agg, "group_by")) {
    if (is.null(group_col) || !(as.character(group_col)[1] %in% names(filtrelenmis))) {
      return(paste0(
        "İstediğiniz kırılım bu analizde bulunmuyor. Kırılımı farklı ",
        "biçimde yazarsanız yeniden deneyebilirim."
      ))
    }
    dt <- data.table::data.table(deger = filtrelenmis[[group_col]])
    sayimlar <- as.data.frame(dt[, .N, by = "deger"])
    names(sayimlar) <- c(group_col, sayac)
    return(sayimlar)
  }
}
