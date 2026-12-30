# ==============================================================================
# Dosya Yolu: R/helpers_pk_provenance.R
# Açıklama: Proje ve Kaynak Analizi için tipli bozulma (degradation) durumları,
#           kullanıcıya görünen kaynak/köken alt bilgisi ("Kaynakça" üslubunda)
#           ve istek kapsamlı alt bilgi saklama/iliştirme yardımcıları.
#
# Sözleşme:
#   * Alt bilgi R tarafından üretilir; modele asla yazdırılmaz.
#   * Alt bilgi KULLANICININ YETKİLİ POPÜLASYONUNDAN başlar. RLS ÖNCESİ satır
#     sayısı buraya, ek dosyalara veya modele giden pakete ASLA yazılmaz; o
#     değer yalnızca erişimi kısıtlı sunucu telemetrisinde tutulur. Aksi hâlde
#     kullanıcı, yetkisi dışındaki satır sayısını öğrenir ve bu bilgi sorgular
#     arasında sondalanarak göremeyeceği veri haritalanabilir.
#   * Her bozulma (zaman aşımı, düşen filtre, hata) kullanıcının OKUDUĞU yanıta
#     çıkar; yalnızca sunucu logunda kalması yeterli değildir.
#
# Bu dosya saftır: Shiny/reactive/DB/ağ bağımlılığı yoktur. İstek kapsamlı
# saklama fonksiyonları yalnızca kendilerine verilen ortam nesnesi üzerinde
# çalışır (test edilebilirlik için).
# ==============================================================================

# Filtre çıkarım adımının tipli sonuç durumları (D9).
# Bugün v1'de zaman aşımı, hata, bozuk yanıt ve "gerçekten filtre gerekmiyordu"
# aynı değeri döndürüyor; bu ayrım tam olarak o körlüğü kaldırmak içindir.
PK_FILTER_STATUS <- c(
  "ok_no_filter",   # LLM çalıştı, meşru biçimde filtre üretmedi
  "ok_filtered",    # LLM çalıştı, geçerli filtre üretti
  "timeout",        # LLM çağrısı zaman aşımına uğradı
  "error",          # LLM çağrısı hata verdi
  "malformed",      # Yanıt geldi ama çözümlenebilir/geçerli değildi
  "stopped",        # Kullanıcı işlemi durdurdu
  "disabled",       # Sorgu tanımında AI filtreleme kapalı (disable_ai_filters)
  "not_reached"     # Analiz filtre aşamasına hiç gelmedi (ör. yetki sonrası 0 satır)
)

pk_filter_status_valid <- function(status) {
  is.character(status) && length(status) == 1L && !is.na(status) && status %in% PK_FILTER_STATUS
}

pk_filter_status_normalize <- function(status) {
  if (pk_filter_status_valid(status)) status else "error"
}

# Kullanıcının filtresinin gerçekten uygulanmadığı, ancak sessizce
# "filtre gerekmiyordu" gibi görünen durumlar. Bunlar yanıtta AÇIKÇA belirtilir.
pk_filter_status_is_degraded <- function(status) {
  pk_filter_status_normalize(status) %in% c("timeout", "error", "malformed")
}

# Bozulma kodlarının Türkçe, kullanıcıya görünen karşılıkları.
# Filtre durumu sonucun kapsamını söylemez: v2, bozuk filtrede analiz yapmaz.
.pk_degradation_messages <- list(
  filter_timeout = "Sorunuzdaki kısıtı belirleme adımı zaman aşımına uğradı; kısıt uygulanamadı.",
  filter_error = "Sorunuzdaki kısıt belirlenirken bir hata oluştu; kısıt uygulanamadı.",
  filter_malformed = "Sorunuzdaki kısıt net biçimde belirlenemedi; kısıt uygulanamadı."
)

#' Filtre durumundan kullanıcıya görünen bozulma kaydı üret
#'
#' @return Bozulma yoksa boş liste; varsa `list(list(code=, message=))`.
pk_degradations_from_filter_status <- function(status) {
  status <- pk_filter_status_normalize(status)
  if (!pk_filter_status_is_degraded(status)) return(list())

  code <- switch(
    status,
    timeout   = "filter_timeout",
    error     = "filter_error",
    malformed = "filter_malformed",
    "filter_error"
  )

  list(list(code = code, message = .pk_degradation_messages[[code]]))
}

