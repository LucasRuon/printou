# Printou em inglês primeiro, com português, site e leia-me no DMG

**Approved**: 2026-12-18 - user: "Sim, aprovado."

> Build this with **tlc-implement**. Cada critério vira uma verificação com prova; nada das perguntas
> abertas se resolve durante a construção. Testes que abrem janelas (`--selftest-ui`, `make-dmg.sh`,
> que abre o Finder) só numa rodada combinada com o Lucas; no resto, `--selftest` (sem interface) e scripts.

## Problem

O Printou é de código aberto e público no GitHub, mas tudo nele está em português do Brasil: a interface
(o README admite em Limitações: "Interface em português do Brasil."), o README, a descrição do
repositório, as notas de release, os comentários, os logs, a saída do autoteste e as mensagens do
`install.sh`. Quem não lê português não consegue avaliar, instalar nem contribuir. Pedido literal de um
usuário: "altere código, interface e github para English first. Vai aumentar seu alcance, merece. Aí pode
criar um github pages com alternador de Idioma ingles portugues e a UI tbm selecionar pelo idioma do OS ou
por seleção." O `docs/ROADMAP.md` já lista "Internacionalização (hoje só português do Brasil)" como falta.

O projeto não tem página própria: a vitrine é só o README, em português.

Quem baixa o DMG pelo navegador tem o app bloqueado na primeira abertura, porque ele não é notarizado. O
fundo da janela do DMG diz, em duas linhas pequenas, "Na primeira abertura o macOS pede confirmação (o app
não é notarizado): Ajustes do Sistema › Privacidade e Segurança › Abrir Mesmo Assim.", e o passo a passo
completo (incluindo o comando do Terminal) só existe no README. Pedido literal de outra pessoa que usa o app: "Eu nao
li se tem no LEIAME mas tavez ter no dmg junto com outros textos que ja tem que nao eh assinado e como
permitir a execução."

Quando isto sair: o app abre em inglês em qualquer Mac que não esteja em português e em português nos que
estão, e qualquer pessoa troca o idioma em Ajustes; o GitHub (README, descrição, notas de release, código)
está em inglês, com o README também em português; existe uma página em `https://lucasruon.github.io/printou/`
com alternador English/Português; e o DMG traz um arquivo de leia-me, em inglês e português, com o motivo
do bloqueio e os dois jeitos de liberar o app.

## Shape

Reaproveita o mecanismo de localização do próprio macOS (`Bundle.main`, `.lproj`, `AppleLanguages`), o
`make-dmg.sh` e o `make-background.py` existentes, o `release.yml` e o `release-notes.py`; não cria
tradutor próprio. A regra que escolhe o idioma (preferência dos Ajustes + idiomas do sistema → idioma da
interface) e a regra do nome padrão do arquivo ficam em funções puras alcançáveis pelo `--selftest`; a
completude da tradução é conferida por um script em `Tests/` que roda no CI.

**App**

1. abertura do app → `AppDelegate` (exists) - o macOS escolhe entre `en.lproj` e `pt-BR.lproj` (door 1)
   pela chave `AppleLanguages` do domínio do app quando ela existe (door 2), senão pelos idiomas do sistema.
2. `GeneralPane` (exists), em Ajustes › General - o seletor de idioma grava ou apaga `AppleLanguages` em
   `Settings` (exists) e oferece reabrir o app.
3. `Localizable.strings` (door 1) - todo texto de tela, menu, HUD, alerta e da dica do seletor sai do código
   em inglês e é traduzido por ele quando o idioma é português; o `Info.plist` pelo `InfoPlist.strings`.
4. `Output.baseName` (exists) - nome padrão do arquivo segue o idioma; marcadores antigos continuam valendo.
5. `build.sh` (exists) - copia os `.lproj` para `Printou.app/Contents/Resources`.
6. out: `strings-check.sh` (new), em `Tests/`, roda no `release.yml` (exists) e reprova o PR com texto de
   interface sem tradução ou com acento do português fora das traduções.

**GitHub, site e DMG**

7. `README.md` (exists) em inglês e `README.pt-BR.md` (new), com link de um para o outro.
8. `site/` (door 3) - página única estática; `pages.yml` (door 3), em `.github/workflows/`, publica no
   GitHub Pages a cada push na `main` que mexe em `site/`.
