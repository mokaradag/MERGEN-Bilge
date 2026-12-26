# ==============================================================================
# Dosya Yolu: tests/testthat/helper_kuresel_kaynak.R
# Açıklama: Üretim kodunun küresel ortamda bulması gereken yardımcıları
#           GEÇİCİ olarak yükler. Çağıran test (ya da dosyanın en üstünden
#           çağrıldıysa test dosyası) bitince yalnızca bu yüklemenin EKLEDİĞİ
#           adlar kaldırılır; önceden var olan adlara dokunulmaz.
#
#           Neden: küresel ortama bırakılan işlevler, `exists()` ile isteğe
#           bağlı kanca arayan üretim kodunu sonraki test dosyalarında farklı
#           yola sokar (ör. kayıtlı söyleşi yüklemesi Langflow bayraklarını
#           `api_config` olmadan çağırıp hata verir). Sonuç dosya sırasına
#           bağlı kalmasın diye yükleme kapsamla sınırlanır.
# ==============================================================================

local_kuresel_kaynak <- function(dosyalar, envir = parent.frame()) {
  kok <- resolve_repo_root_for_tests()
  onceki <- ls(globalenv(), all.names = TRUE)
  for (dosya in dosyalar) {
    source(file.path(kok, "R", dosya), encoding = "UTF-8", local = globalenv())
  }
  eklenen <- setdiff(ls(globalenv(), all.names = TRUE), onceki)
  withr::defer(
    rm(list = intersect(eklenen, ls(globalenv(), all.names = TRUE)), envir = globalenv()),
    envir = envir
  )
  invisible(eklenen)
}
