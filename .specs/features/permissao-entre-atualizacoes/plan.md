# Permissões que sobrevivem à atualização

**Approved**: 2026-12-18 - user: "Sim, aprovado e pode seguir."

> Build this with **tlc-implement**. Cada critério vira uma verificação com prova; nada das perguntas
> abertas se resolve durante a construção. Testes que abrem janelas ou pedem permissão só numa rodada
> combinada com o Lucas; no resto, scripts e `--selftest` (sem interface).

## Problem

Toda vez que o Lucas atualiza o Printou pelo comando `curl … install.sh | bash` e abre o app, as permissões
do macOS deixam de valer. As entradas do Printou continuam ligadas em Ajustes › Privacidade, em "Gravação de
Tela e Áudio do Sistema" e em "Somente Gravação de Áudio do Sistema", mas o app age como se não tivesse
permissão. Para voltar a capturar, ele abre os Ajustes, remove o Printou das duas listas e o adiciona de novo, a
cada versão. Relato literal: "toda vez que eu atualizo o app via curl, e vou abrir ele, eu preciso abrir as
preferencias, remover o app e adicionar novamente nas preferencias de gravação do audio do sistema e da tela e
apenas gravacao do audio do sistema, para ele atualizar."

Causa, conferida no app instalado (1.2.3): a release é assinada ad-hoc (`scripts/make-dmg.sh` chama o
`build.sh` com `PRINTOU_SIGN_IDENTITY="-"`), então o requisito de assinatura é o hash exato do binário:
`codesign -d -r- /Applications/Printou.app` → `designated => cdhash H"2ca212bbfb858d7c5746d922e414974d95f9d35f"`.
O macOS guarda esse requisito na entrada de cada permissão. Uma versão nova tem outro hash, não satisfaz o
requisito guardado e a entrada fica morta. O mesmo vale para Microfone, Câmera, Monitoramento de Entrada e
Acessibilidade, e para a troca entre um build local (certificado Apple Development) e o app do curl (ad-hoc).

Quando isto sair: depois de uma última confirmação na primeira versão com o certificado novo, atualizar pelo
curl, pelo DMG ou com um build local não pede nenhuma permissão de novo, e ninguém precisa remover e adicionar o
Printou em Ajustes.

## Shape

Reaproveita o `build.sh` (que já aceita `PRINTOU_SIGN_IDENTITY`), o `make-dmg.sh`, o `install.sh` e o workflow
`release.yml`; nada muda no código Swift do app. As regras que decidem o resultado (qual identidade assina, quando
o instalador limpa as permissões) ficam nos scripts e são cobertas por `Tests/release-tests.sh`, que roda no CI.

1. uma vez, no Mac do Lucas: `scripts/make-signing-cert.sh` (new) - cria a chave e o certificado autoassinado
   "Printou" (door 1), importa no Keychain de login e exporta um `.p12` fora do repositório. O Lucas guarda o
   `.p12` como segredo do GitHub (door 2).
2. `scripts/build.sh` (exists) - sem `PRINTOU_SIGN_IDENTITY`, escolhe o certificado "Printou" do Keychain antes de
   qualquer outro; sem ele, cai no Apple Development e depois em ad-hoc, como hoje, avisando que as permissões não
   vão persistir.
3. `.github/workflows/release.yml` (exists) - importa o `.p12` dos segredos num keychain temporário do runner e
   chama `make-dmg.sh` com a identidade "Printou". Numa publicação, sem o segredo, falha; num pull request sem o
   segredo (fork), gera o DMG de teste ad-hoc e avisa.
4. `scripts/make-dmg.sh` (exists) - deixa de forçar ad-hoc: assina com a identidade recebida (a "Printou").
5. `scripts/install.sh` (exists) - antes de trocar o app, compara o requisito de assinatura do app instalado com o
   do novo. Se forem diferentes, depois da troca roda `tccutil reset All app.printou.Printou` e avisa no terminal.
   Se forem iguais, não toca nas permissões.
