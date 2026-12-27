# English first checks

Build: `swift build`; `find scripts Tests -name '*.sh' -print0 | xargs -0 -n1 bash -n`
Run app: `.build/debug/Printou --selftest .build/english-selftest`
Run release: `bash Tests/release-tests.sh`
Run catalog: `bash Tests/strings-tests.sh`
Run site: `python3 Tests/site-tests.py`
Run docs: `python3 Tests/docs-tests.py`
Plan: `.specs/features/ingles-primeiro/plan.md`

42 checks in 4 slices · 3 one-way doors · 0 open, of which 0 block

## Checks

### S1: o DMG explica como abrir um app não notarizado (P1)

**C1** - WHEN `scripts/make-dmg.sh` termina THEN o volume do DMG SHALL conter na raiz `Printou.app`, `Applications` e `Read Me - Leia-me.txt` (AC 1)
Proof: walk - montar o DMG gerado e listar os três itens na raiz

**C2** - WHEN alguém abre o DMG THEN a janela do Finder SHALL mostrar os três itens inteiros, sem rolagem, na janela de 660×400 pt de conteúdo, sem que um ícone ou nome cubra o texto do fundo (AC 2)
Proof: walk - medir a janela de conteúdo e conferir os ícones e legendas no Finder

**C3** - The `Read Me - Leia-me.txt` SHALL trazer a parte em inglês e depois a parte em português, separadas por uma linha, cada parte com, nesta ordem: por que o macOS bloqueia (o app não é notarizado pela Apple; o projeto não tem conta de desenvolvedor paga); o caminho pelos Ajustes ("System Settings › Privacy & Security › Open Anyway" / "Ajustes do Sistema › Privacidade e Segurança › Abrir Mesmo Assim"); o comando `xattr -dr com.apple.quarantine /Applications/Printou.app`; o aviso de que depois o macOS pede a permissão de Gravação de Tela; e o endereço https://lucasruon.github.io/printou/ (AC 3)
Proof: run release | ✅ release: bilingual first launch guide

**C4** - The fundo da janela do DMG SHALL dizer em inglês "Install Printou", "Drag Printou to the Applications folder" e uma linha que aponta o `Read Me - Leia-me.txt` para abrir o app pela primeira vez (AC 4)
Proof: walk - ler as três linhas na janela de instalação

**C5** - IF o leia-me tem uma linha com mais de 80 caracteres THEN `Tests/release-tests.sh` SHALL falhar nomeando a linha (o TextEdit abre o `.txt` sem quebrar linha numa janela estreita) (AC 5)
Proof: run release | ✅ release: readme line limit

### S2: o app em inglês e português, pelo sistema ou pelos Ajustes (P1)

**C6** - WHEN o app abre sem escolha salva e com `en-US` como primeiro idioma do sistema THEN SHALL mostrar o menu da barra em inglês (ex.: "Capture Area" no lugar de "Capturar área") (AC 6)
Proof: run app | PASS  English menu

**C7** - WHEN o app abre sem escolha salva e com o primeiro idioma do sistema começando por `pt` THEN SHALL mostrar a interface em português, com os mesmos textos de hoje - `pt-BR` → português; `pt-PT` → português (a tradução é a do Brasil) (AC 7)
Proof: run app | PASS  Portuguese variants

**C8** - IF o primeiro idioma do sistema não é inglês nem português THEN a interface SHALL estar em inglês - `es-ES` → inglês; `fr-FR` seguido de `pt-BR` na lista do sistema → português (o macOS usa o primeiro idioma da lista que o app tem) (AC 8)
Proof: run app | PASS  unsupported languages

**C9** - The regra que resolve o idioma (lista de idiomas do sistema + escolha salva → `en` ou `pt-BR`) SHALL ser uma função que o `--selftest` chama com os casos dos critérios 6, 7, 8 e 11 (AC 9)
Proof: run app | PASS  language precedence