9. `make-dmg.sh` (exists) - fundo em inglês gerado pelo `make-background.py` (exists) e o arquivo
   `Read Me - Leia-me.txt` (new) na janela do DMG.
10. `release-notes.py` (exists) - textos fixos das notas em inglês.

```mermaid
flowchart TD
    A["1. AppDelegate (exists): abertura"] --> B{"AppleLanguages (door 2) salva?"}
    B -- sim --> C["escolha salva em Settings (exists)"]
    B -- não --> D["idiomas do sistema (exists)"]
    C --> E["1. en.lproj ou pt-BR.lproj (door 1)"]
    D --> E
    E --> F["3. Localizable.strings (door 1): telas, menus, HUD, alertas"]
    E --> G["4. Output.baseName (exists): nome padrão"]
    H["2. GeneralPane (exists) e Settings (exists)"] -- grava ou apaga AppleLanguages, Relaunch Now --> A
    J["5. build.sh (exists)"] -- copia os .lproj --> E
    K["6. strings-check.sh (new) no release.yml (exists)"] -. reprova texto sem tradução .-> F
    R["7. README.md (exists) e README.pt-BR.md (new)"]
    L["8. site/ (door 3)"] -- push na main --> M["8. pages.yml (door 3): publica no GitHub Pages"]
    N["9. make-dmg.sh (exists) + make-background.py (exists)"] --> O["DMG: Printou.app, Applications, Read Me - Leia-me.txt (new)"]
    P["10. release-notes.py (exists)"] --> Q[notas da release em inglês]
```

**Changes underneath**

| Front | What changes |
| --- | --- |
| idioma de desenvolvimento | `CFBundleDevelopmentRegion` era `pt-BR`, passa a `en` - quem decide a língua de reserva é o macOS |
| saída do autoteste | `RESULTADO: tudo passou` / `FAIL  OCR em português — ...` passam a inglês - o `release.yml` lê as duas linhas (grep do `RESULTADO:` e da falha tolerada do OCR) e muda no mesmo commit |
| logs | linhas do `CaptureLog`/`EditorLog` passam a inglês - o `SelfTestUI` lê `seletor pronto ms=… fotos=… telas=…` com uma regex e muda no mesmo commit |
| ajuste salvo `fileNamePattern` | quem nunca mudou o padrão não tem valor salvo e passa a ter o padrão do idioma; quem salvou um padrão com `{data}`/`{hora}` mantém o texto salvo, e os dois marcadores continuam valendo ao lado de `{date}`/`{time}` - nada a migrar |
| notas de release | `release-notes.py` já aceita `## Release notes` e `## Notas da release`; os textos fixos (`## Instalar ou atualizar`, "Versão de manutenção." etc.) passam a inglês. Releases já publicadas ficam como estão |
| testes dos scripts | `Tests/release-tests.sh` compara textos do `release-notes.py`/`install.sh` e muda junto |
| repositório | descrição em inglês e `homepage` apontando para o site |

Data: none - nenhuma entidade é lida ou gravada; o único valor salvo novo é a chave `AppleLanguages` nos
ajustes do app (door 2), ausente quando a escolha é "System".

## Surface

| Route | In | Out | Status | Who |
| --- | --- | --- | --- | --- |
| `GET https://lucasruon.github.io/printou/` | `?lang=en` ou `?lang=pt` (opcional) | a página única no idioma resolvido | `200`; caminho inexistente → `404` padrão do GitHub Pages | anyone |

`printou://` (API por URL) não muda.

## Landing