6. out: o Printou abre em `/Applications`; o macOS reconhece o mesmo requisito
   `identifier "app.printou.Printou" and certificate leaf = H"<sha1 do certificado>"` e mantém as permissões.

```mermaid
flowchart TD
    A["1. make-signing-cert.sh (new)<br/>certificado Printou + .p12"] --> K[("Keychain de login (door 2)")]
    A --> G[("Segredo do GitHub (door 2)")]
    K --> B["2. build.sh (exists)<br/>assina com Printou"]
    G --> C["3. release.yml (exists)<br/>keychain temporário"]
    C --> D["4. make-dmg.sh (exists)<br/>DMG assinado com Printou"]
    D --> E["5. install.sh (exists)<br/>compara o requisito"]
    E -->|requisito mudou| F["5. install.sh (exists)<br/>tccutil reset All + aviso"]
    E -->|requisito igual| H["6. Printou.app (exists)<br/>permissões mantidas"]
    F --> H
```

**Changes underneath**

| Front | What changes |
| --- | --- |
| domain | "assinatura da release" significava ad-hoc (hash do binário); passa a ser o certificado "Printou". O `release.yml` confere `get-task-allow` e `codesign --verify --strict`; os dois continuam |
| stored data | as entradas de permissão do Printou no banco do macOS (TCC) guardadas com o hash antigo: o `install.sh` as apaga uma vez, na troca de assinatura; o macOS grava as novas quando o Lucas permitir |
| readers | `README.md`: a seção de build (que fala do Apple Development e de ad-hoc), "Limitações" e a instalação passam a dizer que as permissões persistem entre versões, e que a primeira versão com o certificado novo pede tudo uma última vez |

Data: none - nenhum dado do app muda; o que muda é a entrada do Printou no TCC do macOS, descrita em Changes underneath.

## Surface

None - nothing consumed outside: nenhuma rota nem API. A interface que muda é de linha de comando e está nos
critérios: `scripts/make-signing-cert.sh [pasta de saída]` (padrão `~/Documents/Printou-assinatura`; sai `0` ao
criar, `1` se já existe um certificado "Printou"), a linha de aviso nova do `scripts/install.sh`, e os segredos
`PRINTOU_SIGN_P12` (base64) e `PRINTOU_SIGN_P12_PASSWORD` que o workflow de release lê.

## Landing

| One-way door | Literal shape | Alternative rejected |
| --- | --- | --- |
| 1. Identidade que assina toda release e todo build local | certificado autoassinado de assinatura de código, nome comum `Printou`, RSA 2048, validade de 20 anos; requisito resultante `identifier "app.printou.Printou" and certificate leaf = H"<sha1>"`. Trocar ou perder a chave obriga todo mundo a dar as permissões de novo | Developer ID (pago, US$ 99 por ano; o Lucas escolheu o autoassinado). Apple Development no CI: vence todo ano e não serve para distribuição. Ad-hoc com requisito escrito à mão: o macOS não garante que respeita |
| 2. Onde a chave privada mora | Keychain de login do Lucas + `.p12` guardado por ele + segredos `PRINTOU_SIGN_P12` e `PRINTOU_SIGN_P12_PASSWORD` no GitHub. Nunca no repositório | chave versionada no repositório público: qualquer um assinaria um app que herda as permissões do Printou |

- Nada mais nesta mudança é difícil de desfazer

## Criteria

### S1: release e build local assinados com o mesmo certificado (P1)

O DMG publicado e o build local saem com o mesmo requisito de assinatura, que não muda de uma versão para a outra.

**Acceptance Criteria**

1. WHEN o Lucas roda `scripts/make-signing-cert.sh` sem certificado "Printou" no Keychain THEN o script SHALL sair com
   `0`, deixar a identidade "Printou" disponível para o `codesign` e gravar `printou-assinatura.p12` fora da pasta do repositório