**C10** - WHEN a pessoa abre Ajustes › General THEN o painel SHALL mostrar o controle "Language" ("Idioma" em português) com as opções "System" ("Sistema"), "English" e "Português" - os nomes das duas línguas sempre na própria língua - com marcada a opção salva, ou "System" quando não há escolha salva (AC 10)
Proof: walk - abrir General nos dois idiomas e conferir as opções e a seleção

**C11** - WHEN a pessoa escolhe "English" ou "Português" THEN o app SHALL gravar `AppleLanguages` = `["en"]` ou `["pt-BR"]`; ao escolher "System", SHALL remover a chave (AC 11)
Proof: run app | PASS  app language defaults

**C12** - WHEN a escolha muda para um idioma diferente do que está na tela THEN o painel SHALL mostrar, logo abaixo do controle, "Relaunch Printou to use the new language." e o botão "Relaunch Now" (no idioma atual da tela) (AC 12)
Proof: walk - mudar a seleção e voltar, conferir aviso e botão nos dois idiomas

**C13** - WHEN a pessoa usa "Relaunch Now" THEN o app SHALL fechar e abrir de novo já no idioma escolhido, com a janela de Ajustes fechada (AC 13)
Proof: walk - clicar em Relaunch Now e reabrir os Ajustes

**C14** - IF a pessoa muda a escolha e não reabre THEN o app SHALL continuar no idioma atual e abrir no idioma escolhido na próxima vez (AC 14)
Proof: walk - trocar sem reabrir, fechar e abrir manualmente

**C15** - WHILE a interface está em português the app SHALL mostrar em português, iguais aos de hoje, os textos de menus, Ajustes, boas-vindas, editor de imagem e de vídeo, barras de gravação e de captura, acesso rápido, histórico, imagens fixadas, HUD, alertas e a dica do seletor (AC 15)
Proof: walk - percorrer as treze superfícies com o pacote em português e comparar o catálogo

**C16** - IF um texto de interface no código não tem tradução THEN `Tests/strings-check.sh` SHALL sair com código 1 e listar o texto (tradução = entrada no `Resources/pt-BR.lproj/Localizable.strings`) (AC 16)
Proof: run catalog | PASS missing translation

**C17** - IF uma entrada do `Localizable.strings` não é usada no código THEN `Tests/strings-check.sh` SHALL sair com código 1 e listar a entrada (AC 17)
Proof: run catalog | PASS unused translation

**C18** - WHEN um PR é aberto ou atualizado THEN o `.github/workflows/release.yml` SHALL rodar `Tests/strings-check.sh` e reprovar o PR quando ele sai com código 1 (AC 18)
Proof: run catalog | PASS workflow

**C19** - WHEN o macOS pede a permissão de câmera ou microfone THEN o pedido SHALL estar no idioma da interface (`NSCameraUsageDescription`, `NSMicrophoneUsageDescription`), assim como os nomes dos tipos de documento ("Image"/"Imagem", "Printou Project"/"Projeto do Printou", "Video"/"Vídeo") (AC 19)
Proof: run catalog | PASS bundle metadata

**C20** - WHEN não há padrão de nome salvo THEN o nome padrão do arquivo SHALL ser `Printou {date} at {time}` em inglês e `Printou {date} às {time}` em português - inglês, 18/12/2026 10:05:09 → `Printou 2026-12-18 at 10.05.09`; português → `Printou 2026-12-18 às 10.05.09` (AC 20)
Proof: run app | PASS  localized default filenames
Proof: run catalog | PASS  initial filename pattern
Proof: run catalog | PASS  saved filename pattern

**C21** - IF o padrão salvo usa `{data}` ou `{hora}` THEN `Output.baseName` SHALL trocá-los como hoje, e `{date}`/`{time}` valem do mesmo jeito - `"Shot {data} {hora}"` → `Shot 2026-12-18 10.05.09`; `"Shot {date} {time} {app}"` → `Shot 2026-12-18 10.05.09 Safari` (AC 21)
Proof: run app | PASS  filename tokens

**C22** - The Ajustes SHALL mostrar os marcadores do nome do arquivo como `{date}`, `{time}` e `{app}` nos dois idiomas (AC 22)
Proof: run catalog | PASS filename help

