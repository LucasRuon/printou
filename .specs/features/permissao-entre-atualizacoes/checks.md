# Permissões que sobrevivem à atualização — checks

Build: `swift build`; `find scripts Tests -name '*.sh' -print0 | xargs -0 -n1 bash -n`
Run release: `bash Tests/release-tests.sh`
Plan: `.specs/features/permissao-entre-atualizacoes/plan.md`

25 checks in 3 slices · 2 one-way doors · 0 open, of which 0 block

> `Tests/release-tests.sh` roda sem rede e nunca toca no Keychain de login nem no TCC real: o certificado de
> teste nasce num keychain temporário (apagado no fim) e `tccutil`, `curl`, `hdiutil`, `open`, `osascript` e
> `pgrep` do `install.sh` são dublês no `PATH`. C15 e C16 são verificações manuais com o Lucas (pedem
> permissão do macOS); C15 só depois de a 1.2.4 ser publicada.

## Checks

### S1 - release e build local assinados com o mesmo certificado

**C1** - `scripts/make-signing-cert.sh <pasta>` com um keychain sem certificado "Printou" sai `0`, deixa a identidade "Printou" utilizável pelo `codesign` (um executável assinado com ela mostra em `codesign -d -r-` `certificate leaf = H"<sha1>"`) e grava `printou-assinatura.p12` na pasta pedida, fora do repositório; o keychain de destino é escolhido por `PRINTOU_KEYCHAIN`, com o de login como padrão (AC 1)
Proof: run release | ✅ release: certificado criado assina e exporta o p12

**C2** - Rodado de novo com o "Printou" já no keychain, o script sai `1` e o keychain continua com exatamente 1 certificado "Printou", com o mesmo SHA-1 de antes (AC 2)
Proof: run release | ✅ release: certificado existente não é recriado

**C3** - O repositório não versiona chave privada: `git check-ignore` cobre `x.p12`, e `git ls-files` não lista nenhum `*.p12` nem `*.key` (AC 3)
Proof: `git check-ignore -q x.p12 && ! git ls-files | grep -Eq '\.(p12|key)$'`

**C4** - Sem `PRINTOU_SIGN_IDENTITY`, a escolha de identidade do `build.sh` dá "Printou" quando ele e um Apple Development estão disponíveis; só Apple Development → Apple Development e aviso de que as permissões não persistem; nenhum → ad-hoc (`-`) e o mesmo aviso; e o app assinado com "Printou" mostra `designated => identifier "app.printou.Printou" and certificate leaf = H"<sha1>"` (AC 4)
Proof: run release | ✅ release: identidade Printou vence o Apple Development
Proof: run release | ✅ release: só Apple Development usa ele e avisa
Proof: run release | ✅ release: sem certificado assina ad-hoc e avisa
Proof: run release | ✅ release: app assinado com Printou tem o requisito do certificado

**C5** - Dois bundles `app.printou.Printou` com executáveis diferentes, assinados com o mesmo "Printou", imprimem o mesmo requisito em `codesign -d -r-` (AC 5)
Proof: run release | ✅ release: binários diferentes com o mesmo certificado têm o mesmo requisito

**C6** - `scripts/ci-signing.sh import` com `PRINTOU_SIGN_P12` (base64) e `PRINTOU_SIGN_P12_PASSWORD` válidos importa o certificado num keychain temporário e entrega a identidade "Printou" (em `$GITHUB_ENV` como `PRINTOU_SIGN_IDENTITY`), com a qual um app assinado passa em `codesign --verify --strict` e mostra o requisito do certificado; o `release.yml` chama o `import` antes de `make-dmg.sh`, o `make-dmg.sh` não força mais `PRINTOU_SIGN_IDENTITY="-"`, e o passo "Conferir o build da release" continua barrando `get-task-allow` e passa a exigir `certificate leaf` no requisito quando publica (AC 6)
Proof: run release | ✅ release: CI importa o p12 e assina com Printou
Proof: run release | ✅ release: workflow importa antes do DMG e confere o requisito ao publicar