2. IF já existe um certificado "Printou" no Keychain THEN `scripts/make-signing-cert.sh` SHALL sair com `1` sem criar
   outro nem mexer no existente
3. The repository SHALL nunca conter a chave privada: `.gitignore` cobre `*.p12`, e `git ls-files` não lista nenhum `.p12` nem `.key`
4. WHEN `scripts/build.sh` roda sem `PRINTOU_SIGN_IDENTITY` e com o certificado "Printou" no Keychain THEN o app SHALL
   sair assinado por ele, mesmo havendo um Apple Development, e `codesign -d -r-` SHALL mostrar
   `identifier "app.printou.Printou" and certificate leaf = H"<sha1 do Printou>"`
   - com Printou e Apple Development no Keychain → Printou; só Apple Development → Apple Development e aviso; nenhum → ad-hoc e aviso
5. WHEN dois builds com binários diferentes (por exemplo, `CFBundleVersion` diferente) são assinados com o certificado "Printou" THEN `codesign -d -r-` SHALL imprimir o mesmo requisito nos dois
6. WHEN o workflow de release publica uma versão com os segredos presentes THEN o `Printou.app` do DMG SHALL ter o requisito do
   critério 4, passar em `codesign --verify --strict` e não ter `get-task-allow`
7. IF o workflow de release vai publicar e `PRINTOU_SIGN_P12` está ausente ou não importa THEN o job SHALL falhar antes de gerar o
   DMG, com a mensagem `::error::` dizendo que falta o certificado de assinatura
8. WHILE o evento é um pull request sem os segredos THEN o workflow de release SHALL gerar o DMG de teste ad-hoc e emitir um `::warning::`
9. The workflow de release SHALL apagar o keychain temporário no fim do job, com sucesso ou falha

### S2: o instalador limpa as permissões só quando a assinatura muda (P1)

Na primeira versão com o certificado novo, o macOS pergunta uma vez; nas seguintes, não pergunta.

**Acceptance Criteria**

10. WHEN o `install.sh` substitui um Printou cujo requisito de assinatura difere do requisito do novo THEN ele SHALL rodar
    `tccutil reset All app.printou.Printou` antes de abrir o app novo e imprimir
    `▸ A assinatura do Printou mudou: o macOS vai pedir as permissões de novo, uma última vez.`
    - instalado 1.2.3 (cdhash) → novo com certificado Printou: limpa; build local Apple Development → release Printou: limpa
11. WHEN o `install.sh` substitui um Printou com o mesmo requisito do novo THEN ele SHALL não rodar `tccutil` e não imprimir o aviso
    - 1.2.4 (Printou) → 1.2.5 (Printou): não limpa, mesmo com binários diferentes
12. WHEN o `install.sh` instala o Printou pela primeira vez (nada em `$APP`) THEN ele SHALL não rodar `tccutil`
13. IF o `tccutil reset` falhar THEN o `install.sh` SHALL concluir a instalação, sair com `0` e imprimir que as permissões antigas
    podem ser removidas em Ajustes › Privacidade e Segurança
14. WHEN o `install.sh` encontra a versão instalada igual ou mais recente e sai sem atualizar THEN ele SHALL não rodar `tccutil` (comportamento de hoje mantido)
15. WHEN o Lucas instala pelo curl a primeira versão assinada com o certificado Printou e permite a Gravação de Tela quando o macOS pedir THEN capturar uma área SHALL funcionar sem abrir os Ajustes, e as listas "Gravação de Tela e Áudio do Sistema" e "Somente Gravação de Áudio do Sistema" SHALL ter uma entrada só do Printou cada (verificação manual, combinada com o Lucas)
16. WHEN, já com as permissões dadas a um app assinado com o certificado Printou, o Lucas instala outro build assinado com o mesmo certificado (local com `build.sh --install`, ou release) THEN o Printou SHALL capturar a tela e gravar com áudio do sistema sem nenhum pedido de permissão e sem mexer nos Ajustes (verificação manual, combinada com o Lucas)

### S3: documentação e versão (P2)