**C23** - IF sobra texto em português no código THEN `Tests/strings-check.sh` SHALL sair com código 1 e listar arquivo e linha - "texto em português" é uma letra com acento (`ã õ ç á é í ó ú â ê ô à`) em `Sources/`, `scripts/`, `Tests/` ou `.github/`, fora do `pt-BR.lproj`, do texto de teste do OCR em português, da parte em português do leia-me e da lista de letras do próprio verificador (AC 23)
Proof: run catalog | PASS accent guard

**C24** - WHEN o `--selftest` termina THEN a última linha SHALL ser `RESULT: all passed` ou `RESULT: <n> failure(s)` (AC 24)
Proof: run app | RESULT: all passed

**C25** - WHEN o autoteste roda no CI THEN o `.github/workflows/release.yml` SHALL aceitar o novo formato e continuar tolerando só a falha do OCR em português na VM do runner (`CRImageReaderError error 9`) (AC 25)
Proof: run release | ✅ release: selftest result filter

### S3: o GitHub em inglês primeiro (P1)

**C26** - The `README.md` SHALL estar em inglês, com o conteúdo de hoje atualizado (sem a limitação "Interface em português do Brasil." e com os dois idiomas em Recursos), e com o link "Português" no topo para `README.pt-BR.md` (AC 26)
Proof: run docs | PASS English readme

**C27** - The `README.pt-BR.md` SHALL ter o mesmo conteúdo em português e o link "English" no topo para `README.md` (AC 27)
Proof: run docs | PASS Portuguese readme

**C28** - The README em inglês SHALL mostrar versões em inglês de `docs/imagens/destaque.jpg`, `docs/imagens/editor-video.jpg`, `docs/imagens/ajustes.png` e `docs/imagens/instalacao.png` (esta com o fundo novo e o leia-me do S1), e o README em português SHALL usar as atuais (AC 28)
Proof: run docs | PASS screenshots
Proof: walk - ler os controles e o guia nas quatro imagens finais do README em inglês

**C29** - WHEN alguém abre a página do repositório THEN a descrição SHALL estar em inglês e o campo de site SHALL ser https://lucasruon.github.io/printou/ (AC 29)
Proof: `gh api repos/LucasRuon/printou --jq '[.homepage,.description] | @tsv' | grep -E '^https://lucasruon.github.io/printou/[[:space:]].*macOS.*screen'`

**C30** - WHEN o `.github/workflows/release.yml` publica uma release THEN as notas SHALL ter os textos fixos em inglês: "## Install or update", o aviso de reinstalação e de permissão, "SHA-256 of `Printou-<version>.dmg`" e "Maintenance release." quando não há notas (AC 30)
Proof: run release | ✅ release: English release notes

**C31** - The `docs/ROADMAP.md` SHALL estar em inglês, sem a linha de internacionalização em "Falta fazer" (AC 31)
Proof: run docs | PASS roadmap

**C32** - WHEN um PR, commit ou issue do projeto é escrito daqui em diante THEN SHALL estar em inglês, e o README SHALL orientar `## Release notes` como a seção das notas (AC 32)
Proof: run docs | PASS contributions

### S4: a página do Printou com alternador English/Português (P2)

**C33** - WHEN alguém abre https://lucasruon.github.io/printou/ THEN a página SHALL mostrar, nesta ordem: nome, frase de destaque e imagem do app; botão de download que leva a https://github.com/LucasRuon/printou/releases/latest; recursos (captura, gravação, editor de imagem, editor de vídeo, resto, como no README); instalação (o comando do Terminal, o DMG e como liberar o app não notarizado, com os caminhos do critério 3); atalhos padrão; requisitos (macOS 26+, Apple Silicon); e rodapé com link para o repositório e a licença MIT (AC 33)
Proof: run site | PASS content

