# Seletor de área rápido e sem mira

**Approved**: 2026-12-17 - user: "Sim, pode seguir."

> Build this with **tlc-implement**. Cada critério vira uma verificação com prova; nada das perguntas
> abertas se resolve durante a construção. Testes que abrem janelas (`--selftest-ui`, `--foto`) só numa
> rodada combinada com o Lucas; no resto, `--selftest` (sem interface).

## Problem

Lucas aciona "Capturar área" pelo atalho de teclado e tenta começar a seleção, mas o seletor não começa
ou demora muito para aceitar o clique. Relato literal: "eu pressionava o botão para começar a selecionar a
área, mas ou não iniciava a seleção ou demorava muito. Basicamente é o click para a seleção." Não há
medição nem captura de tela anexa.

No código de hoje, entre o atalho e o seletor existem, em sequência: a lista de conteúdo do
ScreenCaptureKit, a lista de janelas e uma foto de cada monitor tirada uma depois da outra
(`ScreenCapture.snapshotAll`). Até tudo isso terminar não há nada na tela; um clique nesse intervalo vai
para o app de baixo e se perde. Com o seletor aberto, cada movimento do mouse redesenha a tela inteira para
mover as linhas de mira e a lupa, o que pesa na janela principal justamente quando o clique chega.

Lucas também quer o seletor sem as linhas de mira, sem a lupa e sem as coordenadas.

Quando isto sair: o seletor aparece em até 300 ms depois do atalho, o primeiro clique e arraste nele sempre
inicia a seleção, e a tela congelada mostra só o escurecimento, a dica, o cursor em cruz e, ao arrastar, o
retângulo com o tamanho em pixels.

## Shape

Reaproveita o fluxo atual (`HotKeyCenter` → `CaptureCoordinator` → `ScreenCapture` → `SelectionSession` →
entrega) e o padrão de registro do `EditorLog`; não cria seletor novo. A medição do tempo e a regra do que o
seletor desenha ficam em `CaptureCoordinator`/`SelectionSession`, alcançáveis pelo `--selftest` (desenho e
ajustes) e pelo registro `seletor pronto` (tempo).

1. atalho → `HotKeyCenter` (exists) - recebe o evento Carbon e chama `CaptureCoordinator.perform`; o
   instante do atalho passa a ser guardado como início da medição. Pelo menu, o início é o fim da espera de
   120 ms do `ClosureMenuItem` (exists); por URL `printou://`, a chamada de `perform`.
2. `CaptureCoordinator` (exists) - confere permissão e `busy`, oculta os ícones se o ajuste pedir, pede o
   conteúdo a `ScreenCapture` e, enquanto as fotos correm, a lista de janelas.
3. `ScreenCapture` (exists) - fotografa todos os monitores ao mesmo tempo, não um depois do outro, ainda
   **antes** de mostrar o seletor (AD-003).
4. `SelectionSession` (exists) - mostra o seletor em todos os monitores com o cursor em cruz já aplicado,
   grava a linha `seletor pronto` (new, `CaptureLog`, categoria `captura`) e aceita o primeiro pressionar e arrastar
   mesmo com o Printou em segundo plano. Desenha só escurecimento, seleção, tamanho em pixels, destaque de
   janela/tela e a dica (AD-004). Desenha o primeiro quadro antes de mostrar cada janela e, se o Printou perder o
   foco com o seletor aberto (um clique que chegou antes de o WindowServer registrar a janela), retoma o foco; se o macOS
   não trouxer o Printou para a frente, pede de novo a cada 100 ms, até 5 vezes. Na abertura
   do app, `AppDelegate` (exists) chama `SelectionSession.warmUp()`, que liga o ScreenCaptureKit, tira uma foto de 1 pt
   de cada monitor e monta a dica uma vez. Sem nada a marcar, a película uniforme vai como cor da camada da
   `SelectionView`, sem desenho de tela cheia; o desenho volta assim que há seleção, janela ou tela em destaque.
5. out: o resultado volta a `CaptureCoordinator.handle` (exists) e segue para `Output` como hoje.

