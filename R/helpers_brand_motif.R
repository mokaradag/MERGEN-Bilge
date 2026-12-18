# R/helpers_brand_motif.R
# Açıklama: Kurumsal yedigen hatları ve MERGEN Bilge marka işareti için güvenilir,
#           statik SVG üreticileri. Yol verisi MERGEN Rota ürün ailesinin sabit
#           tanımından gelir; kullanıcı girdisi kabul edilmez, HTML() kullanılmaz.
#           Yedigen hiçbir yerde tam ya da büyük çizilmez: yalnızca kırpılmış
#           köşe kesitleri (masthead, card, sidebar, assistant) kullanılır.
#           Çıktılar dekoratiftir (aria-hidden, odaklanamaz, işaretçi almaz).

# Sabit yedigen kontur yolları (teal x3, turuncu x2); değiştirilmez.
.MB_HEPT_PATHS <- list(
  list(tone_class = "mb-hept-teal", d = "M4.07617 68.3876C-6.36271 63.3152 -18.4952 63.0941 -29.1006 67.7626L-29.6045 67.9891L-57.3223 80.6552C-68.1177 85.5882 -76.1136 95.1087 -79.1162 106.571L-79.2559 107.119L-85.7109 133.281C-88.5535 144.801 -86.0648 156.979 -78.9541 166.453L-78.6123 166.902L-57.3623 194.391C-49.8822 204.067 -38.3416 209.732 -26.1113 209.732H-1.2832C10.7559 209.732 22.126 204.242 29.6133 194.841L29.9678 194.391L50.8477 167.38C58.3082 157.729 60.8848 145.183 57.8535 133.39L57.7051 132.828L50.3564 105.882C47.4521 95.233 40.2303 86.3015 30.4648 81.2264L29.5117 80.7479L4.07617 68.3876Z"),
  list(tone_class = "mb-hept-teal", d = "M3.79175 89.1091C-6.6471 84.0367 -18.7796 83.8158 -29.385 88.4841L-29.8889 88.7107L-40.4153 93.5203C-51.2109 98.4533 -59.2067 107.975 -62.2092 119.437L-62.3479 119.984L-64.4778 128.613C-67.3204 140.133 -64.8314 152.311 -57.7209 161.785L-57.3782 162.234L-48.5383 173.67C-41.0582 183.346 -29.5175 189.011 -17.2874 189.011H-10.1067C1.93233 189.011 13.3025 183.521 20.7898 174.12L21.1433 173.67L29.614 162.713C37.0746 153.062 39.6513 140.515 36.6199 128.721L36.4714 128.161L33.905 118.748C31.0008 108.099 23.7782 99.1676 14.0125 94.0925L13.0603 93.613L3.79175 89.1091Z"),
  list(tone_class = "mb-hept-teal", d = "M4.32886 50.0105C-6.10996 44.9381 -18.2425 44.7172 -28.8479 49.3855L-29.3518 49.6121L-72.3176 69.2449C-83.1133 74.178 -91.1091 83.6991 -94.1116 95.1619L-94.2502 95.7087L-104.543 137.422C-107.386 148.942 -104.897 161.119 -97.7864 170.594L-97.4446 171.043L-65.1877 212.768C-57.7076 222.444 -46.167 228.11 -33.9368 228.11H6.54175C18.5808 228.11 29.9519 222.62 37.4392 213.219L37.7927 212.768L69.6794 171.52C77.14 161.87 79.7165 149.323 76.6853 137.53L76.5369 136.969L64.947 94.4724C62.0428 83.8235 54.821 74.8923 45.0554 69.8171L44.1023 69.3376L4.32886 50.0105Z"),
  list(tone_class = "mb-hept-orange", d = "M7.98242 32.6036C-4.5705 26.504 -19.1598 26.238 -31.9131 31.8517L-32.5195 32.1241L-84.3486 55.8077C-97.3306 61.7399 -106.946 73.1886 -110.557 86.9728L-110.724 87.631L-123.143 137.962C-126.561 151.816 -123.569 166.459 -115.018 177.853L-114.606 178.393L-75.7041 228.716C-66.7091 240.352 -52.8311 247.165 -38.124 247.165H10.7295C25.2068 247.165 38.8801 240.563 47.8838 229.258L48.3096 228.716L86.7686 178.966C95.7401 167.361 98.8386 152.273 95.1934 138.091L95.0156 137.416L81.0322 86.1447C77.4835 73.1325 68.5735 62.253 56.541 56.2042L55.9658 55.9191L7.98242 32.6036Z"),
  list(tone_class = "mb-hept-orange", d = "M11.6797 11.9863C-2.98763 4.85926 -20.0342 4.54795 -34.9355 11.1074L-35.6436 11.4248L-99 40.376C-114.169 47.3072 -125.403 60.6852 -129.622 76.791L-129.817 77.5596L-145.033 139.226C-149.027 155.412 -145.531 172.523 -135.54 185.835L-135.06 186.466L-87.5869 247.875C-77.0769 261.47 -60.862 269.431 -43.6777 269.431H16.2832C33.199 269.431 49.1751 261.717 59.6953 248.508L60.1924 247.875L107.148 187.135C117.631 173.575 121.251 155.946 116.992 139.376L116.783 138.587L99.666 75.8242C95.5196 60.6205 85.1088 47.9083 71.0498 40.8408L70.3779 40.5078L11.6797 11.9863Z")
)

