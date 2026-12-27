# ingles-primeiro proofs

**HEAD**: b242662
**Tree**: clean
**Shell**: /bin/sh
**Result**: 48 pass, 0 fail

| Check | Proof | Result |
| --- | --- | --- |
| C1 | `walk - montar o DMG gerado e listar os três itens na raiz` | pass (Walked) |
| C2 | `walk - medir a janela de conteúdo e conferir os ícones e legendas no Finder` | pass (Walked) |
| C3 | `run release / ✅ release: bilingual first launch guide` | pass |
| C4 | `walk - ler as três linhas na janela de instalação` | pass (Walked) |
| C5 | `run release / ✅ release: readme line limit` | pass |
| C6 | `run app / PASS  English menu` | pass |
| C7 | `run app / PASS  Portuguese variants` | pass |
| C8 | `run app / PASS  unsupported languages` | pass |
| C9 | `run app / PASS  language precedence` | pass |
| C10 | `walk - abrir General nos dois idiomas e conferir as opções e a seleção` | pass (Walked) |
| C11 | `run app / PASS  app language defaults` | pass |
| C12 | `walk - mudar a seleção e voltar, conferir aviso e botão nos dois idiomas` | pass (Walked) |
| C13 | `walk - clicar em Relaunch Now e reabrir os Ajustes` | pass (Walked) |
| C14 | `walk - trocar sem reabrir, fechar e abrir manualmente` | pass (Walked) |
| C15 | `walk - percorrer as treze superfícies com o pacote em português e comparar o catálogo` | pass (Walked) |
| C16 | `run catalog / PASS missing translation` | pass |
| C17 | `run catalog / PASS unused translation` | pass |
| C18 | `run catalog / PASS workflow` | pass |
| C19 | `run catalog / PASS bundle metadata` | pass |
| C20 | `run app / PASS  localized default filenames` | pass |
| C20 | `run catalog / PASS  initial filename pattern` | pass |
| C20 | `run catalog / PASS  saved filename pattern` | pass |
| C21 | `run app / PASS  filename tokens` | pass |
| C22 | `run catalog / PASS filename help` | pass |
| C23 | `run catalog / PASS accent guard` | pass |
| C24 | `run app / RESULT: all passed` | pass |
| C25 | `run release / ✅ release: selftest result filter` | pass |
| C26 | `run docs / PASS English readme` | pass |
| C27 | `run docs / PASS Portuguese readme` | pass |
| C28 | `run docs / PASS screenshots` | pass |
| C28 | `walk - ler os controles e o guia nas quatro imagens finais do README em inglês` | pass (Walked) |
| C29 | `gh api repos/LucasRuon/printou --jq '[.homepage,.description] / @tsv' / grep -E '^https://lucasruon.github.io/` | pass |
| C30 | `run release / ✅ release: English release notes` | pass |
| C31 | `run docs / PASS roadmap` | pass |
| C32 | `run docs / PASS contributions` | pass |
| C33 | `run site / PASS content` | pass |
| C34 | `run site / PASS browser languages` | pass |
| C35 | `run site / PASS switch` | pass |
| C36 | `run site / PASS persistence` | pass |
| C37 | `run site / PASS query` | pass |
| C38 | `run site / PASS no JavaScript` | pass |
| C39 | `run site / PASS responsive images` | pass |
| C40 | `run site / PASS deployment` | pass |
| C41 | `run app / PASS  recording recovery folder` | pass |
| C41 | `run catalog / PASS language changes` | pass |
| C42 | `run catalog / PASS native language lookup` | pass |
| Build | `swift build` | pass |
| Build | `find scripts Tests -name '*.sh' -print0 / xargs -0 -n1 bash -n` | pass |

## Output

`Run release` - exit 0

```
✅ release: signing tests restore the user’s keychain search list
✅ release: installer resets permissions when a certificate replaces a cdhash
✅ release: installer resets permissions when the certificate changes
✅ release: installer keeps permissions for the same certificate
✅ release: first install leaves permissions untouched
✅ release: installation succeeds even if tccutil fails
✅ release: up-to-date version leaves permissions untouched
✅ release: a newer installed version leaves permissions untouched
✅ release: installer reads the new requirement without access to root staging
✅ release: reinstalling the same ad hoc build leaves permissions untouched
✅ release: installer tests stub tccutil and avoid network access
✅ release: READMEs explain permission persistence
✅ release: READMEs do not describe releases as ad-hoc
✅ release: English README documents the local signing certificate
✅ release: Portuguese README documents the local signing certificate
```

`Run app` - exit 0

```
PASS  settings: filename pattern — Screen 1969-12-31
PASS  settings: persist option in UserDefaults
PASS  HEIC
PASS  settings: scale Retina to 1x — 150 px
PASS  settings: automatic background on all captures — 320×220
PASS  my colors: hex
PASS  English menu — Capture Area
PASS  Portuguese variants
PASS  unsupported languages
PASS  language precedence
PASS  recording recovery folder
PASS  app language defaults
PASS  localized default filenames
PASS  filename tokens
RESULT: all passed
```

`Run catalog` - exit 0

```
PASS  filename tokens
RESULT: all passed
Printou selftest → $TMPDIR/recovery
PASS  bundle language
PASS  saved filename pattern
PASS  English menu — Capture Area
PASS  Portuguese variants
PASS  unsupported languages
PASS  language precedence
PASS  recording recovery folder
PASS  app language defaults
PASS  localized default filenames
PASS  filename tokens
RESULT: all passed
PASS language changes
```

`Run docs` - exit 0

```
PASS English readme
PASS Portuguese readme
PASS screenshots
PASS roadmap
PASS contributions
```

`Run site` - exit 0

```
PASS content
PASS browser languages
PASS switch
PASS persistence
PASS query
PASS no JavaScript
PASS responsive images
PASS deployment
```

`gh api repos/LucasRuon/printou --jq '[.homepage,.description] / @tsv' / grep -E '^https://lucasruon.github.io/` - exit 0

```
https://lucasruon.github.io/printou/	Open-source macOS screenshots and screen recording with scrolling capture, OCR, annotations, GIFs, automatic zoom and video editing.
```