| One-way door | Literal shape | Alternative rejected |
| --- | --- | --- |
| 1. Onde moram as traduções | Texto-fonte em inglês no código, como chave (`String(localized: "Capture Area")`, literais de `Text("…")` do SwiftUI); traduções em `Resources/pt-BR.lproj/Localizable.strings` (`"Capture Area" = "Capturar área";`) e `Resources/pt-BR.lproj/InfoPlist.strings`; `Resources/en.lproj/` com `InfoPlist.strings` para o macOS reconhecer o inglês; `CFBundleDevelopmentRegion` = `en`; `build.sh` copia `Resources/*.lproj` para `Contents/Resources/` | Tabela própria em Swift (`[String: String]`): trocaria na hora, mas o SwiftUI não a usaria sozinho, cada `Text` teria de ser embrulhado, e quem traduz não reconhece o formato. String Catalog do SwiftPM (`Bundle.module`): os literais do SwiftUI procuram em `Bundle.main`, então cada `Text` precisaria de `bundle: .module`, e o `build.sh` teria de copiar o bundle de recursos do SwiftPM |
| 2. Onde fica a escolha de idioma | Chave `AppleLanguages` no `UserDefaults.standard` do app: `["en"]` para English, `["pt-BR"]` para Português, chave removida para System. Vale na próxima abertura | Chave própria (`appLanguage`) lida na abertura e copiada para `AppleLanguages`: duas fontes da mesma verdade, e a própria `AppleLanguages` já é a que o macOS lê |
| 3. Site no GitHub Pages | Arquivos estáticos em `site/` (HTML, CSS, JS, sem build), publicados por `.github/workflows/pages.yml` com `actions/upload-pages-artifact` + `actions/deploy-pages` em push na `main` que mexe em `site/**` (e `workflow_dispatch`); Pages do repositório com fonte "GitHub Actions" | Pasta `docs/` na `main` como fonte do Pages: `docs/` já guarda imagens do README, roadmap e notas internas, que passariam a ser publicadas. Branch `gh-pages`: histórico separado, fácil de esquecer de atualizar |

- Nothing else in this change is hard to reverse

## Criteria

### S1: o DMG explica como abrir um app não notarizado (P1)

Quem abre o DMG vê, ao lado do app, um leia-me em inglês e português com o motivo do bloqueio e os dois
jeitos de liberar.

**Acceptance Criteria**

1. WHEN `scripts/make-dmg.sh` termina THEN o volume do DMG SHALL conter na raiz `Printou.app`,
   `Applications` e `Read Me - Leia-me.txt`
2. WHEN alguém abre o DMG THEN a janela do Finder SHALL mostrar os três itens inteiros, sem rolagem, na
   janela de 660×400 pt de conteúdo, sem que um ícone ou nome cubra o texto do fundo