# Türkçe binlik ayraçlı sayı biçimi (12405 -> "12.405"). Bilimsel gösterim yok.
.pk_format_count <- function(n) {
  if (is.null(n) || length(n) != 1L) return("?")
  num <- suppressWarnings(as.numeric(n))
  if (is.na(num) || !is.finite(num)) return("?")

  # Binlik ayracı ELLE eklenir. format()/formatC() Türkçe binlik ayracı "."
  # ile varsayılan ondalık ayracı "." çakıştığında uyarı üretir (katı test
  # paketi uyarıyı hata sayar) ve davranışları getOption("OutDec") yerel
  # ayarına bağlıdır. Bu biçimde çıktı yerelden bağımsızdır ve bilimsel
  # gösterim hiçbir koşulda oluşmaz (§5.7 / D19).
  # TAMSAYIYA ÇEVİRME YAPILMAZ. 2147483647'den büyük bir sayım `as.integer()`
  # içinde `NA_integer_` + uyarı üretir; ardından `if (NA < 0L)` "missing value
  # where TRUE/FALSE needed" hatası verir. `pk_build_provenance_footer()` bu
  # yolu tryCatch olmadan çağırdığı için BÜYÜK bir satır sayısı TÜM alt bilgi
  # kurulumunu düşürürdü. Değer yalnızca biçimlendirilir; tamsayı gerekmez.
  x <- round(num)
  duz <- sprintf("%.0f", abs(x))
  grouped <- gsub("(?<=[0-9])(?=([0-9]{3})+$)", ".", duz, perl = TRUE)

  if (x < 0) paste0("-", grouped) else grouped
}

# Alt bilgiye giren serbest metinleri (LLM/kullanıcı kaynaklı filtre değerleri
# dâhil) tek satıra indirger, markdown yapısını bozabilecek karakterleri
# etkisizleştirir ve uzunluğu sınırlar. Ham HTML kaçışı ayrıca merkezî
# markdown güvenlik sınırında yapılır; burada amaç yapısal bozulmayı önlemektir.
.pk_footer_sanitize <- function(x, max_chars = 120L, duz = FALSE) {
  if (is.null(x) || length(x) == 0L) return("")

  txt <- enc2utf8(as.character(x)[1])
  if (is.na(txt)) return("")

  txt <- gsub("[\r\n\t]+", " ", txt)
  if (!duz) txt <- gsub("[`|]", " ", txt)
  txt <- gsub("[[:space:]]+", " ", txt)
  txt <- trimws(txt)

  if (nchar(txt) > max_chars) {
    txt <- paste0(substr(txt, 1L, max_chars), "…")
  }

  if (duz) txt <- stringi::stri_replace_all_fixed(txt, c("&", "<", ">"),
    c("&amp;", "&lt;", "&gt;"), vectorize_all = FALSE)
  if (!duz) return(txt)
  # Ters bölü önce kaçırılır.
  ozel <- c("\\", "`", "*", "_", "{", "}", "[", "]", "(", ")", "<", ">", "!", "|")
  stringi::stri_replace_all_fixed(txt, ozel, paste0("\\", ozel), vectorize_all = FALSE)
}

# Tek filtrenin okunur hâli. Bilinmeyen işlem ANLAMI UYDURULMADAN, işlem adıyla
# yazılır; "eşleşme" demek dışlayan bir filtreyi tersine çevirirdi.
.pk_footer_filter_text <- function(f) {
  col <- .pk_footer_sanitize(f$column %||% "?", 60L)
  # `[[` (kısmi eşleşme YOK): v2 yaprakları `values`, v1 filtreleri `value` taşır.
  op <- .pk_footer_sanitize(f$operation %||% "exact_match", 40L)
  deger <- as.character((f[["values"]] %||% f[["value"]]) %||% "")
  if (is.null(f[["values"]])) deger <- deger[1]
  if (length(deger) > 1L) {
    sayi <- if (all(nzchar(deger) & !stringi::stri_detect_charclass(sub("-", "", deger, fixed = TRUE), "[^0-9]")) && any(nchar(deger) >= 16L)) {
      suppressWarnings(bit64::as.integer64(deger))
    } else suppressWarnings(as.numeric(deger))
    if (!all(is.finite(sayi))) {
      # Tarih sınırı motorla aynı sırada karşılaştırılır.
      saat <- if (op %in% c("less_than", "less_or_equal", "to", "max")) "23:59:59" else "00:00:00"
      zaman <- try(as.POSIXct(ifelse(nchar(deger) == 10L, paste(deger, saat), deger), tz = "UTC"), silent = TRUE)
      sayi <- if (inherits(zaman, "try-error")) NA_real_ else as.numeric(zaman)
    }
    if (all(is.finite(sayi))) {
      if (op %in% c("greater_than", "greater_or_equal", "from", "min")) deger <- deger[if (inherits(sayi, "integer64")) bit64::order(sayi)[1] else which.min(sayi)]
      if (op %in% c("less_than", "less_or_equal", "to", "max")) deger <- deger[if (inherits(sayi, "integer64")) bit64::order(sayi, decreasing = TRUE)[1] else which.max(sayi)]
    }
  }
  val <- .pk_footer_sanitize(
    paste(deger, collapse =
      if (op %in% c("contains", "not_contains", "starts_with")) "\" veya \"" else ", "), 80L
  )
  switch(
    op,
    exact_match = , equals = , `in` = sprintf("%s: %s", col, val),
    not_equals = , exclude = , not_in = sprintf("%s: %s hariç", col, val),
    contains = sprintf("%s \"%s\" içerir", col, val),
    not_contains = sprintf("%s \"%s\" içermez", col, val),
    starts_with = sprintf("%s \"%s\" ile başlar", col, val),
    greater_than = sprintf("%s > %s", col, val),
    less_than = sprintf("%s < %s", col, val),
    greater_or_equal = , from = , min = sprintf("%s \u2265 %s", col, val),
    less_or_equal = , to = , max = sprintf("%s \u2264 %s", col, val),
    sprintf("%s: %s (%s)", col, val, op)
  )
}