**C7** - `scripts/ci-signing.sh import` em modo de publicação sem `PRINTOU_SIGN_P12`, ou com um p12 que não importa, sai diferente de `0` e imprime uma linha `::error::` que diz que falta o certificado de assinatura (AC 7)
Proof: run release | ✅ release: publicação sem certificado falha
Proof: run release | ✅ release: publicação com p12 inválido falha

**C8** - Em modo pull request sem `PRINTOU_SIGN_P12`, `scripts/ci-signing.sh import` sai `0`, entrega `PRINTOU_SIGN_IDENTITY=-` e imprime uma linha `::warning::` (AC 8)
Proof: run release | ✅ release: PR sem certificado assina ad-hoc e avisa

**C9** - `scripts/ci-signing.sh cleanup` apaga o keychain temporário criado pelo `import`, e o `release.yml` o chama num passo com `if: always()` (AC 9)
Proof: run release | ✅ release: cleanup apaga o keychain temporário
Proof: run release | ✅ release: workflow limpa o keychain sempre

**C23** - `scripts/make-signing-cert.sh` recusa a pasta do repositório escrita com outra caixa (ex.: `…/developer/printou/build/x`), sem criar o p12 nem o certificado (achado 3 do Verifier; AC 1)
Proof: run release | ✅ release: pasta do repositório escrita com outra caixa é recusada

**C24** - A escolha de identidade do `build.sh` só aceita o nome comum exatamente "Printou" e não vencido: com "Printou Teste" ou um "Printou" vencido ao lado de um Apple Development, escolhe o Apple Development e avisa (achado 5 do Verifier; AC 4)
Proof: run release | ✅ release: certificado com nome parecido com Printou não é escolhido
Proof: run release | ✅ release: certificado Printou vencido não é escolhido

### S2 - o instalador limpa as permissões só quando a assinatura muda

**C10** - O `install.sh` que substitui um Printou cujo requisito difere do novo roda `tccutil reset All app.printou.Printou` exatamente uma vez, antes de `open`, e imprime `▸ A assinatura do Printou mudou: o macOS vai pedir as permissões de novo, uma última vez.`; vale para instalado cdhash → novo com certificado, e para instalado com outro certificado → novo com "Printou" (AC 10)
Proof: run release | ✅ release: instalador limpa as permissões quando o cdhash vira certificado
Proof: run release | ✅ release: instalador limpa as permissões quando o certificado muda

**C11** - Substituindo um Printou com o mesmo requisito (mesmo certificado, executável diferente), o `install.sh` não chama `tccutil` e não imprime o aviso (AC 11)
Proof: run release | ✅ release: instalador mantém as permissões com o mesmo certificado

**C12** - Na primeira instalação (nada em `$APP`), o `install.sh` não chama `tccutil` (AC 12)
Proof: run release | ✅ release: primeira instalação não mexe nas permissões

**C13** - Se o `tccutil` falhar, o `install.sh` instala, abre o app, sai `0` e imprime uma linha que cita `Ajustes › Privacidade e Segurança` (AC 13)
Proof: run release | ✅ release: falha do tccutil não derruba a instalação

**C14** - Com a versão instalada igual à publicada e assinatura válida, o `install.sh` sai `0` sem baixar o DMG e sem chamar `tccutil` (AC 14)
Proof: run release | ✅ release: versão já atualizada não mexe nas permissões

**C15** - Com a 1.2.4 publicada, o Lucas roda o comando do curl por cima da 1.2.3, permite a Gravação de Tela uma vez quando o macOS pede, captura uma área sem abrir os Ajustes, e cada uma das listas "Gravação de Tela e Áudio do Sistema" e "Somente Gravação de Áudio do Sistema" tem uma entrada só do Printou (AC 15)
Proof: walk - com o Lucas, depois da publicação da 1.2.4: curl install.sh por cima da 1.2.3, permitir, capturar uma área, abrir as duas listas em Ajustes