**C34** - WHEN a página abre sem `?lang=` e sem escolha salva THEN SHALL estar em português se o primeiro idioma de `navigator.languages` começa com `pt`, e em inglês em qualquer outro caso - `pt-BR` → português; `pt-PT` → português; `en-GB` → inglês; `es` → inglês (AC 34)
Proof: run site | PASS browser languages

**C35** - WHEN a pessoa usa o alternador "EN / PT" no topo THEN a página SHALL trocar todos os textos, as imagens e o `<html lang>` (`en` ou `pt-BR`) sem recarregar e sem mudar a posição de rolagem (AC 35)
Proof: run site | PASS switch

**C36** - WHEN a pessoa escolhe um idioma no alternador THEN a página SHALL guardar a escolha no `localStorage`, e nas visitas seguintes ela vale acima do idioma do navegador (AC 36)
Proof: run site | PASS persistence

**C37** - WHEN a página abre com `?lang=pt` ou `?lang=en` THEN SHALL estar nesse idioma, acima da escolha salva e do navegador - `?lang=pt` → português; `?lang=en` → inglês; `?lang=de` → segue o critério 34 (AC 37)
Proof: run site | PASS query

**C38** - IF o JavaScript está desligado THEN a página SHALL mostrar todo o conteúdo em inglês (AC 38)
Proof: run site | PASS no JavaScript

**C39** - The página SHALL caber sem rolagem horizontal de 375 px a 1440 px de largura, com as imagens em inglês no inglês e as atuais no português (AC 39)
Proof: run site | PASS responsive images

**C40** - WHEN um push na `main` muda algo em `site/` THEN o workflow pages.yml SHALL publicar a página, e https://lucasruon.github.io/printou/ SHALL responder 200 com a versão nova (AC 40)
Proof: run site | PASS deployment


**C41** - Após trocar de idioma, uma gravação interrompida continua disponível na pasta original Recuperar (AC 14)
Proof: run app | PASS  recording recovery folder
Proof: run catalog | PASS language changes

**C42** - O bundle em cada um dos cinco cenários de C6 a C8 resolve a chave do menu, as permissões e os três nomes de documentos no idioma esperado (AC 19)
Proof: run catalog | PASS native language lookup

## Coverage

| Set (size) | Member -> proof | Unproven |
| --- | --- | --- |
| Landing (3) | .lproj C15 C19 · AppleLanguages C11 · Pages C40 | - |
| GET /printou/ (2) | 200 C33 C40 · 404 C40 em servidor estático | - |
| DMG (3) | app C1 C2 · link C1 C2 · guia C1 C2 C3 C5 | - |
| App (8) | en-US C6 · pt-BR C7 · pt-PT C7 · es-ES C8 · fr-FR,pt-BR C8 · System C11 · en C11 · pt-BR C11 | - |
| Interface (13) | menu C6 C15 · ajustes C10 C15 · boas-vindas C15 · imagem C15 · vídeo C15 · gravação C15 · captura C15 · acesso rápido C15 · histórico C15 · fixadas C15 · HUD C15 · alertas C15 · dica C15 | - |
| Info (5) | câmera C19 · microfone C19 · imagem C19 · projeto C19 · vídeo C19 | - |
| Marcadores (5) | data C21 · hora C21 · date C21 C22 · time C21 C22 · app C21 C22 | - |
| Build (3) | app C19 · selftest C9 C24 · CI C18 C25 | - |
| Imagens (4) | destaque C28 C39 · vídeo C28 C39 · ajustes C28 C39 · instalação C28 C39 | - |
| Navegador (4) | pt-BR C34 · pt-PT C34 · en-GB C34 · es C34 | - |
| Query (3) | en C37 · pt C37 · de C37 | - |

## Swept

- validation: C5 C16 C17 C23 C37
- failure modes: C8 C25
- idempotency: C11 C36
- authorization: existing - Pages usa permissões do workflow, página pública
- concurrency: C40
- data lifecycle: C11 C14 C21 C36
- dependency failure: C38
- state transitions: C12 C13 C14 C35
- observability: C23 C24 C25

## Handoff