# Uygulanan filtrelerin okunur özeti; söylenecek bir şey yoksa `NULL`.
.pk_footer_filter_line <- function(provenance) {
  status <- pk_filter_status_normalize(provenance$filter_status)
  filters <- provenance$filters %||% list()

  if (identical(status, "disabled")) {
    return("Yalnızca yetki filtresi uygulandı; bu analizde soruya göre daraltma kapalıdır.")
  }
  if (identical(status, "stopped")) return("İptal edildi; analiz tamamlanmadı.")
  # "Filtre yok" denmez: adım hiç çalışmadı (kayıt satırı zaten sıfırı gösterir).
  if (identical(status, "not_reached")) return(NULL)
  # Uygulanamayan kısıtın nedeni bozulma notunda yazılır; burada yinelenmez.
  if (pk_filter_status_is_degraded(status)) {
    if (length(provenance$degradations %||% list())) return(NULL)
    return(.pk_degradation_messages[[paste0("filter_", status)]])
  }
  if (length(filters) == 0L) return("Filtre uygulanmadı.")

  paste0(
    "Filtre: ",
    paste(vapply(filters, .pk_footer_filter_text, character(1)), collapse = " · ")
  )
}

# Kayıt sayısı. Başlangıç noktası DAİMA yetkili popülasyondur.
.pk_footer_row_line <- function(provenance) {
  authorized <- provenance$authorized_rows
  filtered <- provenance$filtered_rows

  if (is.null(authorized)) return(NULL)

  # 32-BİT TAŞMASI OLMADAN KARŞILAŞTIR. `as.integer()` 2147483647 üstündeki her
  # değer için uyarıyla `NA_integer_` üretir; `identical(NA, NA)` TRUE olduğu
  # için 3e9 yetkili / 1e9 filtreli bir analizde alt bilgi "filtre sonrası"
  # sayısını DÜŞÜRÜP kullanıcıya filtresiz satır sayısını gösteriyordu. Katı
  # test paketi ayrıca uyarıları hata sayar.
  yetkili_sayi <- suppressWarnings(as.numeric(authorized)[1])
  filtre_sayi <- suppressWarnings(as.numeric(filtered)[1])
  if (is.null(filtered) || isTRUE(filtre_sayi == yetkili_sayi)) {
    return(sprintf("yetkiniz dâhilinde %s kayıt", .pk_format_count(authorized)))
  }

  sprintf(
    "yetkiniz dâhilindeki %s kayıttan %s kayıt",
    .pk_format_count(authorized),
    .pk_format_count(filtered)
  )
}

# Ek (attachment) satırı: dosya adı, satır x sütun ve (varsa) oturum kapsamlı
# indirme bağlantısı. Reddedilen dışa aktarım da GÖRÜNÜR olmalıdır; sessizce
# kırpılmış bir dosya "eksiksiz" gibi sunulmaz (§5.9 madde 6).
.pk_footer_attachment_line <- function(attachment) {
  if (!is.list(attachment)) return(NULL)

  if (identical(attachment$status, "refused") || identical(attachment$status, "failed")) {
    msg <- .pk_footer_sanitize(attachment$message %||% "", 300L)
    if (!nzchar(msg)) return(NULL)
    return(sprintf("Ek dosya üretilmedi: %s", msg))
  }

  dosyalar <- attachment$files %||% list()
  if (!length(dosyalar)) return(NULL)

  # MARKDOWN BAĞLANTISI ERKEN KAPANMAMALIDIR.
  #
  # `.pk_footer_sanitize()` yalnızca ters tırnak ve boru işaretini temizler;
  # `[`, `]`, `(`, `)` geçer. Ek adında bir `]` ya da URL'de bir `)` bulunduğunda
  # bağlantı erken kapanıyor, kullanıcı ham işaretleme görüyor ve indirme
  # bağlantısı KULLANILAMAZ hâle geliyordu.
  parcalar <- vapply(dosyalar, function(d) {
    ad <- .pk_footer_sanitize(d$name %||% "", 80L)
    olcu <- sprintf("%s satır × %s sütun", .pk_format_count(d$rows), .pk_format_count(d$cols))
    if (is.null(d$url) || !nzchar(as.character(d$url)[1])) {
      return(sprintf("%s (%s)", ad, olcu))
    }
    # Bağlantı metninde `[`/`]` kaçırılır; URL'de `(`/`)` yüzde kodlanır.
    ad_kacisli <- gsub("([\\[\\]])", "\\\\\\1", ad, perl = TRUE)
    url_kodlu <- gsub(")", "%29",
                      gsub("(", "%28", as.character(d$url)[1], fixed = TRUE),
                      fixed = TRUE)
    sprintf("[%s](%s) (%s)", ad_kacisli, url_kodlu, olcu)
  }, character(1))

  sprintf("Ek dosya: %s", paste(parcalar, collapse = " · "))
}