```mermaid
sequenceDiagram
    participant H as HotKeyCenter
    participant C as CaptureCoordinator
    participant S as ScreenCapture
    participant V as SelectionSession
    participant O as Output
    H->>C: 1. atalho (marca o início)
    C->>S: 2. conteúdo e janelas
    S-->>C: 3. fotos de todos os monitores, em paralelo
    C->>V: 4. mostrar seletor, registrar "seletor pronto ms=…"
    V-->>C: 5. área, janela, tela ou cancelamento
    C->>O: 5. entregar como hoje
```

**Changes underneath**

| Front | What changes |
| --- | --- |
| domain | `Settings.crosshair`, `Settings.magnifier` e `Settings.showCoordinates` deixam de existir; hoje só `SelectionView.draw` (exists) e `SettingsWindow` (exists) os leem |
| stored data | nada a migrar: as chaves `crosshair`, `magnifier` e `showCoordinates` do UserDefaults ficam órfãs e deixam de ser lidas |
| readers | seletor de todos os propósitos (área, janela, tela inteira, texto, rolagem, tudo em um, gravação), a tela Ajustes, `README.md` e `docs/ROADMAP.md` |

Data: none - nada armazenado ganha forma nova; só três preferências param de ser lidas.

```mermaid
stateDiagram-v2
    [*] --> Preparando : atalho / menu / URL
    Preparando --> Aberto : fotos prontas (≤ 300 ms)
    Preparando --> [*] : erro do ScreenCaptureKit (HUD)
    Aberto --> Arrastando : pressionar e arrastar
    Arrastando --> [*] : soltar (área ≥ 4 × 4 pt)
    Arrastando --> Aberto : soltar (área < 4 × 4 pt)
    Aberto --> [*] : Esc / ↩ / clique em janela ou tela
```

## Surface

None - nada consumido fora do app.

## Landing

None - não há esquema persistido, contrato externo nem dependência nova; as chaves órfãs do UserDefaults
não exigem migração e voltar atrás é refazer o código.

- Nothing else in this change is hard to reverse

## Criteria

### S1: O seletor abre em até 300 ms e o primeiro clique conta (P1)

Do atalho ao seletor pronto em até 300 ms, e o primeiro pressionar e arrastar sempre inicia a seleção.

**Acceptance Criteria**

1. WHEN Lucas pressiona o atalho de "Capturar área" sem seletor aberto e sem captura em andamento, com "Ocultar ícones da mesa" desligado, THEN o Printou SHALL mostrar o seletor em todos os monitores e gravar no log (`subsystem == "app.printou.Printou"`, categoria `captura`) a linha `seletor pronto ms=<n> fotos=<f> telas=<t>` com `n ≤ 300`, onde `n` vai do atalho até o último monitor exibir o seletor
   - 1 monitor → `n ≤ 300`; 2 monitores → `n ≤ 300` (o caso forte: hoje as fotos são em série e o tempo soma por monitor)
2. WHEN Lucas escolhe "Capturar área" no menu da barra THEN o Printou SHALL gravar `seletor pronto` com `n ≤ 300` contado a partir do fim da espera de 120 ms do menu
3. WHEN qualquer outra ação que abre o seletor é acionada (Tela inteira, Janela, Tudo em um, Texto (OCR), Captura com rolagem, Gravar tela) THEN o Printou SHALL gravar `seletor pronto` com `n ≤ 300`
4. WHEN o seletor aparece com outro app ativo (ex.: Safari ou Finder na frente) e Lucas pressiona e arrasta sobre ele THEN o seletor SHALL desenhar o retângulo a partir do ponto pressionado já nesse primeiro gesto, sem exigir um clique antes para ativar o Printou
5. WHILE o seletor está na tela, o cursor SHALL ser a cruz (`NSCursor.crosshair`) desde o primeiro quadro, antes de qualquer movimento do mouse
6. WHILE "Congelar a tela ao capturar" está ligado, WHEN Lucas pressiona o atalho com um menu de outro app aberto THEN a tela congelada SHALL mostrar esse menu aberto (comportamento atual preservado, AD-003)
7. IF o atalho é pressionado de novo enquanto o seletor está sendo preparado ou já aberto THEN o Printou SHALL manter um único seletor, que continua aceitando clique e Esc
8. IF a preparação falha (erro do ScreenCaptureKit) THEN o Printou SHALL mostrar o erro no HUD e o próximo atalho SHALL abrir o seletor normalmente

### S2: Seletor sem linhas, lupa e coordenadas (P1)