- **Settled mid-build:** "1 - siim, 2 - sim, 3 - siim" (rodada com janelas, branch isolada em paralelo com permissões, divisão entre agentes). "Sim, integrar a main na branch do #26" (merge de origin/main na english-first).
- **Dispatched:** site, scripts, selftests em 3da5a4f returned. Preparação de tradução da dependência 9c7c665 em arquivos temporários por scripts, site e selftests returned. Verifier em 8b8f4b9 returned. Screens em df8e2ef returned. Screens rodada 2 em b242662 returned
- **Boundary:** base 1b15820 após o #24, resolução em b242662. C1-C42 em b242662 (48 provas passaram, sete achados de 8b8f4b9 resolvidos). A versão 1.3.0 usa build 8, reservando o 7 para a 1.2.4. O Pages já está configurado com fonte workflow. A publicação e a conferência externa de C40 dependem do merge em main.
- **Abandoned:** a barra de caminho do Finder cobriu a linha de orientação na primeira montagem. Agora a janela esconde a barra e a linha fica acima dessa área. Uma rodada simultânea do OCR local retornou erro 1, que falha no CI. Rodando sozinho passou.
- **Walked:** C1 C2 C4 — montei o DMG somente para leitura. Encontrei Printou.app, o link Applications e Read Me - Leia-me.txt na raiz. No Finder medi 660×432 com barra de título. A imagem final tem 1320×864 px, dos quais 64 px são a barra de título. Restam 660×400 pt de conteúdo a 2×, sem barra de caminho, status ou rolagem. Conferi os três itens e os textos “Install Printou”, “Drag Printou to the Applications folder” e “Opening Printou for the first time? See Read Me - Leia-me.txt” inteiros. Imagem em docs/imagens/en/instalacao.png.
- C10 C12 C13 C14 — em uma cópia com domínio temporário, abri Settings › General › Language. O seletor em English ofereceu System, English e Português. Escolhi Português e li “Relaunch Printou to use the new language.”. Pressionei Relaunch Now, o processo 62999 terminou e o 63300 iniciou sem janela. Reabri Ajustes › Geral › Idioma. Português estava marcado. Ao selecionar English apareceu “Reabra o Printou para usar o novo idioma.” e “Reabrir agora”. Escolher Sistema removeu a chave e o aviso. Selecionei English de novo, continuei em Geral e fechei sem o botão. Abri manualmente e vi General com English marcado.
- C15 — no pacote pt-BR, conferi a árvore de acessibilidade das boas-vindas, Ajustes, editor com Overview.png, vídeo Nimbus.mp4 e a barra Tudo em um. Em uma cópia de teste com os mesmos componentes chamei o item do menu (Capturar área), a dica (Arraste para selecionar…), a preparação de gravação (Gravar vídeo), o histórico (Nenhuma captura ainda), o menu de acesso rápido (Quick Look (Espaço)), o de fixadas (Opacidade), o HUD (Nenhuma imagem fixada) e o alerta de limpeza (Limpar o histórico?, Cancelar). Comparei os textos com o catálogo e a base. Os 37 casos de --selftest-ui passaram no binário isolado PrintouTeste.
- C28 C33-C40 — refiz as quatro capturas em inglês com dados sintéticos. Li Save As e Done em destaque.jpg, Trim e Entire Video em editor-video.jpg, General e Language em ajustes.png e Install Printou e Read Me - Leia-me.txt em instalacao.png. As versões originais ficaram intactas. Abri a página local em Chromium, conferi o destaque, troquei EN/PT e conferi a versão móvel. Testes com URLs, armazenamento, JS desligado e 14 larguras, mais a montagem e o contrato de publicação da Action.
- C2 C28 C39 — salvei a área útil do Finder no pacote final e as oito imagens servidas pelo site no Chromium a partir do currentSrc de cada idioma. Todas foram abertas no tamanho natural.
- C2 C28 C39 — na integração do #24, testei um DMG com certificado temporário, confirmei o requisito e as traduções do pacote, verifiquei o hash e refiz as nove capturas. As nove passaram na rodada 2. A release oficial 1.2.4 foi conferida separadamente.