#' Kullanıcıya görünen köken (provenance) alt bilgisini üret
#'
#' @param provenance `list(query_id=, query_name=, filter_status=, filters=,
#'   authorized_rows=, filtered_rows=, degradations=)`
#' @return Markdown metni; üretilemezse "" döner.
pk_build_provenance_footer <- function(provenance) {
  if (!is.list(provenance) || length(provenance) == 0L) return("")

  # HİÇBİR VERİ OKUNMADIYSA KAYNAK DA YOKTUR: netleştirme sorusu ya da erken ret,
  # çalıştırılmamış bir sorguyu cevabın kaynağı gibi göstermez. Yetkili sıfır
  # kayıt (`BosSonuc`) ise okunmuş bir sonuçtur ve kaynağı yazılır.
  if (identical(provenance$filter_status, "not_reached") &&
      !identical(provenance$outcome, "BosSonuc") &&
      !length(provenance$degradations) && !is.list(provenance$attachment)) {
    return("")
  }

  # Güvenlik ağı: RLS öncesi sayım kazara eklenmiş olsa bile alt bilgiye
  # asla yazılmaz. Bu alan yalnızca kısıtlı telemetride yaşar.
  # SORGU KİMLİĞİ kullanıcıya bir şey anlatmaz; yalnızca ad yoksa yazılır.
  # Kimlik telemetride ve Excel bilgi sayfasında durur.
  kaynak <- .pk_footer_sanitize(provenance$query_name %||% "", 120L)
  if (!nzchar(kaynak)) kaynak <- .pk_footer_sanitize(provenance$query_id %||% "", 40L)
  kaynak <- c(if (nzchar(kaynak)) kaynak, .pk_footer_row_line(provenance))

  # Soru önceki cevapla tamamlandıysa kullanıcı nasıl anlaşıldığını görür.
  soru <- .pk_footer_sanitize(provenance$answered_question, 400L, duz = TRUE)
  lines <- c(
    if (length(kaynak)) paste(kaynak, collapse = " · "),
    if (nzchar(soru)) paste0("Cevaplanan soru: ", soru),
    .pk_footer_filter_line(provenance)
  )
  if (identical(provenance$engine, "v1") && identical(provenance$outcome, "Basarili") &&
      pk_filter_status_is_degraded(provenance$filter_status) &&
      isTRUE(provenance$authorized_rows == provenance$filtered_rows) &&
      isTRUE(provenance$filtered_rows > 0) && !length(provenance$filters)) {
    lines <- c(lines, "Analiz yetkiniz dâhilindeki tüm satırlar üzerinden yapıldı.")
  }

  lines <- c(lines, .pk_footer_attachment_line(provenance$attachment))

  for (d in provenance$degradations %||% list()) {
    msg <- .pk_footer_sanitize(d$message %||% "", 400L, duz = TRUE)
    if (nzchar(msg)) lines <- c(lines, paste0("Not: ", msg))
  }

  if (length(lines) == 0L) return("")

  paste0(
    "\n\n---\n",
    "**Analiz Kaynağı**\n",
    paste(lines, collapse = "\n"),
    "\n"
  )
}

# İstek kapsamlı alt bilgi saklama ------------------------------------------
#
# Alt bilgi, PK modülü LLM'den ÖNCE döndüğü anda bilinir; yanıt metnine ise
# akış sonlandırmasında iliştirilir. Arada tutulacak küçük bir yuvaya ihtiyaç
# vardır. Yuva her istekte temizlendiği ve okunduğunda tüketildiği için bayat
# bir alt bilgi bir sonraki yanıta yapışamaz.

.pk_provenance_slot <- "pk_provenance_pending"

# session$userData yerine doğrudan verilen ortam nesnesiyle çalışır; böylece
# testler sahte bir ortam geçirebilir.
.pk_provenance_store <- function(session) {
  if (is.null(session)) return(NULL)
  ud <- tryCatch(session$userData, error = function(e) NULL)
  if (is.null(ud)) return(NULL)
  ud
}

.pk_provenance_request_slot <- "pk_provenance_request_id"
.pk_provenance_done_slot <- "pk_provenance_decorated_ids"