A tela do seletor mostra só o que serve para escolher a área; os três ajustes somem.

**Acceptance Criteria**

9. WHILE o seletor está aberto, em qualquer propósito, o Printou SHALL NOT desenhar as linhas que cruzam a tela, a lupa nem o rótulo de coordenadas
   - antes de arrastar: só o escurecimento leve, a dica de baixo e o cursor; arrastando: o retângulo, o escurecimento de fora e o rótulo `<largura> × <altura>` em pixels; modo janela e tela inteira: o destaque azul e o nome, como hoje
10. WHILE o seletor está aberto e nenhum arraste acontece, WHEN Lucas move o mouse no modo área THEN nada na tela SHALL mudar além da posição do cursor
11. IF o UserDefaults guarda `crosshair`, `magnifier` ou `showCoordinates` como `true` de uma versão anterior THEN o seletor SHALL continuar sem linhas, lupa e coordenadas
12. WHEN Lucas abre Ajustes THEN a seção "Mira" (com "Mostrar linhas de mira" e "Mostrar lupa") e o item "Mostrar coordenadas" da seção "Captura" SHALL não existir, e a seção "Captura" SHALL continuar com "Congelar a tela ao capturar", "Intervalo do timer" e "Mostrar o cursor nas capturas"
13. WHEN alguém lê `README.md` e `docs/ROADMAP.md` THEN a descrição da captura de área SHALL não citar mira, lupa nem coordenadas

## Out of scope

| Excluded | Why |
| --- | --- |
| Mostrar o seletor antes da foto (seletor na hora) | Lucas escolheu "Foto primeiro, mais rápida" para manter menus e hover na tela congelada (AD-003) |
| Aproveitar um clique dado antes de o seletor aparecer | com a foto antes do seletor, esse clique já foi entregue ao app de baixo e o arraste fica com ele; o macOS não o repassa |
| Coordenadas em outro lugar (perto do cursor) | Lucas escolheu remover junto com a lupa (AD-004) |
| Apagar as chaves órfãs do UserDefaults | não muda nada visível e não há leitor; fica para uma limpeza futura se quiserem |
| Tempo do caminho "Área anterior" e "Timer" | não abrem o seletor |

## Assumptions

| Assumption | Chosen default | Rationale | Confirmed? |
| --- | --- | --- | --- |
| O que são "as linhas" | linhas de mira, e saem junto a lupa e os dois ajustes da seção "Mira" | resposta: "Linhas, lupa e ajustes" | y |
| Coordenadas sem a lupa | removidas, com o ajuste "Mostrar coordenadas" | resposta: "Remover junto (Recomendado)" | y |
| Ordem foto/seletor com tela congelada | foto primeiro, mais rápida | resposta: "Foto primeiro, mais rápida (Recomendado)" | y |
| Limite de tempo | 300 ms do atalho ao seletor; pelo menu, contado do fim da espera do menu | resposta: "300 ms (Recomendado)" | y |
| Caminho em que o problema aconteceu | atalho de teclado; menu e URL recebem o mesmo limite | resposta: "Atalho de teclado" | y |
| Limite com "Ocultar ícones da mesa" ligado | 300 ms mais a espera da capa dos ícones (hoje 150 ms em `DesktopIcons.hideForCapture`) | a capa precisa estar na tela antes da foto; o ajuste vem desligado e está desligado no Mac do Lucas | n |
| Limite com "Congelar a tela" desligado | os mesmos 300 ms | a preparação é a mesma; só não há imagem de fundo | n |
| Clique sem arraste no modo área | continua não fazendo nada (menor que 4 × 4 pt), exceto em Gravar tela, onde vale a tela inteira | comportamento atual; o pedido é sobre o clique não ser recebido, não sobre o que ele faz | n |

**Open questions:** none - all resolved or logged above.

## Differences from the source

None - não há fonte vinculante (sem capturas ou design anexos).

## Sources

- Pedido do Lucas em 2026-12-17 (`/tlc-plan`): "tentei tirar print agora, mas eu pressionava o botão para
  começar a selecionar a área, mas ou não iniciava a seleção ou demorava muito ... Também eu quero que
  remova as linhas também" - define o problema e a remoção
- Respostas às perguntas desta sessão (2026-12-17) - registradas em `Assumptions`, AD-003 e AD-004