**C16** - Com as permissões dadas ao app assinado com "Printou", instalar outro build com o mesmo certificado (`./scripts/build.sh --install` com `CFBundleVersion` diferente) deixa o Printou capturar a tela e gravar com áudio do sistema sem pedido de permissão e sem mexer nos Ajustes (AC 16)
Proof: walk - com o Lucas: build.sh --install, dar as permissões, mudar CFBundleVersion local, build.sh --install de novo, capturar uma área e gravar 3 s com áudio do sistema

**C21** - Com o destino só gravável por `sudo` (STAGE do root, ilegível para o usuário), o `install.sh` lê o requisito do app novo no disco montado e não limpa as permissões de Printou para Printou com o mesmo certificado (achado 1 do Verifier; AC 11)
Proof: run release | ✅ release: instalador lê o requisito novo sem ler o STAGE do root

**C22** - O `install.sh` lê o requisito no formato real do `codesign` (`# designated => cdhash …` no ad-hoc, `designated => identifier …` com certificado): reinstalar com `PRINTOU_VERSION` a mesma versão ad-hoc, com o mesmo cdhash, não chama `tccutil` (achado 4 do Verifier; AC 10, AC 11)
Proof: run release | ✅ release: reinstalar a mesma versão ad-hoc não mexe nas permissões

**C25** - Com a versão instalada mais nova que a publicada, o `install.sh` sai `0` sem baixar o DMG e sem chamar `tccutil` (achado 5 do Verifier; AC 14)
Proof: run release | ✅ release: versão instalada mais nova que a publicada não mexe nas permissões

### S3 - documentação e versão

**C17** - O `README.md` diz, na instalação e em "Limitações", que as permissões persistem entre versões e que a primeira versão com o certificado novo pede tudo uma última vez, e não diz mais que o release é assinado ad-hoc (AC 17)
Proof: run release | ✅ release: README explica que as permissões persistem
Proof: run release | ✅ release: README não fala mais em release ad-hoc

**C18** - O `README.md`, na seção de build, explica que o `build.sh` usa o certificado "Printou" do Keychain e cita `scripts/make-signing-cert.sh` (AC 18)
Proof: run release | ✅ release: README explica o certificado do build local

**C19** - `Resources/Info.plist` tem `CFBundleShortVersionString` `1.2.4` e `CFBundleVersion` `7` (AC 19)
Proof: `test "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = 1.2.4 && test "$(plutil -extract CFBundleVersion raw Resources/Info.plist)" = 7`

**C20** - `bash Tests/release-tests.sh` roda os casos de C4, C10, C11, C12 e C14 sem rede e sem tocar no TCC real: o `tccutil` dos testes é um dublê que só registra a chamada (AC 20)
Proof: run release | ✅ release: testes do instalador usam dublê do tccutil e nenhuma rede

## Coverage

| Set (size) | Member -> proof | Unproven |
| --- | --- | --- |
| Landing doors (2) | 1. identidade "Printou" C1 · C4 · C5 · C6 · 2. chave fora do repositório C3 · segredos do CI C6 · C7 | - |
| escolha de identidade no build.sh, AC 4 (5 exemplos) | Printou + Apple Development → Printou C4 · só Apple Development → ele e aviso C4 · nenhum → ad-hoc e aviso C4 · "Printou Teste" → Apple Development C24 · Printou vencido → Apple Development C24 | - |
| make-signing-cert.sh saídas (3) | `0` criado C1 · `1` já existe C2 · `2` pasta no repositório C1 · C23 | - |
| ci-signing.sh import modos (4) | publicação com p12 C6 · publicação sem p12 C7 · publicação com p12 inválido C7 · PR sem p12 C8 | - |
| troca de requisito no install.sh, AC 10–14 (9 exemplos) | cdhash → certificado C10 · outro certificado → Printou C10 · mesmo certificado C11 · mesmo certificado com sudo C21 · mesmo cdhash C22 · primeira instalação C12 · tccutil falha C13 · já atualizado C14 · instalada mais nova C25 | - |
| readers da mudança (README: instalação, limitações, build) (3) | instalação C17 · limitações C17 · build C18 | - |
| permissões que sobrevivem, verificação real (2) | release por cima da 1.2.3 C15 · build local por cima de build local C16 | - |