#' Yeni istek başlat: bekleyen alt bilgiyi temizle ve aktif istek kimliğini yaz
#'
#' Her istek başında çağrıldığı için bayat bir alt bilgi bir sonraki yanıta
#' yapışamaz. Geç tamamlanan eski bir istek alt bilgisini kaybedebilir; bu
#' bilinçli bir ödünleşimdir - eksik alt bilgi güvenlidir, YANLIŞ alt bilgi
#' değildir.
pk_provenance_clear <- function(session, request_id = NULL) {
  store <- .pk_provenance_store(session)
  if (is.null(store)) return(invisible(FALSE))

  tryCatch({
    eski <- store[[.pk_provenance_slot]]
    if (is.list(eski$artifact)) try(mergen_pk_cleanup_worker_artifact(eski$artifact), silent = TRUE)
    store[[.pk_provenance_slot]] <- NULL
    store[[.pk_provenance_request_slot]] <- if (is.null(request_id)) {
      NULL
    } else {
      as.character(request_id)[1]
    }
    invisible(TRUE)
  }, error = function(e) invisible(FALSE))
}

#' Aktif istek kimliğini oku (telemetri korelasyonu ve bayatlık koruması için)
pk_provenance_current_request_id <- function(session) {
  store <- .pk_provenance_store(session)
  if (is.null(store)) return(NULL)

  tryCatch(store[[.pk_provenance_request_slot]], error = function(e) NULL)
}

#' Alt bilgiyi istek kapsamlı olarak sakla
#'
#' Faz 2: alt bilginin yanında, §5.11 sayısal köken doğrulaması için
#' yapılandırılmış olgular ve `block` kipinde gösterilecek deterministik yedek
#' metin de saklanabilir. Alanlar OPSİYONELDİR; verilmezse davranış Faz 0 ile
#' aynıdır.
pk_provenance_stash <- function(session, footer, request_id = NULL,
                                facts = NULL, fallback_text = NULL,
                                query_id = NULL, mode = NULL, filters = NULL) {
  store <- .pk_provenance_store(session)
  if (is.null(store)) return(invisible(FALSE))

  # OLGU TAŞIYAN KAYIT ALT BİLGİSİZ DE SAKLANIR.
  #
  # Alt bilgi kurulamadığında (ör. `pk_build_provenance_footer()` boş döndü)
  # kayıt hiç saklanmıyordu; böylece §5.11 sayısal köken doğrulaması da HİÇ
  # çalışmıyor ve model düzyazısı DOĞRULANMADAN yayımlanıyordu. Olgu varsa
  # kayıt saklanır ve `pk_provenance_decorate()` doğrulamayı yine uygular.
  alt_bilgi <- if (is.null(footer)) "" else as.character(footer)[1]
  if (is.na(alt_bilgi)) alt_bilgi <- ""
  if (!nzchar(alt_bilgi) && is.null(facts)) return(invisible(FALSE))

  # BAYAT İSTEK KORUMASI: yuva tektir. B isteği olgularını koyduktan sonra
  # geç biten A isteği yazarsa B'nin sayısal doğrulaması, R'ye ait tablosu,
  # eki ve alt bilgisi kaybolurdu; `pk_provenance_take()` içindeki kimlik
  # denetimi ezilmiş kaydı GERİ GETİREMEZ.
  aktif <- store[[.pk_provenance_request_slot]]
  if (!is.null(request_id) && !is.null(aktif) &&
      !identical(as.character(request_id)[1], as.character(aktif)[1])) {
    return(invisible(FALSE))
  }

  # KİMLİKSİZ KAYIT YAZILMAZ. `request_id = NULL` saklanınca
  # `pk_provenance_take()` sahiplik denetimi HİÇ çalışmıyordu (denetim yalnızca
  # `pending$request_id` doluyken uygulanır): kimliğini kaybeden bir üretim
  # yolu, BAŞKA bir istek etkinken bekleyen kaydı EZEBİLİYOR ve yanlış yanıt
  # alt bilgiyi/olguları/eki tüketebiliyordu. Kimlik verilmediyse o an ETKİN
  # istek kimliği kullanılır; o da yoksa kayıt YAZILMAZ (kapalı başarısızlık).
  kimlik <- if (!is.null(request_id)) as.character(request_id)[1] else {
    if (is.null(aktif)) NULL else as.character(aktif)[1]
  }
  if (is.null(kimlik) || is.na(kimlik) || !nzchar(kimlik)) {
    return(invisible(FALSE))
  }

  kapsam <- if (length(filters)) try(.pk_scope_filter(filters), silent = TRUE)
  if (inherits(kapsam, "try-error")) kapsam <- NA_character_
  tryCatch({
    store[[.pk_provenance_slot]] <- list(
      footer = alt_bilgi,
      scope_filter = kapsam,
      scope_dropped = attr(filters, "dropped", exact = TRUE),
      request_id = kimlik,
      facts = facts,
      fallback_text = fallback_text,
      query_id = query_id,
      mode = mode
    )
    invisible(TRUE)
  }, error = function(e) invisible(FALSE))
}

