# ==============================================================================
# Dosya Yolu: R/helpers_pk_filter_focus.R
# Açıklama: Soru odağı: cevabın hangi sütunları anması gerektiğini filtre
#           adımındaki dil modeli bildirir, bu dosya bildirimi doğrular.
#
# KURAL: Sorunun anlamını YALNIZCA dil modeli yorumlar. Soru metni burada
# okunmaz; kelime listesi, kök eşleştirme ya da düzenli ifade kullanılmaz.
# Türkçe eklerle çoğalan biçimler bu yöntemlerle güvenilir ayırt edilemez.
# Modelin yazdığı ad sonuç kümesinde BİREBİR aranır, bulunmayan ad yok sayılır.
#
# Dosya SAFTIR: Shiny/DB/LLM/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

.PK_FOCUS_COLUMNS_MAX <- 8L

#' Filtre istemine eklenen soru odağı bölümü
pk_filter_focus_prompt <- function() {
  paste0(
    "### SORU ODAĞI ('focus_columns'):\n",
    "Cevapta anılması gereken sütunları ÖNEM SIRASIYLA yaz (en çok ",
    .PK_FOCUS_COLUMNS_MAX, " ad):\n",
    "1. Sorunun sorduğu ölçü (sayısal) sütunu; ardından onu açıklayan ölçüler.\n",
    "2. Kaydı okuyana tanıtan ad sütunları (proje, aktivite, kişi, dönem). Kod ",
    "sütununu yalnızca ad sütunu yoksa yaz.\n",
    "3. Soruyla ilgili tarih sütunu.\n",
    "Adları MEVCUT SÜTUNLAR listesindeki yazımıyla aynen kullan. Soru bir ",
    "kırılım ya da karşılaştırma istiyorsa o sütunu 'group_column' alanına yaz.\n\n"
  )
}

#' Model yanıtındaki odak bildirimini doğrula
#'
#' @return `columns` (modelin verdiği sırada, sonuçta VAR olan adlar) ve `group`.
pk_filter_focus <- function(parsed, data) {
  adlar <- function(alan) {
    ham <- as.character(unlist(alan, use.names = FALSE))
    intersect(trimws(ham[!is.na(ham)]), names(data))
  }
  if (!is.list(parsed)) parsed <- list()

  list(
    columns = utils::head(adlar(parsed$focus_columns), .PK_FOCUS_COLUMNS_MAX),
    group = utils::head(adlar(parsed$group_column), 1L)
  )
}