3. The `Read Me - Leia-me.txt` SHALL trazer a parte em inglês e depois a parte em português, separadas por
   uma linha, cada parte com, nesta ordem: por que o macOS bloqueia (o app não é notarizado pela Apple; o
   projeto não tem conta de desenvolvedor paga); o caminho pelos Ajustes ("System Settings › Privacy &
   Security › Open Anyway" / "Ajustes do Sistema › Privacidade e Segurança › Abrir Mesmo Assim"); o
   comando `xattr -dr com.apple.quarantine /Applications/Printou.app`; o aviso de que depois o macOS pede a
   permissão de Gravação de Tela; e o endereço https://lucasruon.github.io/printou/
4. The fundo da janela do DMG SHALL dizer em inglês "Install Printou", "Drag Printou to the Applications
   folder" e uma linha que aponta o `Read Me - Leia-me.txt` para abrir o app pela primeira vez
5. IF o leia-me tem uma linha com mais de 80 caracteres THEN `Tests/release-tests.sh` SHALL falhar
   nomeando a linha (o TextEdit abre o `.txt` sem quebrar linha numa janela estreita)

### S2: o app em inglês e português, pelo sistema ou pelos Ajustes (P1)

O app abre no idioma do Mac (português quando o Mac está em português, inglês em qualquer outro) e a
pessoa pode fixar o idioma em Ajustes.

**Acceptance Criteria**

6. WHEN o app abre sem escolha salva e com `en-US` como primeiro idioma do sistema THEN SHALL mostrar o
   menu da barra em inglês (ex.: "Capture Area" no lugar de "Capturar área")
7. WHEN o app abre sem escolha salva e com o primeiro idioma do sistema começando por `pt` THEN SHALL
   mostrar a interface em português, com os mesmos textos de hoje
   - `pt-BR` → português; `pt-PT` → português (a tradução é a do Brasil)
8. IF o primeiro idioma do sistema não é inglês nem português THEN a interface SHALL estar em inglês
   - `es-ES` → inglês; `fr-FR` seguido de `pt-BR` na lista do sistema → português (o macOS usa o primeiro
     idioma da lista que o app tem)
9. The regra que resolve o idioma (lista de idiomas do sistema + escolha salva → `en` ou `pt-BR`) SHALL
   ser uma função que o `--selftest` chama com os casos dos critérios 6, 7, 8 e 11
10. WHEN a pessoa abre Ajustes › General THEN o painel SHALL mostrar o controle "Language" ("Idioma" em
    português) com as opções "System" ("Sistema"), "English" e "Português" - os nomes das duas línguas
    sempre na própria língua - com marcada a opção salva, ou "System" quando não há escolha salva
11. WHEN a pessoa escolhe "English" ou "Português" THEN o app SHALL gravar `AppleLanguages` = `["en"]` ou
    `["pt-BR"]`; ao escolher "System", SHALL remover a chave
12. WHEN a escolha muda para um idioma diferente do que está na tela THEN o painel SHALL mostrar, logo
    abaixo do controle, "Relaunch Printou to use the new language." e o botão "Relaunch Now" (no idioma
    atual da tela)
13. WHEN a pessoa usa "Relaunch Now" THEN o app SHALL fechar e abrir de novo já no idioma escolhido, com a
    janela de Ajustes fechada
14. IF a pessoa muda a escolha e não reabre THEN o app SHALL continuar no idioma atual e abrir no idioma
    escolhido na próxima vez
15. WHILE a interface está em português the app SHALL mostrar em português, iguais aos de hoje, os textos
    de menus, Ajustes, boas-vindas, editor de imagem e de vídeo, barras de gravação e de captura, acesso
    rápido, histórico, imagens fixadas, HUD, alertas e a dica do seletor
16. IF um texto de interface no código não tem tradução THEN `Tests/strings-check.sh` SHALL sair com
    código 1 e listar o texto (tradução = entrada no `Resources/pt-BR.lproj/Localizable.strings`)
17. IF uma entrada do `Localizable.strings` não é usada no código THEN `Tests/strings-check.sh` SHALL sair
    com código 1 e listar a entrada
18. WHEN um PR é aberto ou atualizado THEN o `.github/workflows/release.yml` SHALL rodar
    `Tests/strings-check.sh` e reprovar o PR quando ele sai com código 1
19. WHEN o macOS pede a permissão de câmera ou microfone THEN o pedido SHALL estar no idioma da interface
    (`NSCameraUsageDescription`, `NSMicrophoneUsageDescription`), assim como os nomes dos tipos de
    documento ("Image"/"Imagem", "Printou Project"/"Projeto do Printou", "Video"/"Vídeo")
20. WHEN não há padrão de nome salvo THEN o nome padrão do arquivo SHALL ser `Printou {date} at {time}` em
    inglês e `Printou {date} às {time}` em português
    - inglês, 18/12/2026 10:05:09 → `Printou 2026-12-18 at 10.05.09`; português → `Printou 2026-12-18 às 10.05.09`
21. IF o padrão salvo usa `{data}` ou `{hora}` THEN `Output.baseName` SHALL trocá-los como hoje, e
    `{date}`/`{time}` valem do mesmo jeito
    - `"Shot {data} {hora}"` → `Shot 2026-12-18 10.05.09`; `"Shot {date} {time} {app}"` → `Shot 2026-12-18 10.05.09 Safari`
22. The Ajustes SHALL mostrar os marcadores do nome do arquivo como `{date}`, `{time}` e `{app}` nos dois
    idiomas
23. IF sobra texto em português no código THEN `Tests/strings-check.sh` SHALL sair com código 1 e listar
    arquivo e linha - "texto em português" é uma letra com acento (`ã õ ç á é í ó ú â ê ô à`) em
    `Sources/`, `scripts/`, `Tests/` ou `.github/`, fora do `pt-BR.lproj`, do texto de teste do OCR em
    português, da parte em português do leia-me e da lista de letras do próprio verificador
24. WHEN o `--selftest` termina THEN a última linha SHALL ser `RESULT: all passed` ou `RESULT: <n>
    failure(s)`
25. WHEN o autoteste roda no CI THEN o `.github/workflows/release.yml` SHALL aceitar o novo formato e
    continuar tolerando só a falha do OCR em português na VM do runner (`CRImageReaderError error 9`)

### S3: o GitHub em inglês primeiro (P1)

Quem chega ao repositório lê tudo em inglês e acha a versão em português a um clique.

**Acceptance Criteria**

26. The `README.md` SHALL estar em inglês, com o conteúdo de hoje atualizado (sem a limitação "Interface em
    português do Brasil." e com os dois idiomas em Recursos), e com o link "Português" no topo para
    `README.pt-BR.md`
27. The `README.pt-BR.md` SHALL ter o mesmo conteúdo em português e o link "English" no topo para
    `README.md`
28. The README em inglês SHALL mostrar versões em inglês de `docs/imagens/destaque.jpg`,
    `docs/imagens/editor-video.jpg`, `docs/imagens/ajustes.png` e `docs/imagens/instalacao.png` (esta com o
    fundo novo e o leia-me do S1), e o README em português SHALL usar as atuais
29. WHEN alguém abre a página do repositório THEN a descrição SHALL estar em inglês e o campo de site
    SHALL ser https://lucasruon.github.io/printou/
30. WHEN o `.github/workflows/release.yml` publica uma release THEN as notas SHALL ter os textos fixos em
    inglês: "## Install or update", o aviso de reinstalação e de permissão, "SHA-256 of
    `Printou-<version>.dmg`" e "Maintenance release." quando não há notas
31. The `docs/ROADMAP.md` SHALL estar em inglês, sem a linha de internacionalização em "Falta fazer"
32. WHEN um PR, commit ou issue do projeto é escrito daqui em diante THEN SHALL estar em inglês, e o
    README SHALL orientar `## Release notes` como a seção das notas

### S4: a página do Printou com alternador English/Português (P2)

Uma página única em https://lucasruon.github.io/printou/ que apresenta o app e leva ao download.

**Acceptance Criteria**

33. WHEN alguém abre https://lucasruon.github.io/printou/ THEN a página SHALL mostrar, nesta ordem: nome,
    frase de destaque e imagem do app; botão de download que leva a
    https://github.com/LucasRuon/printou/releases/latest; recursos (captura, gravação, editor de imagem,
    editor de vídeo, resto, como no README); instalação (o comando do Terminal, o DMG e como liberar o app
    não notarizado, com os caminhos do critério 3); atalhos padrão; requisitos (macOS 26+, Apple Silicon);
    e rodapé com link para o repositório e a licença MIT
34. WHEN a página abre sem `?lang=` e sem escolha salva THEN SHALL estar em português se o primeiro idioma
    de `navigator.languages` começa com `pt`, e em inglês em qualquer outro caso
    - `pt-BR` → português; `pt-PT` → português; `en-GB` → inglês; `es` → inglês
35. WHEN a pessoa usa o alternador "EN / PT" no topo THEN a página SHALL trocar todos os textos, as imagens
    e o `<html lang>` (`en` ou `pt-BR`) sem recarregar e sem mudar a posição de rolagem
36. WHEN a pessoa escolhe um idioma no alternador THEN a página SHALL guardar a escolha no `localStorage`,
    e nas visitas seguintes ela vale acima do idioma do navegador
37. WHEN a página abre com `?lang=pt` ou `?lang=en` THEN SHALL estar nesse idioma, acima da escolha salva e
    do navegador
    - `?lang=pt` → português; `?lang=en` → inglês; `?lang=de` → segue o critério 34
38. IF o JavaScript está desligado THEN a página SHALL mostrar todo o conteúdo em inglês
39. The página SHALL caber sem rolagem horizontal de 375 px a 1440 px de largura, com as imagens em inglês
    no inglês e as atuais no português
40. WHEN um push na `main` muda algo em `site/` THEN o workflow pages.yml SHALL publicar a página, e
    https://lucasruon.github.io/printou/ SHALL responder 200 com a versão nova

## Out of scope

| Excluded | Why |
| --- | --- |
| Trocar o idioma do app na hora, sem reabrir | Lucas escolheu reabrir o app; trocar na hora exige refazer cada texto aberto |
| Outros idiomas além de inglês e português | não foi pedido; o mecanismo da door 1 aceita mais `.lproj` depois |
| Páginas de documentação por recurso no site | Lucas escolheu página única |
| Script ou app no DMG que libera o Printou sozinho | o pedido é instrução; um script baixado também vem em quarentena |
| Notarização | depende de conta de desenvolvedor paga (já no roadmap) |
| Traduzir `docs/interno` | Lucas escolheu tirar do repositório, e ele já não está no git |
| Reescrever releases e commits já publicados | histórico; o inglês vale daqui em diante |
| Renomear o app "Printou" | não foi pedido |
| Domínio próprio para o site | não foi pedido; fica `lucasruon.github.io/printou` |

## Assumptions

| Assumption | Chosen default | Rationale | Confirmed? |
| --- | --- | --- | --- |
| Até onde vai "código em inglês" | Tudo público: interface, comentários, logs, autoteste, scripts, README, notas de release e, daqui em diante, commits e PRs em inglês; `.specs` continua em português | "\"Código em inglês\": até onde vai?" → "Tudo público (Recomendado)" | y |
| O que acontece ao trocar o idioma em Ajustes | Pede para reabrir o app, com botão "Relaunch Now" | "Quando alguém troca o idioma em Ajustes, o que acontece?" → "Reabrir o app (Recomendado)" | y |
| Formato das instruções no DMG | Um arquivo `Read Me - Leia-me.txt`, inglês e depois português; fundo do DMG em inglês | "Como devem vir as instruções de abrir um app não notarizado?" → "Um arquivo, EN + PT (Recomendado)" | y |
| Conteúdo do site | Página única com alternador EN/PT e idioma inicial pelo navegador | "O que a página do GitHub Pages deve ter?" → "Página única (Recomendado)" | y |
| Nome padrão do arquivo | Segue o idioma: `Printou {date} at {time}` em inglês, `Printou {date} às {time}` em português; padrão salvo é mantido | "Com o app em inglês, qual deve ser o padrão?" → "Segue o idioma (Recomendado)" | y |
| Imagens do README e do site | Refeitas em inglês (destaque, editor de vídeo, Ajustes, janela do DMG) numa rodada combinada com o Lucas; as atuais ficam no README e no site em português | "As imagens do README e do site mostram a interface em português. O que fazer?" → "Refazer em inglês (Recomendado)" | y |
| `docs/interno` (comparação com o CleanShot, engenharia reversa) | Fora do repositório. Já está: `docs/interno/` consta do `.gitignore` e nunca foi commitado (`git ls-files docs/interno` vazio), então nada muda; o comentário em `StudioZoom.swift` que cita `docs/engenharia-reversa.md` perde a citação ao ir para o inglês | "O que fazer com docs/interno?" → "Tirar do repositório" | y |
| Ordem com o plano `permissao-entre-atualizacoes` (AD-005, assinatura autoassinada) | Os dois mexem em `build.sh`, `make-dmg.sh`, `install.sh`, `release.yml` e README. Este é construído depois daquele, traduzindo também o que ele escrever; o leia-me do DMG continua dizendo "não notarizado", que segue verdade com o certificado autoassinado | evita conflito nos mesmos arquivos; aquele corrige uma perda de permissões que afeta quem já usa | n |
| Idioma de reserva | Inglês para qualquer idioma do sistema que não seja inglês nem português | é o "English first" do pedido | n |
| Português de Portugal | Usa a tradução do Brasil | só existe uma tradução em português | n |
| Versão | 1.3.0 (recurso novo) | o `release.yml` exige versão nova quando o DMG muda | n |
| Ligar o GitHub Pages no repositório | Feito na implementação, com fonte "GitHub Actions", e o site preenchido como homepage do repositório | é ação no GitHub que este plano aprovado autoriza | n |

**Open questions:** none - all resolved or logged above.

## Differences from the source

None - the product matches the source

## Sources

- Pedido encaminhado pelo Lucas em 2026-12-18 (duas pessoas que usam o app), citado em Problem - binding - escopo: inglês primeiro, site EN/PT, idioma do app pelo sistema ou pela escolha, instruções no DMG
- `.specs/STATE.md` AD-006 e AD-007 - as decisões deste plano que valem para os próximos
- `README.md`, `scripts/make-dmg.sh`, `scripts/dmg/background.png`, `Resources/Info.plist`, `.github/workflows/release.yml` em `f14af79` - o estado atual que muda