#' Bekleyen alt bilgiyi al ve yuvayı tüket
#'
#' `request_id` verilirse ve saklanan kimlikle uyuşmazsa alt bilgi
#' İLİŞTİRİLMEZ (yanlış yanıta yapışmaktansa hiç görünmemesi yeğlenir).
#'
#' @param full `TRUE` ise yalnızca alt bilgi metni değil, saklanan kaydın
#'   tamamı (olgular ve yedek metin dâhil) döner.
pk_provenance_take <- function(session, request_id = NULL, full = FALSE) {
  store <- .pk_provenance_store(session)
  if (is.null(store)) return(NULL)

  pending <- tryCatch(store[[.pk_provenance_slot]], error = function(e) NULL)
  if (is.null(pending) || !is.list(pending)) return(NULL)

  # Kimlik ÖNCE karşılaştırılır: uyuşmayan bayat bir tamamlama, yuvayı
  # tüketerek YENİ isteğin kaydını silmemelidir.
  #
  # KİMLİKSİZ ÇAĞRI DA REDDEDİLİR. Eski davranışta muhafız YALNIZCA çağıran
  # `request_id` verdiğinde çalışıyordu; kimliksiz bir tamamlama yolu (eş
  # zamanlı olmayan yanıt işleyicisi, benzetilmiş akış, hata temizliği) o an
  # bekleyen HANGİ kayıt varsa onu tüketiyordu. A isteği B'den sonra bittiğinde
  # A, B'nin olgularına göre doğrulanıyor ve B'nin alt bilgisini/ekini alıyor;
  # B ise kaydını kaybediyordu. Kayıt bir isteğe AİTSE, sahibini kanıtlamayan
  # çağrı onu ne okuyabilir ne de silebilir.
  if (!is.null(pending$request_id) &&
      (is.null(request_id) ||
       !identical(as.character(request_id)[1], pending$request_id))) {
    return(NULL)
  }

  tryCatch(store[[.pk_provenance_slot]] <- NULL, error = function(e) NULL)

  if (isTRUE(full)) return(pending)
  if (is.list(pending$artifact)) try(mergen_pk_cleanup_worker_artifact(pending$artifact), silent = TRUE)
  pending$footer
}

#' Nihai yanıt metnine bekleyen alt bilgiyi iliştir
#'
#' İdempotentlik MODEL METNİNE DEĞİL, istek kimliğine bağlıdır: eskiden metinde
#' `**Analiz Kaynağı**` başlığını görmek dekorasyonu tamamen atlatıyordu, yani
#' modelin (ya da bir veri değerinin yönlendirmesiyle) o başlığı yazması
#' doğrulanmamış düzyazıyı çözülmemiş yuva jetonlarıyla birlikte geçirir, R'ye ait
#' bloğu ve alt bilgiyi düşürürdü.
#'
# BLOCK KİPİ DETERMİNİSTİK REDDETME METNİ (TEK SAHİP).
#
# Sabittir; `helpers_pk_provenance.R` fonksiyon bütçesinin tavanındadır ve bu
# metin için ayrı bir fonksiyon eklenmez. `helpers_pk_provenance_peek.R` de
# aynı sabiti kullanır, böylece iki yol zamanla ayrışamaz.
PK_PROVENANCE_BLOCK_REFUSAL_TR <- paste0(
  "\U000026A0\U0000FE0F", " **Yanıt doğrulanamadı:** Sayısal iddialar analiz ",
  "verisine karşı doğrulanamadığı için yanıt gösterilmiyor. Lütfen ",
  "sorunuzu yeniden gönderin."
)

# `warn` KİPİ DETERMİNİSTİK DEGRADASYON NOTU (TEK SAHİP).
#
# `block` kipi yanıtı hiç yayımlamaz; `warn` kipi ise yayımlar ama doğrulama
# işaretlerini göstermek ZORUNDADIR. Doğrulayıcı çöktüğünde istek kapsamlı
# bekleyen köken kaydı zaten TÜKENMİŞ olur: ne alt bilgi ne de görünür uyarı
# işaretleri üretilebilir ve kullanıcı doğrulanmamış sayıları hiçbir uyarı
# görmeden okuyup DUYUYORDU. Bu not o sözleşme boşluğunu kapatır; metin
# sabittir, böylece her yol (akış, akış-dışı, benzetimli) aynı ifadeyi kullanır.
PK_PROVENANCE_WARN_DEGRADED_TR <- paste0(
  "\n\n", "\U000026A0\U0000FE0F", " **Kaynak doğrulaması yapılamadı:** ",
  "Yukarıdaki sayısal ifadeler analiz verisine karşı doğrulanamadı. ",
  "Kritik kararlar için lütfen kaynak veriyi kontrol edin."
)