# Kırpılmış kesitler: viewBox köşe kesitini, preserveAspectRatio hizalamayı seçer.
.MB_HEPT_VARIANTS <- list(
  masthead  = list(class = "mb-hept-masthead", view_box = "0 96 125 70", aspect = "xMinYMid slice", tones = 1:5),
  card      = list(class = "mb-hept-card", view_box = "-125 200 100 74", aspect = "xMaxYMax meet", tones = 3:5),
  sidebar   = list(class = "mb-hept-sidebar", view_box = "-147.15 5.9 266.39 264.03", aspect = "xMidYMid meet", tones = 1:5),
  assistant = list(class = "mb-hept-assistant", view_box = "-150 120 150 155", aspect = "xMaxYMin meet", tones = 1:5)
)

# Kırpılmış yedigen kontur kesiti üretir (yalnız tanımlı kesitler).
mb_hept_contour <- function(variant = c("masthead", "card", "sidebar", "assistant")) {
  variant <- match.arg(variant)
  spec <- .MB_HEPT_VARIANTS[[variant]]
  paths <- lapply(.MB_HEPT_PATHS[spec$tones], function(p) {
    htmltools::tags$path(class = paste("mb-hept-p", p$tone_class), d = p$d)
  })
  htmltools::tags$span(
    class = paste("mb-hept", spec$class),
    `aria-hidden` = "true",
    htmltools::tags$svg(
      viewBox = spec$view_box,
      preserveAspectRatio = spec$aspect,
      focusable = "false",
      fill = "none",
      paths
    )
  )
}

# MERGEN Bilge marka işareti: halka, dört köşeli yıldız ve turuncu nokta.
# Kurum görseli (VM'de bulunan img/mergen_avatar.png) yüklenemezse görünür kalır.
mb_brand_mark_svg <- function() {
  htmltools::tags$svg(
    class = "mb-brand-mark-svg",
    viewBox = "0 0 32 32",
    `aria-hidden` = "true",
    focusable = "false",
    htmltools::tags$circle(class = "mb-bm-ring", cx = "16", cy = "16", r = "13.5"),
    htmltools::tags$path(
      class = "mb-bm-star",
      d = "M16 7.5c.9 4.6 3.4 7.1 8 8-4.6.9-7.1 3.4-8 8-.9-4.6-3.4-7.1-8-8 4.6-.9 7.1-3.4 8-8Z"
    ),
    htmltools::tags$circle(class = "mb-bm-dot", cx = "23.2", cy = "8.8", r = "2.2")
  )
}
