# Claude Code Instruction Refactor Map

This document records the conservative migration plan for the former 8,422-line root `CLAUDE.md`.

## Live-rule disposition policy

The initial heading map is deliberately lossless, but destination alone is not
enough. During implementation each item is also classified as invariant,
subsystem contract, historical rationale, dynamic snapshot, or stale snapshot.

Dynamic/stale examples are documented in
`docs/maintainers/claude-code-staleness-audit.md`. In particular,
`Current Product Version Reference` is confirmed stale and is **not** migrated
as a live version claim. The live rule points to `version_history.md`.

A destination of a scoped rule means "preserve the operative constraint there";
it does not mean every historical sentence, count or dated status is copied.

## Safety strategy

- Ayrıntılı başvuru metni `docs/maintainers/claude-code-full-contract-reference.md` dosyasındadır.
- The archive is **reference-only**. It must not be imported with `@` from live Claude instructions.
- Always-applicable rules move to a compact root `CLAUDE.md`.
- Subsystem rules move to path-scoped files under `.claude/rules/`.
- Long history, implementation narratives, exhaustive test inventories, and one-off regression archaeology remain recoverable in the archive and existing canonical docs.
- Runtime behavior is not changed by this refactor.

## Destination set

- `CLAUDE.md` — always-loaded repository contract, targeted below 200 lines.
- `.claude/rules/encoding-database.md`
- `.claude/rules/security-identity.md`
- `.claude/rules/runtime-architecture.md`
- `.claude/rules/frontend-ui.md`
- `.claude/rules/files-storage.md`
- `.claude/rules/bilge-yolac.md`
- `.claude/rules/project-resource-analysis.md`
- `.claude/rules/llm-chat-streaming.md`
- `.claude/rules/speech-media.md`
- `.claude/rules/admin-health.md`
- `.claude/rules/testing-validation.md`
- `.claude/rules/docs-operations.md`
- `.claude/rules/special-features.md`
- `docs/maintainers/claude-code-full-contract-reference.md` ayrıntılı başvuru kaynağıdır. Otomatik yüklenmez.

## Original file metrics

- Source blob: `f4c5f0dc9af920de14d460e1464dc75c6b47ae53`
- Lines: 8422
- Characters: 764188
- Headings mapped: 314

## Section-by-section migration map

Tablo, arşivdeki tüm H2–H4 başlıklarını ve ilgili kaynakları gösterir. Satır numaraları, arşivdeki `CLAUDE.md - MERGEN Bilge Codebase Guide` başlığından itibaren sayılır.