#' Hiçbir koşulda hata fırlatmaz; başarısızlıkta metin değişmeden döner.
pk_provenance_decorate <- function(text, session, request_id = NULL, validation_callback = NULL) {
  # KAYIT TÜKETİLDİKTEN SONRAKİ HER HATA İÇİN GÜVENLİ GERİ DÜŞME.
  #
  # Dıştaki hata yakalayıcı, kaydı TÜKETTİKTEN SONRA
  # oluşan bir hatada da ham model metnini döndürüyordu. `block` kipinde bu,
  # doğrulanmamış düzyazının kullanıcıya gitmesi demektir ve kayıt tüketildiği
  # için yeniden denemek de mümkün değildir. Bu yüzden tüketilen kaydın
  # deterministik yedek metni burada tutulur ve hata hâlinde O kullanılır.
  guvenli_yedek <- NULL
  # `block` kipinde ham metnin ASLA teslim edilmemesi için kipin kendisi de
  # kayıt tüketildiği anda hatırlanır; `fallback_text` beyan edilmemiş olabilir.
  blok_kipi <- FALSE
  blok_alt_bilgi <- ""
  # ÇÖZÜMLENMEDEN DÖNEN HER YOL YUVA JETONUNU NÖTRLER: kaydı daha yeni bir istek
  # temizlemişse bayat akış sonlandırması ham `{{fact:...}}` metnini gösterirdi.
  # Yalnızca `fact` önekli biçimlere dokunulur; PK dışı metin DEĞİŞMEZ.
  notr_metin <- if (exists("pk_fact_reference_neutralize", mode = "function", inherits = TRUE)) {
    pk_fact_reference_neutralize(text)
  } else {
    text
  }

  # Doğrulama sonucu üç durumludur ve tek kez bildirilir: TRUE yalnız başarılı,
  # bozulmasız doğrulama ya da doğrulanacak iddia olmadığında. Geri çağrı
  # hatası sonucu değiştirmez; bildirilmeden dönen yol sarmalayıcıda
  # doğrulanmamış sayılır. İlk belirlenen sonuç çıkışta bir kez iletilir.
  dogrulama <- NA
  on.exit(if (!is.na(dogrulama) && is.function(validation_callback))
    try(validation_callback(isTRUE(dogrulama)), silent = TRUE), add = TRUE)

  tryCatch({
    pending <- pk_provenance_take(session, request_id = request_id, full = TRUE)
    if (is.null(pending) || !is.list(pending)) return(notr_metin)

    # `block` kipinde TÜKETİLMİŞ kayıt için güvenli geri düşme metni hazırlanır.
    if (identical(as.character(pending$mode %||% "")[1], "block")) {
      blok_kipi <- TRUE
      alt <- as.character(pending$footer %||% "")[1]
      blok_alt_bilgi <- if (is.na(alt)) "" else alt
      yedek <- as.character(pending$fallback_text %||% "")[1]
      if (!is.na(yedek) && nzchar(yedek)) {
        guvenli_yedek <- paste0(yedek, blok_alt_bilgi)
      }
    }

    footer <- as.character(pending$footer %||% "")[1]
    if (is.na(footer)) footer <- ""
    # ALT BİLGİSİZ AMA OLGULU KAYIT DA DOĞRULANIR: erken dönüş yalnızca
    # gerçekten yapılacak iş kalmadığında (ne alt bilgi ne olgu) geçerlidir.
    if (!nzchar(footer) && is.null(pending$facts)) {
      dogrulama <- TRUE
      return(notr_metin)
    }

    base_txt <- if (is.null(text) || length(text) == 0L) "" else as.character(text)[1]
    if (is.na(base_txt)) base_txt <- ""
    # OLGUSUZ KAYIT (v1 yolu ya da kurulamayan v2 paketi) doğrulanmaz; yine de
    # `fact` önekli bir yuva jetonu otoriter alt bilginin yanında HAM kalmaz.
    if (is.null(pending$facts) &&
        exists("pk_fact_reference_neutralize", mode = "function", inherits = TRUE)) {
      base_txt <- pk_fact_reference_neutralize(base_txt)
    }

    # Bant dışı idempotentlik: aynı istek ikinci kez dekore edilmez.
    store <- .pk_provenance_store(session)
    kimlik <- as.character(request_id %||% pending$request_id %||% "")[1]
    if (is.environment(store) && nzchar(kimlik)) {
      bitenler <- as.character(store[[.pk_provenance_done_slot]] %||% character(0))
      if (kimlik %in% bitenler) {
        dogrulama <- FALSE
        # AYNI İSTEK İÇİN İKİNCİ KAYIT TÜKETİLDİĞİNDE HAM METİN DÖNDÜRÜLMEZ.
        #
        # Kayıt yukarıda zaten TÜKETİLDİ (geri konulamaz). Eskiden bu dal ham
        # `text` döndürüyordu: `block` kipinde kullanıcıya DOĞRULANMAMIŞ,
        # çözülmemiş yuva jetonları duran ve alt bilgisi olmayan bir metin
        # gidiyordu. Deterministik yedek varsa O kullanılır.
        if (!is.null(guvenli_yedek)) return(guvenli_yedek)
        # `fallback_text` BEYAN EDİLMEMİŞSE DE BLOCK KİPİ AÇIK BAŞARISIZ OLAMAZ.
        #
        # Dıştaki hata yolu bu kuralı zaten uyguluyordu; idempotentlik dalı
        # ise yedek metin yoksa ham `text` döndürerek AYNI sızıntıyı geri
        # getiriyordu. Kayıt tüketildiği için doğrulama yeniden çalıştırılamaz;
        # tek güvenli çıktı deterministik reddetmedir.
        if (isTRUE(blok_kipi)) {
          return(paste0(PK_PROVENANCE_BLOCK_REFUSAL_TR, blok_alt_bilgi))
        }
        return(notr_metin)
      }
      store[[.pk_provenance_done_slot]] <- utils::tail(unique(c(bitenler, kimlik)), 20L)
    }

    # §5.11: Anlamsal olgu yuvaları KANONİK değerlerle doldurulur; çözülemeyen
    # bir yuva hiçbir değer basmaz. Olgu saklanmamışsa (v1 yolu) bu adım
    # tamamen atlanır.
    #
    # KAPALI BAŞARISIZLIK: doğrulama kendi içinde hata verse bile
    # `pk_numeric_provenance_apply()` deterministik yedek metni döndürür
    # (bkz. helpers_pk_numeric_provenance.R). Bekleyen kayıt zaten
    # tüketildiği için dıştaki tryCatch'e düşüp ham model metnini döndürmek,
    # `block` kipinde bile doğrulanmamış düzyazıyı göstermek olurdu.
    if (!is.null(pending$facts) &&
        exists("pk_numeric_provenance_apply", mode = "function", inherits = TRUE)) {
      sonuc <- pk_numeric_provenance_apply(
        base_txt, pending$facts, mode = pending$mode,
        fallback_text = pending$fallback_text
      )
      dogrulama <- !isTRUE(sonuc$blocked) && !isTRUE(sonuc$degraded)
      base_txt <- sonuc$text
      if (exists("pk_numeric_provenance_report", mode = "function", inherits = TRUE)) {
        try(pk_numeric_provenance_report(sonuc, pending$query_id), silent = TRUE)
      }
    }

    # Model metni kapatılmamış bir kod bloğuyla bitiyorsa, R'ye ait tablo/ek/alt
    # bilgi o bloğun İÇİNE düşer ve indirme bağlantısı tıklanamaz hâle gelir.
    if (exists("pk_compose_close_markdown", mode = "function", inherits = TRUE)) {
      base_txt <- pk_compose_close_markdown(base_txt)
    }

    # Olgusuz kayıt (v1) doğrulanacak sayısal iddia taşımaz; olgu var ama
    # doğrulayıcı yoksa doğrulama yapılmamıştır.
    if (is.na(dogrulama)) dogrulama <- is.null(pending$facts)
    sonuc_metin <- paste0(base_txt, footer)
    # Yalnız aynı isteğin teslim edilen yanıtına bağla. Künye metni kanıt değildir.
    if (nzchar(kimlik) && exists(".pk_select_state_read", mode = "function")) try({
      durum <- .pk_select_state_read(session)
      for (k in names(durum)) {
        kapsam <- durum[[k]]$pending_scope
        if (!identical(kapsam$request, kimlik)) next
        kapsam$answer <- digest::digest(enc2utf8(trimws(sonuc_metin)), serialize = FALSE)
        kapsam$filter <- pending$scope_filter
        kapsam$dropped <- pending$scope_dropped
        if (length(pending$facts)) {
          adlar <- Filter(function(f) is.list(f) && identical(f$aggregation, "record_name"), pending$facts)
          kapsam$records <- vapply(adlar, function(f) f$display %||% "", character(1), USE.NAMES = FALSE)
          if (!isTRUE(grepl(",", pending$query_id, fixed = TRUE))) {
            names(kapsam$records) <- vapply(adlar, function(f) {
              if (length(f$group_keys) == 3L) paste(f$group_keys[1:2], collapse = "/") else ""
            }, character(1), USE.NAMES = FALSE)
          }
        }
        durum[[k]]$scope <- kapsam
        durum[[k]]$pending_scope <- NULL
        .pk_select_state_write(session, durum, touched = k)
        break
      }
    }, silent = TRUE)
    sonuc_metin
  }, error = function(e) {
    dogrulama <<- FALSE
    if (!is.null(guvenli_yedek)) return(guvenli_yedek)
    # BLOCK KİPİ AÇIK BAŞARISIZ OLAMAZ.
    #
    # `fallback_text` beyan edilmemişse ham model metni döndürülüyordu; bu, kipin
    # tam da engellemek için var olduğu DOĞRULANMAMIŞ düzyazının kullanıcıya
    # gitmesi demektir. Kayıt zaten tüketildiği için yeniden deneme de yoktur:
    # deterministik reddetme metni tek güvenli çıktıdır.
    if (isTRUE(blok_kipi)) {
      return(paste0(PK_PROVENANCE_BLOCK_REFUSAL_TR, blok_alt_bilgi))
    }
    notr_metin
  })
}