## Swept

- validation: C7 (p12 ausente ou inválido), C2 (certificado repetido)
- failure modes: C13 (tccutil falha), C7, existing - `install.sh` restaura o app anterior no `cleanup` se a troca falhar
- idempotency: C2, C11, C14
- authorization: C3 (chave fora do repositório), C8 (PR de fork não recebe segredos e não assina com eles)
- concurrency: existing - `concurrency: release-${{ github.ref }}` no workflow; o keychain temporário é por job (C9)
- data lifecycle: C9 (keychain temporário apagado), C10 (entradas TCC antigas apagadas uma vez)
- dependency failure: C13, C7
- state transitions: C10, C11, C12 (instalado ad-hoc → certificado; certificado → mesmo certificado; nada → instalado)
- observability: C10 (aviso no terminal), C7, C8 (`::error::`/`::warning::` no CI)

## Handoff

- **Settled mid-build:** Lucas, sobre criar o certificado e gravar os segredos: "pode rodar aqui" (18/12: certificado no Keychain de login, segredos gravados, CI do PR assinou com ele)
- **Dispatched:** lote 1 (claude opus, S1) em `2400c1a` returned; Verifier (claude opus, novo) em `9c7c665` returned; lote 2 (codex medio, S2) em `2400c1a` returned; lote 3 (claude sonnet, S3) em `2400c1a` returned
- **Boundary:** C1-C14 e C17-C20 fechados em `bbe287e`; C21-C25 (achados do Verifier) fechados em `2d40c08`; C15 e C16 esperam a rodada manual com o Lucas
- **Abandoned:** none
- **Walked:** none

## Roteamento

| Lote | Slices | Builder | Nível | Por quê |
|---|---|---|---|---|
| 1 | S1 (C1–C9) | claude opus | pesado | as 2 portas (certificado e segredos), Keychain e CI: segurança; arquivos `scripts/make-signing-cert.sh`, `scripts/ci-signing.sh`, `scripts/build.sh`, `scripts/make-dmg.sh`, `.github/workflows/release.yml`, `.gitignore`, `Tests/signing-tests.sh` |
| 2 | S2 (C10–C14, C20) | codex gpt-6.1-sol medium | medio | lógica de script com dublês, sem rede nem Keychain; arquivos `scripts/install.sh`, `Tests/install-tests.sh` |
| 3 | S3 (C17–C19) | claude sonnet | leve | texto do README e versão no Info.plist |

Os três lotes mexem em arquivos disjuntos e rodam em paralelo; o orquestrador liga `Tests/signing-tests.sh` e `Tests/install-tests.sh` ao `Tests/release-tests.sh`. Verificação por lote: lote do Codex → orquestrador Claude roda as provas; lote do Claude → agente Claude novo · Verifier final: claude opus

Lote 3: verde em `26ca4fd` (1 tentativa); provas rodadas pelo orquestrador, diff do README lido; a leitura independente fica com o Verifier final
Lote 2: verde em `e4de4ae` (1 tentativa); provas rodadas pelo orquestrador, testes novos lidos (sem assertion fraca)
Lote 1: verde em `06fcb1d` (1 tentativa); provas rodadas pelo orquestrador; a leitura independente do lote vai junto com o Verifier final (opus novo, feature inteira)