| Arşiv satırı | Seviye | Başlık | İlgili kaynak |
|---:|:---:|---|---|
| 4 | H2 | Read this first | `CLAUDE.md` |
| 36 | H2 | Purpose of This File | `CLAUDE.md` |
| 57 | H2 | Non-Negotiable Repo Rules | `CLAUDE.md` |
| 59 | H3 | 1) Preserve Turkish text integrity | `CLAUDE.md` |
| 70 | H3 | 1B) Text encoding and mojibake boundary contract | `.claude/rules/encoding-database.md` |
| 124 | H3 | File Reading, Encoding, and Ratchet Notes | `.claude/rules/encoding-database.md` |
| 132 | H3 | Windows VM focused test coverage and path/API-key encoding contract | `.claude/rules/encoding-database.md` |
| 146 | H3 | Service-dependent behavioral tests and API-key salt guard | `.claude/rules/testing-validation.md` |
| 160 | H3 | Async stale-request guards, startup parity, and File Manager refresh boundary | `.claude/rules/runtime-architecture.md` |
| 179 | H3 | Version history path resolution contract | `.claude/rules/files-storage.md` |
| 190 | H3 | 1C) Streaming and final markdown HTML safety boundary | `.claude/rules/llm-chat-streaming.md` |
| 213 | H3 | 1D) Modern welcome light-theme and neural pointer boundary | `.claude/rules/frontend-ui.md` |
| 219 | H3 | 1E) Support and version-page light-theme UX boundary | `.claude/rules/frontend-ui.md` |
| 231 | H3 | 1E.1) Light Theme Header and Badge Consistency | `.claude/rules/frontend-ui.md` |
| 243 | H3 | 1F) Effective API key resolution for non-chat AI features | `.claude/rules/security-identity.md` |
| 256 | H3 | API key choice modal boundary | `.claude/rules/security-identity.md` |
| 269 | H3 | Help Center chatbot light-theme contrast boundary | `.claude/rules/frontend-ui.md` |
| 353 | H3 | 1D) Browser UX smoke coverage boundary | `.claude/rules/testing-validation.md` |
| 394 | H3 | Claude Code on the web (cloud session) R environment contract | `.claude/rules/bilge-yolac.md` |
| 447 | H3 | AI agent validation rule | `.claude/rules/testing-validation.md` |
| 470 | H3 | VM evidence gate contract (single repeatable preflight path) | `.claude/rules/testing-validation.md` |
| 492 | H3 | Validation proof and overclaim boundary | `.claude/rules/testing-validation.md` |
| 534 | H3 | Cloud validation and stale-checkout discipline | `.claude/rules/testing-validation.md` |
| 555 | H3 | renv dependency-lock contract | `.claude/rules/docs-operations.md` |
| 577 | H3 | Image upload, preview, and the vision (görsel anlama) pipeline | `.claude/rules/files-storage.md` |
| 582 | H3 | DOCX preview async clobber guard | `.claude/rules/runtime-architecture.md` |
| 590 | H3 | Behavioral-test maintenance lessons | `.claude/rules/security-identity.md` |
| 645 | H3 | Deep Space intro maintenance notes | `.claude/rules/frontend-ui.md` |
| 655 | H3 | Theme system and light-theme contract | `.claude/rules/frontend-ui.md` |
| 674 | H3 | Sidebar user panel, Department, and version source contract | `.claude/rules/frontend-ui.md` |
| 688 | H3 | Brand title single-source contract | `.claude/rules/frontend-ui.md` |
| 697 | H3 | Tool contextual background animation contract | `.claude/rules/frontend-ui.md` |
| 712 | H3 | Tool-mode model lock and Excel/Coding deep-thinking contract | `.claude/rules/llm-chat-streaming.md` |
| 728 | H3 | Bilge Yolaç karşılama sahnesi ve piksel personalar | `.claude/rules/frontend-ui.md` |
| 733 | H3 | Bilge Yolaç / Claude Code security regression contract | `.claude/rules/security-identity.md` |
| 766 | H3 | Identity fail-closed contract (PR #717) | `.claude/rules/security-identity.md` |
| 1106 | H3 | Log redaction and secret-fixture contract | `.claude/rules/security-identity.md` |
| 1127 | H3 | File Manager table runtime refactor contract | `.claude/rules/runtime-architecture.md` |
| 1148 | H3 | Server core observer runtime refactor contract | `.claude/rules/runtime-architecture.md` |
| 1183 | H3 | Admin Hata Analizi heatmap data boundary contract | `.claude/rules/admin-health.md` |
| 1226 | H3 | Source manifest and MCP load-order contract | `.claude/rules/runtime-architecture.md` |
| 1269 | H3 | Frontend asset manifest and maintainability ratchet contract | `.claude/rules/frontend-ui.md` |
| 1302 | H3 | Startup lane contract (Hızlı Başlangıç / Zengin Deneyim) | `.claude/rules/runtime-architecture.md` |
| 1329 | H3 | Startup media readiness and real-progress contract | `.claude/rules/runtime-architecture.md` |
| 1341 | H3 | Accessibility contract for main chat controls and toast notifications | `.claude/rules/frontend-ui.md` |
| 1385 | H3 | 1C.0) Non-blocking file ingestion contract | `.claude/rules/files-storage.md` |
| 1422 | H3 | 1C) File lifecycle and File Manager boundary contract | `.claude/rules/files-storage.md` |
| 1543 | H3 | Fragile-flow manual preflight | `.claude/rules/testing-validation.md` |
| 1591 | H3 | Bilge Yolaç document download and stream-poll contract | `.claude/rules/bilge-yolac.md` |
| 1602 | H3 | Tool-use visibility and stream-json compatibility | `.claude/rules/frontend-ui.md` |
| 1614 | H3 | Stream-json parser compatibility | `.claude/rules/frontend-ui.md` |
| 1624 | H3 | Windows VM, UNC, and runtime workdir compatibility | `.claude/rules/runtime-architecture.md` |
| 1658 | H3 | 1A) Keep new code identifiers ASCII-safe when practical | `CLAUDE.md` |
| 1661 | H3 | 1G) WINDOWS-1254 source-safety contract (Windows VM parse boundary) | `.claude/rules/encoding-database.md` |
| 1702 | H3 | 2) Comments added to code must be in Turkish | `CLAUDE.md` |
| 1705 | H3 | 2A) Character / persona system contract | `.claude/rules/speech-media.md` |
| 1726 | H3 | 3) Prefer surgical changes | `CLAUDE.md` |
| 1736 | H3 | 3B) Preserve UX while improving architecture and security | `.claude/rules/security-identity.md` |
| 1832 | H3 | 3C) Bilge Yolaç Windows runtime and Claude Code CLI contract | `.claude/rules/runtime-architecture.md` |
| 1871 | H3 | 4) Do not create unnecessary new files | `.claude/rules/files-storage.md` |
| 1874 | H3 | 5) Respect the project’s modular load order | `.claude/rules/runtime-architecture.md` |
| 1882 | H3 | Source manifest validation contract | `.claude/rules/runtime-architecture.md` |
| 1954 | H3 | Seam registry and frontend ownership zone contract | `.claude/rules/frontend-ui.md` |
| 1989 | H3 | File resolution, upload-size, and user-isolation contract | `.claude/rules/files-storage.md` |
| 2039 | H3 | Bilge Yolaç Claude Code execution security contract | `.claude/rules/security-identity.md` |
| 2130 | H3 | API model configuration contract | `.claude/rules/llm-chat-streaming.md` |
| 2159 | H3 | API key onboarding and choice modal contract | `.claude/rules/security-identity.md` |
| 2214 | H3 | Server runtime and module wiring contract | `.claude/rules/runtime-architecture.md` |
| 2284 | H3 | send_message prompting and file-context contract | `.claude/rules/llm-chat-streaming.md` |
| 2339 | H3 | Frontend selector and DOM contract | `.claude/rules/frontend-ui.md` |
| 2355 | H4 | Follow-up suggestions contract | `.claude/rules/llm-chat-streaming.md` |
| 2373 | H3 | UI asset manifest contract | `.claude/rules/frontend-ui.md` |
| 2439 | H3 | Frontend asset and maintainability ratchet contract | `.claude/rules/frontend-ui.md` |
| 2443 | H3 | Frontend Console Hygiene Notes | `.claude/rules/frontend-ui.md` |
| 2461 | H3 | Frontend complexity doctor | `.claude/rules/frontend-ui.md` |
| 2476 | H3 | Subprocess pipe drain contract (PR #717) | `.claude/rules/bilge-yolac.md` |
| 2507 | H3 | Media and background music contract | `.claude/rules/speech-media.md` |
| 2546 | H3 | Attached welcome-screen animation contract | `.claude/rules/frontend-ui.md` |
| 2598 | H3 | E2E/race regression test foundation contract | `.claude/rules/testing-validation.md` |
| 2862 | H3 | LLM worker tool-result formatting contract | `.claude/rules/llm-chat-streaming.md` |
| 2900 | H3 | Bilge Yolaç Oturumlar (kalıcı oturum) sayfası contract | `.claude/rules/bilge-yolac.md` |
| 2914 | H3 | Ortak Oturumlar (Collaborative Sessions) contract | `.claude/rules/special-features.md` |
| 3391 | H3 | Sesli Giriş (STT) async transcription contract | `.claude/rules/runtime-architecture.md` |
| 3425 | H3 | Yazı Tipi Boyutu pending-until-save contract | `.claude/rules/frontend-ui.md` |
| 3440 | H3 | Yapılandırma CSS-only setting tooltip contract | `.claude/rules/frontend-ui.md` |
| 3472 | H3 | Yönetici Paneli CSS-only tooltip contract | `.claude/rules/frontend-ui.md` |
| 3486 | H3 | Model reset / timeout / output-token notes | `.claude/rules/llm-chat-streaming.md` |
| 3507 | H3 | Long code block integrity contract | `.claude/rules/llm-chat-streaming.md` |
| 3533 | H3 | Bilge Yolaç run lifecycle request-id contract | `.claude/rules/bilge-yolac.md` |
| 3561 | H3 | Bilge Yolaç non-blocking run pipeline contract | `.claude/rules/bilge-yolac.md` |
| 3653 | H3 | Bilge Yolaç directory-listing contract | `.claude/rules/files-storage.md` |
| 3691 | H3 | Windows VM real preflight SSO contract | `.claude/rules/security-identity.md` |
| 3729 | H3 | User session initialization contract | `.claude/rules/security-identity.md` |
| 3842 | H3 | ServerRuntimeContext contract | `.claude/rules/runtime-architecture.md` |
| 3955 | H3 | Session userData list-store contract | `.claude/rules/runtime-architecture.md` |
| 4055 | H3 | Core interaction runtime contract | `.claude/rules/runtime-architecture.md` |
| 4088 | H3 | Server module wiring contract | `.claude/rules/runtime-architecture.md` |
| 4181 | H3 | Database helper modularization contract | `.claude/rules/encoding-database.md` |
| 4210 | H3 | Transaction-safe DB connection pool contract | `.claude/rules/encoding-database.md` |
| 4230 | H3 | ChartLab rendering and saved-chat hydration contract | `.claude/rules/llm-chat-streaming.md` |
| 4267 | H3 | File Store registry/index modularization contract | `.claude/rules/files-storage.md` |
| 4295 | H3 | Bilge Yolaç run lifecycle and stop-finalization contract | `.claude/rules/bilge-yolac.md` |
| 4304 | H3 | Bilge Yolaç workdir scan and generated-download contract | `.claude/rules/files-storage.md` |
| 4365 | H3 | Bilge Yolaç document extractor modularization contract | `.claude/rules/bilge-yolac.md` |
| 4387 | H3 | Project/Resource Analysis security-summary helper contract | `.claude/rules/security-identity.md` |
| 4423 | H3 | Send-message request lifecycle contract | `.claude/rules/llm-chat-streaming.md` |
| 4459 | H3 | LLM SSE stream I/O contract | `.claude/rules/llm-chat-streaming.md` |
| 4483 | H3 | UTF-8 streaming chunk contract | `.claude/rules/llm-chat-streaming.md` |
| 4489 | H3 | Thinking model capability contract | `.claude/rules/llm-chat-streaming.md` |
| 4495 | H3 | LLM worker payload helper contract | `.claude/rules/llm-chat-streaming.md` |
| 4533 | H3 | Bilge Yolaç UI and model/config modularization contract | `.claude/rules/frontend-ui.md` |
| 4599 | H3 | Proje/Kaynak Analizi filter modularization contract | `.claude/rules/project-resource-analysis.md` |
| 4623 | H3 | Proje/Kaynak Analizi query-selection modularization contract | `.claude/rules/project-resource-analysis.md` |
| 4647 | H3 | Proje ve Kaynak Analizi non-blocking execution contract (Phase 6, §5.10) | `.claude/rules/project-resource-analysis.md` |
| 5085 | H3 | Proje ve Kaynak Analizi selection prompt-fitting and capability policy | `.claude/rules/project-resource-analysis.md` |
| 5240 | H3 | Proje ve Kaynak Analizi query-metadata generator contract (Faz 3b, VM-only tooling) | `.claude/rules/project-resource-analysis.md` |
| 5584 | H3 | File Manager modularization contract | `.claude/rules/files-storage.md` |
| 5614 | H3 | File Manager state runtime extraction contract | `.claude/rules/runtime-architecture.md` |
| 5658 | H3 | Settings Yapılandırma UI modularization contract | `.claude/rules/frontend-ui.md` |
| 5688 | H3 | Startup screen UI/server split contract | `.claude/rules/frontend-ui.md` |
| 5718 | H3 | Image generation UI/runtime split contract | `.claude/rules/runtime-architecture.md` |
| 5742 | H3 | Admin Hata Analizi modularization contract | `.claude/rules/admin-health.md` |
| 5770 | H3 | Admin Yanıt Analizi modularization contract | `.claude/rules/admin-health.md` |
| 5839 | H3 | 7) Preserve existing UX wording | `CLAUDE.md` |
| 5842 | H3 | 7A) Prefer canonical identity resolution helpers | `.claude/rules/security-identity.md` |
| 5888 | H3 | 8) Async jobs visible in health metrics must use tracked wrapper | `.claude/rules/runtime-architecture.md` |
| 5895 | H3 | 8A) tracked_future_promise() is also a worker dependency wrapper | `.claude/rules/runtime-architecture.md` |
| 5916 | H3 | 8B) Source-time side effects must be guarded | `.claude/rules/runtime-architecture.md` |
| 5923 | H3 | Upload-size policy and client-side guard | `.claude/rules/files-storage.md` |
| 5934 | H2 | Health Dashboard Architecture | `.claude/rules/admin-health.md` |
| 5966 | H3 | Health Dashboard path configuration notes | `.claude/rules/admin-health.md` |
| 6001 | H3 | 9) If there is a bug fix, include a test when possible | `.claude/rules/testing-validation.md` |
| 6008 | H3 | 9A) Decomposing the MCP Excel path-resolution chain | `.claude/rules/project-resource-analysis.md` |
| 6041 | H3 | 9B) Tool-Specific Runtime Model Resolution and Reasoning Streams | `.claude/rules/runtime-architecture.md` |
| 6062 | H4 | SQL/Proje analizi (sql_analysis) live reasoning streaming contract | `.claude/rules/project-resource-analysis.md` |
| 6076 | H3 | 9C) Logging wrappers must preserve caller-frame glue evaluation | `.claude/rules/admin-health.md` |
| 6088 | H3 | Structured runtime error logging contract | `.claude/rules/runtime-architecture.md` |
| 6098 | H2 | Test Suite and Execution Rules | `.claude/rules/testing-validation.md` |
| 6125 | H3 | Focused behavioral regression contracts | `.claude/rules/testing-validation.md` |
| 6159 | H3 | Strict test runner rule | `.claude/rules/testing-validation.md` |
| 6167 | H3 | testthat edition declaration contract | `.claude/rules/speech-media.md` |
| 6204 | H3 | Current baseline coverage | **DERIVE LIVE — `tests/` + validation scripts; archive history only** |
| 6267 | H3 | Scripted validation flow (`tests/scripts/`) | `.claude/rules/testing-validation.md` |
| 6283 | H3 | Admin Feedback Analysis modularization contract | `.claude/rules/admin-health.md` |
| 6350 | H3 | Production operation | `.claude/rules/docs-operations.md` |
| 6400 | H3 | Production launcher self-test | `.claude/rules/runtime-architecture.md` |
| 6435 | H2 | Reasoning Flow for Düşünüyorum=TRUE Models (New Standard) | `.claude/rules/llm-chat-streaming.md` |
| 6439 | H3 | Premium reasoning card behavior | `.claude/rules/llm-chat-streaming.md` |
| 6448 | H3 | UI/JS principles | `.claude/rules/frontend-ui.md` |
| 6457 | H3 | Live reasoning panel and persistence | `.claude/rules/llm-chat-streaming.md` |
| 6464 | H3 | Model-specific request_overrides contract | `.claude/rules/llm-chat-streaming.md` |
| 6484 | H3 | LLM content/reasoning fallback contract | `.claude/rules/llm-chat-streaming.md` |
| 6490 | H3 | Reasoning debug log policy | `.claude/rules/llm-chat-streaming.md` |
| 6495 | H3 | Critical note for CSS regressions | `.claude/rules/frontend-ui.md` |
| 6504 | H2 | What MERGEN Bilge Is | `CLAUDE.md` |
| 6536 | H2 | High-Level Boot Flow | `.claude/rules/runtime-architecture.md` |
| 6538 | H3 | Entry point: `app.R` | `.claude/rules/runtime-architecture.md` |
| 6552 | H3 | Why `app.R` matters | `.claude/rules/runtime-architecture.md` |
| 6563 | H3 | Production runtime entrypoint contract | `.claude/rules/runtime-architecture.md` |
| 6573 | H3 | Production log viewing contract | `.claude/rules/docs-operations.md` |
| 6583 | H2 | Encoding and Safe Sourcing | `.claude/rules/encoding-database.md` |
| 6600 | H3 | Source manifest newline normalization contract | `.claude/rules/runtime-architecture.md` |
| 6604 | H3 | Practical rule | `.claude/rules/runtime-architecture.md` |
| 6609 | H2 | Required Environment Variables | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6621 | H3 | Important optional environment groups | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6623 | H4 | Database | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6630 | H4 | LLM | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6640 | H4 | Kurumsal Langflow (Süreç Yönetimi / Uygulama Uzmanı) | `.claude/rules/llm-chat-streaming.md` |
| 6667 | H4 | Vision (görsel anlama) | `.claude/rules/llm-chat-streaming.md` |
| 6671 | H4 | TTS | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6679 | H4 | STT | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6683 | H4 | SSO / Keycloak | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6693 | H4 | Bilge Yolaç / Claude Code | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6701 | H4 | Bilge Yolaç Plugins | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6704 | H4 | Image generation | `.claude/rules/frontend-ui.md` |
| 6710 | H4 | Service desk | `.claude/rules/frontend-ui.md` |
| 6714 | H4 | File storage | **DERIVE LIVE — `.Renviron.example` + owning config; scoped rule keeps invariants** |
| 6719 | H2 | Real Architecture | `.claude/rules/runtime-architecture.md` |
| 6721 | H2 | Root-Level Files | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6733 | H2 | Root-Level Directories (non-R/) | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6742 | H2 | `global.R` Load Order | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6746 | H3 | Group 1 - Foundation | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6764 | H3 | Group 2 - Configuration | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6783 | H3 | Group 3 - Database and SQL | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6795 | H3 | Group 4 - Core Helpers | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6857 | H3 | Group 5 - LLM Integration Layer | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6868 | H3 | Group 6 - Shiny Modules | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6871 | H4 | Chat and messaging | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6881 | H4 | Files and media | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6890 | H4 | Settings | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6897 | H4 | AI / audio / character experience | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6905 | H4 | Identity / session / startup / Bilge Yolaç | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6918 | H4 | Analysis | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6921 | H4 | Support | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6929 | H4 | Admin | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6955 | H3 | Group 7 - Server-side Handlers and Observers | **DERIVE LIVE — repository tree/source manifest; scoped rules keep invariants** |
| 6992 | H2 | UI Structure | `.claude/rules/frontend-ui.md` |
| 6996 | H3 | Main navigation | **DERIVE LIVE — UI/repository tree; frontend rule keeps invariants** |
| 7014 | H3 | UI assets | `.claude/rules/frontend-ui.md` |
| 7027 | H3 | Important static directories | **DERIVE LIVE — UI/repository tree; frontend rule keeps invariants** |
| 7037 | H2 | Server Flow | `.claude/rules/runtime-architecture.md` |
| 7043 | H3 | Current server initialization helper layer | **DERIVE LIVE — server/source manifest** |
| 7081 | H3 | SSO behavior | `.claude/rules/security-identity.md` |
| 7084 | H4 | Local development | `.claude/rules/docs-operations.md` |
| 7091 | H4 | Production / VM / Keycloak | `.claude/rules/security-identity.md` |
| 7102 | H3 | SSO JWT signature and fail-closed authorization boundary | `.claude/rules/security-identity.md` |
| 7127 | H4 | Windows VM / SSO / SQL Server Encoding Guardrails | `.claude/rules/encoding-database.md` |
| 7154 | H2 | Major Functional Systems | **DERIVE LIVE — current code; scoped rules own subsystem invariants** |
| 7156 | H2 | 1) Welcome Screen and Quick Actions | `.claude/rules/frontend-ui.md` |
| 7199 | H2 | 2) Character / Persona System | `.claude/rules/speech-media.md` |
| 7225 | H3 | Default | `.claude/rules/speech-media.md` |
| 7228 | H3 | Helpers (single source of truth) | `.claude/rules/speech-media.md` |
| 7233 | H3 | Migration | `.claude/rules/speech-media.md` |
| 7238 | H3 | Practical note | `.claude/rules/speech-media.md` |
| 7250 | H2 | 3) Chat / LLM Pipeline | `.claude/rules/llm-chat-streaming.md` |
| 7271 | H3 | Critical pattern | `.claude/rules/llm-chat-streaming.md` |
| 7297 | H3 | Worker payload snapshot contract | `.claude/rules/llm-chat-streaming.md` |
| 7307 | H2 | 4) File Storage and Indexing | `.claude/rules/files-storage.md` |
| 7328 | H3 | Important paths | `.claude/rules/files-storage.md` |
| 7336 | H3 | Key helpers | `.claude/rules/files-storage.md` |
| 7345 | H3 | Practical behavior | `.claude/rules/files-storage.md` |
| 7364 | H2 | 5) Support Pages | `.claude/rules/frontend-ui.md` |
| 7375 | H3 | Knowledge base | `.claude/rules/docs-operations.md` |
| 7384 | H3 | Version history | `.claude/rules/docs-operations.md` |
| 7391 | H2 | 6) AI Expert | `.claude/rules/speech-media.md` |
| 7409 | H3 | Important prompt sources | `.claude/rules/speech-media.md` |
| 7418 | H3 | Important behavior constraints | `.claude/rules/speech-media.md` |
| 7434 | H2 | 7) TTS / STT / Music | `.claude/rules/speech-media.md` |
| 7467 | H2 | 8) Bilge Yolaç (Claude Code Integration) | `.claude/rules/bilge-yolac.md` |
| 7533 | H3 | Document extraction and download flow | `.claude/rules/bilge-yolac.md` |
| 7552 | H3 | bilge_yolac_downloads/ directory | `.claude/rules/bilge-yolac.md` |
| 7562 | H3 | Model tiers | `.claude/rules/llm-chat-streaming.md` |
| 7569 | H3 | Streaming notes | `.claude/rules/llm-chat-streaming.md` |
| 7585 | H3 | Streaming stop/cancel regression boundary | `.claude/rules/llm-chat-streaming.md` |
| 7595 | H3 | Bilge Yolaç Plugin Subsystem | `.claude/rules/bilge-yolac.md` |
| 7599 | H4 | Plugin architecture files | `.claude/rules/files-storage.md` |
| 7606 | H4 | Plugin directory layout | `.claude/rules/bilge-yolac.md` |
| 7621 | H4 | Recognized component directories | `.claude/rules/bilge-yolac.md` |
| 7637 | H4 | Current plugin roster (15 plugins) | **DERIVE LIVE — `bilge_yolac_plugins/`; archive layout/history only** |
| 7663 | H4 | Office plugin template framework | `.claude/rules/bilge-yolac.md` |
| 7678 | H4 | Plugin panel UI behavior | `.claude/rules/frontend-ui.md` |
| 7690 | H2 | 9) SSO | `.claude/rules/security-identity.md` |
| 7704 | H3 | Practical rule | `.claude/rules/security-identity.md` |
| 7716 | H2 | 10) Admin / Analytics | `.claude/rules/admin-health.md` |
| 7741 | H2 | Worker Monitoring and Async Task Tracking | `.claude/rules/runtime-architecture.md` |
| 7745 | H3 | What these metrics mean | `.claude/rules/admin-health.md` |
| 7754 | H3 | Source files | `.claude/rules/files-storage.md` |
| 7758 | H3 | Operational rule | `.claude/rules/admin-health.md` |
| 7805 | H3 | Current tracked async families | **DERIVE LIVE — instrumentation/health code** |
| 7817 | H2 | Front-End Structure Notes | `.claude/rules/frontend-ui.md` |
| 7819 | H2 | CSS | `.claude/rules/frontend-ui.md` |
| 7835 | H2 | JS | `.claude/rules/frontend-ui.md` |
| 7848 | H3 | Practical rule | `.claude/rules/frontend-ui.md` |
| 7853 | H2 | Current User-Facing Pages and What They Mean | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7855 | H3 | `chat` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7873 | H3 | `history` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7876 | H3 | `saved_chats` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7879 | H3 | `image_gallery` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7882 | H3 | `claude_code` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7885 | H3 | `files` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7888 | H3 | `settings_kisisel` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7891 | H3 | `settings_yapilandirma` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7894 | H3 | `destek_yardim` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7897 | H3 | `destek_geri_bildirim` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7900 | H3 | `destek_surum` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7903 | H3 | `destek_hakkinda` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7906 | H3 | `health` | **DERIVE LIVE — UI/module wiring; archive description only** |
| 7911 | H2 | Repo-Specific Working Preferences | `CLAUDE.md` |
| 7915 | H3 | Prefer: | `CLAUDE.md` |
| 7923 | H3 | Avoid: | `CLAUDE.md` |
| 7930 | H3 | `server.R` editing rule | `.claude/rules/runtime-architecture.md` |
| 7954 | H2 | Sensitive / Regression-Prone Areas | **SCOPED LIVE — relevant `.claude/rules/*.md` by subsystem** |
| 7958 | H3 | 1) Encoding and mojibake | `.claude/rules/encoding-database.md` |
| 7969 | H3 | 2) Welcome screen layout | `.claude/rules/frontend-ui.md` |
| 7981 | H3 | 2A) Modern welcome frontend ownership | `.claude/rules/frontend-ui.md` |
| 7998 | H3 | 3) Audio concurrency | `.claude/rules/speech-media.md` |
| 8008 | H3 | 4) File indexing and display names | `.claude/rules/files-storage.md` |
| 8018 | H3 | 5) Quick-action tool switching | `.claude/rules/llm-chat-streaming.md` |
| 8021 | H3 | 5A) Quick-action intro message behavior | `.claude/rules/llm-chat-streaming.md` |
| 8031 | H3 | 6) Saved-chat restore | `.claude/rules/llm-chat-streaming.md` |
| 8034 | H3 | 6A) Welcome recency invariants | `.claude/rules/frontend-ui.md` |
| 8039 | H3 | 6B) Saved-chat state freshness regressions | `.claude/rules/llm-chat-streaming.md` |
| 8042 | H3 | 7) Streaming handlers | `.claude/rules/llm-chat-streaming.md` |
| 8045 | H3 | 8) Async worker dependency export | `.claude/rules/runtime-architecture.md` |
| 8055 | H3 | 8A) Startup guards must match their execution context | `.claude/rules/runtime-architecture.md` |
| 8064 | H3 | 8B) Path helper edge cases | `.claude/rules/files-storage.md` |
| 8070 | H3 | 8C) ServerRuntimeContext and identity/cache drift | `.claude/rules/security-identity.md` |
| 8079 | H2 | If You Add or Change a Module | `.claude/rules/runtime-architecture.md` |
| 8094 | H2 | If You Touch DB Logic | `.claude/rules/encoding-database.md` |
| 8106 | H2 | If You Touch `ai_rehber.md` | `.claude/rules/docs-operations.md` |
| 8119 | H2 | If You Touch `version_history.md` | `.claude/rules/docs-operations.md` |
| 8129 | H2 | If You Touch `www/js/claude_code_streaming.js` | `.claude/rules/frontend-ui.md` |
| 8145 | H2 | Minimal Local Run Instructions | `.claude/rules/docs-operations.md` |
| 8157 | H2 | Recommended Validation After a Patch | `.claude/rules/testing-validation.md` |
| 8159 | H3 | Evidence hierarchy for Codex/cloud versus VM validation | `.claude/rules/testing-validation.md` |
| 8169 | H3 | Core | `.claude/rules/testing-validation.md` |
| 8175 | H3 | Encoding | `.claude/rules/encoding-database.md` |
| 8180 | H3 | Files | `.claude/rules/files-storage.md` |
| 8185 | H3 | Chat | `.claude/rules/llm-chat-streaming.md` |
| 8192 | H3 | Unit tests (helper / decision-logic changes) | `.claude/rules/testing-validation.md` |
| 8222 | H3 | Behavioral test coverage expansion notes | `.claude/rules/testing-validation.md` |
| 8231 | H3 | Focused behavioral regression coverage | `.claude/rules/testing-validation.md` |
| 8257 | H3 | Module and runtime-helper behavioral coverage batch (module/UI/pure-helper expansion) | `.claude/rules/runtime-architecture.md` |
| 8280 | H3 | AI Expert speech and pronunciation contract | `.claude/rules/speech-media.md` |
| 8287 | H3 | AI Expert TTS chunking helper boundary | `.claude/rules/speech-media.md` |
| 8293 | H3 | AI Expert handler pure-decision support boundary | `.claude/rules/speech-media.md` |
| 8299 | H3 | AI Expert / TTS async dispatch and idle-talk priority contract | `.claude/rules/runtime-architecture.md` |
| 8308 | H3 | Hybrid VoxCPM2 speech assets and locked persona voice contract | `.claude/rules/llm-chat-streaming.md` |
| 8336 | H3 | Audio | `.claude/rules/speech-media.md` |
| 8341 | H3 | Bilge Yolaç | `.claude/rules/bilge-yolac.md` |
| 8347 | H3 | SSO-sensitive logic | `.claude/rules/security-identity.md` |
| 8352 | H2 | Key Files to Read First | `CLAUDE.md` |
| 8379 | H2 | Current Product Version Reference | **REFERENCE ONLY — confirmed stale; derive from `version_history.md`** |
| 8390 | H2 | Final Guidance for Coding Agents | `CLAUDE.md` |

## Review rule

A scoped rule may intentionally summarize several historical paragraphs, but it must preserve the operative constraint. If a reviewer cannot prove that a subtle rule is represented in the new live instruction set, keep or restore it rather than deleting it. The archive is evidence, not a substitute for a necessary live rule.