17. The `README.md` SHALL dizer, na instalação e em "Limitações", que as permissões persistem entre versões e que a primeira versão
    com o certificado novo pede as permissões uma última vez, e SHALL tirar a frase de que o release é assinado ad-hoc
18. The `README.md` SHALL explicar, na seção de build, que o `build.sh` usa o certificado "Printou" quando ele está no Keychain e
    como criá-lo com `scripts/make-signing-cert.sh`
19. The `Resources/Info.plist` SHALL ir para `CFBundleShortVersionString` `1.2.4` e `CFBundleVersion` `7`, para o `release-plan.sh`
    aceitar a mudança e publicar
20. WHEN `bash Tests/release-tests.sh` roda THEN os casos dos critérios 4, 10, 11, 12 e 14 SHALL passar sem rede e sem tocar no TCC
    real (o `tccutil` e o `codesign` são substituídos por dublês no teste)

## Out of scope

| Excluded | Why |
| --- | --- |
| Notarização e Developer ID | o Lucas escolheu o certificado autoassinado, grátis; o aviso do Gatekeeper no DMG aberto à mão continua como hoje |
| O `install.sh` recusar um app assinado por outro certificado (fixar o certificado) | capacidade nova de segurança, não pedida; pode virar outra tarefa |
| Detectar dentro do app uma permissão morta e oferecer limpar | com a assinatura estável o caso some; o instalador cobre a migração |
| Rotação do certificado antes dos 20 anos ou recuperação da chave perdida | se acontecer, todos dão as permissões de novo uma vez, como hoje a cada versão; fica documentado no script |
| Mudanças no código Swift do app | a causa está na assinatura, não no app |

## Assumptions

| Assumption | Chosen default | Rationale | Confirmed? |
| --- | --- | --- | --- |
| Certificado | autoassinado "Printou", grátis | resposta do Lucas: "Autoassinado, grátis" | y |
| O que o instalador faz na troca de assinatura | limpa as permissões e o macOS pergunta de novo | resposta do Lucas: "Limpar e pedir de novo" | y |
| Build local | usa o mesmo certificado da release quando ele está no Keychain | resposta do Lucas: "Sim, o mesmo" | y |
| Quais permissões limpar | `tccutil reset All app.printou.Printou` | resposta do Lucas: "Todas do Printou" | y |
| O macOS mantém a permissão com certificado autoassinado | o TCC guarda o requisito `certificate leaf = H"…"` e o aceita em builds novos | é o que projetos abertos fazem para manter Acessibilidade entre builds (yabai, por exemplo); os critérios 15 e 16 conferem na máquina do Lucas | n |
| Validade e tipo da chave | 20 anos, RSA 2048 | o `codesign` não assina com certificado vencido; 20 anos evita outra troca | n |
| Pasta do `.p12` | `~/Documents/Printou-assinatura`, com aviso para guardar uma cópia | fora do repositório e fácil de achar | n |
| Pull request de fork | DMG de teste ad-hoc com aviso | forks não recebem segredos; o teste do PR continua útil | n |
| Quem grava os segredos no GitHub | o builder roda `gh secret set` depois de o Lucas aprovar na hora, ou o Lucas roda os comandos impressos | segredo em repositório público é ação externa | n |
| Versão | 1.2.4 (build 7) | o `release-plan.sh` exige versão nova quando `build.sh`/`install.sh` mudam | n |

**Open questions:** none - all resolved or logged above.

## Differences from the source

None - the product matches the source

## Sources

- Pedido do Lucas em 2026-12-18 (citado em Problem) - binding - o que precisa parar de acontecer
- `codesign -d -r- /Applications/Printou.app` em 2026-12-18 → `designated => cdhash H"2ca212bb…"`, `Signature=adhoc` - evidência da causa
- `scripts/make-dmg.sh`, `scripts/build.sh`, `scripts/install.sh`, `.github/workflows/release.yml` em `3da5a4f` - o fluxo atual
