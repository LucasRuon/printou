# Inglês primeiro verification

**Verdict**: FAIL
**Proofs**: `proofs.md` at 8b8f4b9
**Verifier**: independent sub-agent (author != verifier)

Revisei o intervalo `3da5a4f..8b8f4b9`, os testes e as provas registradas. Os percursos manuais abaixo usam o registro da equipe. Examinei as imagens já salvas sem abrir janelas ou repetir as provas.

## Checks

| Check | Test | Holds |
| --- | --- | --- |
| C1 | walk do volume e cópias em `scripts/make-dmg.sh` | yes |
| C2 | walk de dimensões e `docs/imagens/en/instalacao.png` | no - conteúdo visível de 660×396 pt |
| C3 | `Tests/release-tests.sh` bilingual first launch guide | yes |
| C4 | walk das três linhas e `docs/imagens/en/instalacao.png` | yes |
| C5 | `Tests/release-tests.sh` readme line limit | yes |
| C6 | `SelfTest.swift` English menu e lookup nativo C42 | yes |
| C7 | `SelfTest.swift` Portuguese variants, walk C15 e lookup C42 | yes |
| C8 | `SelfTest.swift` unsupported languages e lookup C42 | yes |
| C9 | `SelfTest.swift` language precedence e os cenários C6–C8 | yes |
| C10 | walk de General nos dois idiomas e opções em `GeneralPane` | yes |
| C11 | `SelfTest.swift` app language defaults | yes |
| C12 | walk do aviso e botão nos dois idiomas | yes |
| C13 | walk de Relaunch Now | yes |
| C14 | walk da troca adiada até a próxima abertura | yes |
| C15 | walk das treze superfícies e comparação do catálogo | yes |
| C16 | `Tests/strings-tests.sh` missing translation | no - há controles usados pelo app fora das expressões |
| C17 | `Tests/strings-tests.sh` unused translation | yes |
| C18 | `Tests/strings-tests.sh` workflow e passo Check translations em `release.yml` | yes |
| C19 | `Tests/strings-tests.sh` bundle metadata e native language lookup | yes |
| C20 | `SelfTest.swift` localized default filenames | no - passa os padrões explicitamente |
| C21 | `SelfTest.swift` filename tokens | yes |
| C22 | `Tests/strings-tests.sh` filename help | yes |
| C23 | `Tests/strings-tests.sh` accent guard | no - injeta apenas ã |
| C24 | `SelfTest.swift` RESULT final e `scripts/check-selftest.sh` via C25 | yes |
| C25 | `Tests/release-tests.sh` selftest result filter | yes |
| C26 | `Tests/docs-tests.py` English readme | yes |
| C27 | `Tests/docs-tests.py` Portuguese readme | yes |
| C28 | `Tests/docs-tests.py` screenshots | no - bytes diferentes não identificam idioma ou conteúdo |
| C29 | `gh api repos/LucasRuon/printou` campos de homepage e descrição registrados | yes |
| C30 | `Tests/release-tests.sh` English release notes | yes |
| C31 | `Tests/docs-tests.py` roadmap | yes |
| C32 | `Tests/docs-tests.py` contributions | yes - cobre a orientação no README, com exceção de publicação documentada abaixo |
| C33 | `Tests/site-tests.py` content e check_page | yes |
| C34 | `Tests/site-tests.py` browser languages | yes |
| C35 | `Tests/site-tests.py` switch | yes |
| C36 | `Tests/site-tests.py` persistence | yes |
| C37 | `Tests/site-tests.py` query | yes |
| C38 | `Tests/site-tests.py` no JavaScript | yes |
| C39 | `Tests/site-tests.py` responsive images | yes |
| C40 | `Tests/site-tests.py` deployment e `pages.yml` Verify the published page | no - o teste lê o YAML e o workflow compara só o HTML |
| C41 | `SelfTest.swift` recording recovery folder | no - leitura no mesmo processo e idioma |
| C42 | `Tests/strings-tests.sh` native language lookup | yes |

## Independent examples

- Executei em memória o resolvedor Swift com `pt-AO, en-GB` e `de-DE, it-IT, pt-MZ`. Ambos escolheram português. `ja, en-AU, pt-BR` escolheu inglês.
- Executei em Node o trecho inicial de `site/language.js`. O navegador com `de, pt-PT` escolheu inglês e com `pt-MZ, ja` escolheu português. A consulta inválida `?lang=it` com idioma salvo português e navegador italiano voltou ao inglês.
- Passei literais novos pelas expressões do verificador de catálogo em memória. O controle `Text("Write now")` foi reconhecido. As cinco formas indicadas em C16 foram ignoradas.

## Publication constraint

C32 orienta contribuições públicas em inglês. O fluxo de publicação informado pela equipe exige português na mensagem de commit, nos títulos de PR e issue e no cabeçalho das notas do PR. O assunto de `8b8f4b9` está em português. A prova cobre a diretriz do README. A exceção se aplica à publicação conduzida por esse fluxo e a equipe não pode reescrever o histórico.

## Findings

| Finding | Evidence | Fix | Closed |
| --- | --- | --- | --- |
| C2 faltam 4 pt de altura na área visível | Em `docs/imagens/en/instalacao.png` a janela tem 1320×856 px e a primeira linha do fundo está em y=64. Sobram 792 px a 2×. Os três títulos cabem. | Ajustar a altura externa do Finder para a barra de 32 pt e medir o conteúdo na nova captura. | df8e2ef C2 |
| C16 novos textos de interface sem tradução passam pelo verificador | `Tests/strings-check.sh:20–22` ignora atribuições de `tf.placeholderString`, `panel.prompt`, `model.status` e literais em `NSTextField(labelWithString:)` e `ContentUnavailableView`. `Tests/strings-tests.sh:16` exercita quatro outras formas. | Reconhecer os controles usados pelo app e testar falha com código 1 e o texto em cada exemplo. | df8e2ef C16 |
| C20 não prova a escolha na ausência do padrão salvo | `SelfTest.swift:720–726` passa o resultado de defaultPattern como pattern explícito. Uma constante em `Settings.swift:476` passaria. | Exercitar o caminho usado por Settings com uma chave ausente nos dois idiomas e com um padrão salvo. | df8e2ef C20 |
| C23 onze caracteres fora do teste | `Tests/strings-tests.sh:29–34` injeta somente ã nas quatro pastas. | Cobrir os doze caracteres definidos no plano e validar o arquivo e a linha de cada violação. | df8e2ef C23 |
| C28 a prova aceita imagens de outro idioma recodificadas | `Tests/docs-tests.py:35–41` compara caminhos, tamanho e desigualdade dos bytes. Conferi visualmente as quatro imagens e elas estão em inglês, inclusive o guia do DMG. | Registrar a inspeção visual das quatro capturas como complemento do teste. | df8e2ef C28 |
| C40 uma versão antiga dos recursos pode passar | `Tests/site-tests.py:142–155` verifica o texto do YAML. A comparação pós-publicação em `pages.yml` cobre só index.html, que pode ficar igual quando muda apenas language.js ou style.css. | Verificar HTTP 200 e conteúdo dos arquivos publicados, inclusive JS e CSS, e vincular a prova pública ao deploy da main. | df8e2ef C40 |
| C41 uma troca de idioma não é exercitada | `SelfTest.swift:700–705` salva e lê um manifesto vazio no mesmo processo. Uma pasta dependente do idioma ainda passaria no idioma que usa Recuperar. | Ler um manifesto legado com segmento em Recuperar nos dois idiomas e validar os dados recuperados. | df8e2ef C41 |
