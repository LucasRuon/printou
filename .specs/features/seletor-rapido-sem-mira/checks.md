# Seletor de área rápido e sem mira — checks

Build: `swift build`
Run unit: `.build/debug/Printou --selftest .build/printou-selftest`
Run ui: `cp -f .build/debug/Printou .build/debug/PrintouTeste && .build/debug/PrintouTeste --selftest-ui .build/printou-selftest-ui --so "seletor:"`
Plan: `.specs/features/seletor-rapido-sem-mira/plan.md`

15 checks in 2 slices · 0 one-way doors · 0 open, of which 0 block

> `Run ui` abre janelas e posta teclas e cliques reais: roda só numa rodada combinada com o Lucas
> (memória "testes com janela atrapalham"). Builders e revisores nunca o rodam; usam `Run unit`.

## Checks

### S1 - O seletor abre em até 300 ms e o primeiro clique conta

**C1** - Um atalho global real (⌃⌥⇧⌘F19 registrado no `HotKeyCenter` chamando `perform(.captureArea)`) põe o seletor em todos os monitores em até 300 ms, medidos pelo teste do instante do atalho até todas as janelas do seletor visíveis, e o log `app.printou.Printou`/`captura` ganha exatamente 1 linha no formato `seletor pronto ms=<n> fotos=<f> telas=<t>` com `n ≤ 300` e `t` igual ao número de monitores (AC 1).
Proof: run ui | PASS seletor: atalho abre em até 300 ms

**C2** - O item real "Capturar área" do menu (`AppDelegate.action(.captureArea, …)`, via `performActionForItem`) põe o seletor na tela em até 420 ms do clique no item (120 ms de espera do menu + 300 ms), e a linha `seletor pronto` traz `n ≤ 300` (AC 2).
Proof: run ui | PASS seletor: menu abre em até 300 ms depois da espera

**C3** - Cada uma das 6 outras ações que abrem o seletor (`captureFullscreen`, `captureWindow`, `allInOne`, `captureText`, `scrollingCapture`, `recordScreen`) grava 1 linha `seletor pronto` com `n ≤ 300`, e Esc fecha o seletor sem captura (AC 3).
Proof: run ui | PASS seletor: as outras ações abrem em até 300 ms

**C4** - Com outro app ativo (o teste ativa o Finder ou o app anterior), o seletor aberto pelo atalho recebe um pressionar-arrastar-soltar de 213 × 141 pt feito por eventos reais do sistema (`CGEvent` em `.cghidEventTap`), sem clique anterior. O primeiro evento que chega ao processo é o pressionar, numa janela do seletor, com o Printou ativo. O seletor entrega 1 imagem cujo tamanho, dividido pela escala do monitor, é exatamente o do retângulo entre o ponto pressionado e o último ponto arrastado antes de soltar que o sistema entregou ao seletor, arredondado para fora até o ponto inteiro (`integral`, como em `04bffac`) (AC 4; revisado com o Lucas: o sistema entrega eventos simulados até 2 pt fora do ponto pedido).
Proof: run ui | PASS seletor: primeiro arraste com outro app ativo

**C5** - Logo que o seletor aparece, antes de qualquer movimento do mouse e com outro app ativo antes do atalho, `NSCursor.current` é `NSCursor.crosshair` (AC 5).
Proof: run ui | PASS seletor: cursor em cruz desde o início

**C6** - Com "Congelar a tela" ligado, uma janela de teste magenta que fica verde assim que uma janela do seletor aparece sai magenta na captura de área sobre ela: a foto vem antes do seletor (AC 6, AD-003).
Proof: run ui | PASS seletor: foto antes do seletor

**C7** - Dois atalhos reais com 10 ms de intervalo deixam exatamente 1 seletor por monitor (uma linha `seletor pronto`), e um Esc fecha todos com 0 capturas (AC 7).
Proof: run ui | PASS seletor: atalho repetido abre um só

**C8** - Com uma falha simulada na preparação, o atalho mostra o HUD de erro e nenhum seletor; o atalho seguinte, sem falha, abre o seletor em todos os monitores (AC 8).
Proof: run ui | PASS seletor: falha na preparação libera o próximo

**C15** - Um pressionar-arrastar-soltar real feito no mesmo instante em que o seletor aparece (antes de o sistema registrá-lo), com outro app ativo e com o Printou ativo, não trava o seletor: 300 ms depois ele continua em todos os monitores, o Printou está ativo e o seletor tem o teclado. O seletor entrega 1 imagem cujo tamanho, dividido pela escala do monitor, é exatamente o do retângulo entre o último ponto pressionado e o último ponto arrastado antes do último soltar que o sistema entregou ao seletor, arredondado para fora até o ponto inteiro, num arraste pedido de 213 × 141 pt (AC 4, AC 7; achado na rodada de interface; tamanho revisado com o Lucas como no C4).
Proof: run ui | PASS seletor: clique cedo não trava o seletor

**C16** - Com "Congelar a tela" ligado e o seletor de área aberto sobre uma janela magenta, numa foto da tela pelo ScreenCaptureKit: antes de pressionar, um ponto que ficará dentro da seleção e um que ficará fora têm o canal vermelho a até 8 de diferença (película uniforme). Com o mouse pressionado e arrastado, o ponto de dentro tem o vermelho pelo menos 8 acima do que tinha antes de pressionar (a película sai de dentro) e pelo menos 50 acima do de fora (o escurecimento fica fora) (AC 9, AC 10; achado ao tirar o desenho de tela cheia do primeiro quadro, com o Lucas: "pode seguir com a 2").
Proof: run ui | PASS seletor: película parada e retângulo no arraste

**C17** - Com outro app ativo e o primeiro pedido de frente do seletor recusado (simulado por `SelectionSession.skipNextActivation`), depois do atalho real o Printou fica ativo e uma janela do seletor fica com o teclado em até 700 ms, e um Esc fecha com 0 capturas (AC 7; achado do Verifier: a regra de pedir a frente de novo não tinha prova).
Proof: run ui | PASS seletor: pede a frente de novo quando o macOS recusa

**C18** - Na abertura do app, `AppDelegate` chama `SelectionSession.warmUp()` (AC 1; achado do Verifier: o aquecimento do `--selftest-ui` vem do próprio teste).
Proof: `grep -q 'SelectionSession.warmUp()' Sources/Printou/App/AppDelegate.swift`

**C19** - Depois de dois atalhos reais com 10 ms de intervalo, um arraste de 200 × 150 pt no seletor entrega 1 imagem de 200 × 150 pt na escala do monitor (AC 7; achado do Verifier: o "continua aceitando clique" não era exercido).
Proof: run ui | PASS seletor: atalho repetido aceita o arraste

**C14** - As fotos dos monitores saem ao mesmo tempo: com 2 monitores simulados cuja foto leva 150 ms cada, a etapa de fotos termina em menos de 250 ms e devolve as 2 fotos na ordem dos monitores (AC 1, caso forte de 2 monitores).
Proof: run unit | PASS seletor: fotos dos monitores em paralelo

### S2 - Seletor sem linhas, lupa e coordenadas

**C9** - Com uma foto sintética de cor única e o mouse no centro, o seletor no modo área desenha, antes de arrastar, só o escurecimento uniforme (nenhum pixel da linha e da coluna do mouse nem da região onde ficava a lupa difere do escurecimento); arrastando, desenha o retângulo, o escurecimento de fora e o rótulo `<largura> × <altura>`, e nenhum pixel de lupa ou de linha fora do retângulo e do rótulo (AC 9).
Proof: run unit | PASS seletor: sem linhas, lupa e coordenadas

**C10** - No modo área sem arraste, um `mouseMoved` para outro ponto deixa a imagem do seletor idêntica pixel a pixel à de antes (AC 10).
Proof: run unit | PASS seletor: mover o mouse não muda a tela

**C11** - Com `crosshair`, `magnifier` e `showCoordinates` gravados como `true` no UserDefaults, a imagem do seletor antes de arrastar é igual à do C9 (AC 11).
Proof: run unit | PASS seletor: ajustes antigos ligados não desenham nada

**C12** - O código da tela Ajustes não tem a seção "Mira", nem "Mostrar linhas de mira", "Mostrar lupa" ou "Mostrar coordenadas", e a seção "Captura" mantém "Congelar a tela ao capturar", "Intervalo do timer" e "Mostrar o cursor nas capturas"; `Settings` não tem mais `crosshair`, `magnifier` nem `showCoordinates` (AC 12).
Proof: `! grep -rqE 'Section\("Mira"\)|Mostrar linhas de mira|Mostrar lupa|Mostrar coordenadas|\.crosshair\b.*Settings|var (crosshair|magnifier|showCoordinates)\b' Sources && grep -q 'Congelar a tela ao capturar' Sources/Printou/Settings/SettingsWindow.swift && grep -q 'Intervalo do timer' Sources/Printou/Settings/SettingsWindow.swift && grep -q 'Mostrar o cursor nas capturas' Sources/Printou/Settings/SettingsWindow.swift`

**C13** - `README.md` e `docs/ROADMAP.md` não citam mira, lupa nem coordenadas na descrição da captura (AC 13).
Proof: `! grep -niE '\b(mira|lupa|coordenadas)\b' README.md docs/ROADMAP.md`

## Coverage

| Set (size) | Member -> proof | Unproven |
| --- | --- | --- |
| entradas que abrem o seletor (3) | atalho C1 · menu C2 · ações do código (URL e atalhos usam `perform`) C3 | - |
| ações que abrem o seletor (7) | `captureArea` C1 · `captureFullscreen` C3 · `captureWindow` C3 · `allInOne` C3 · `captureText` C3 · `scrollingCapture` C3 · `recordScreen` C3 | - |
| estados do seletor no plano (5) | Preparando→Aberto C1 · Preparando→erro C8 · Aberto→Arrastando C4, C15, C19 · Arrastando→fim C4, C15, C19 · Aberto→Esc C3, C7, C17 | - |
| o que o seletor desenha (4 estados) | antes de arrastar C9 · arrastando C9 · mover sem arrastar C10 · ajustes antigos C11 | - |
| ajustes removidos (3) | `crosshair` C12, C11 · `magnifier` C12, C11 · `showCoordinates` C12, C11 | - |
| leitores das preferências (4) | `SelectionView.draw` C9 · `SettingsWindow` C12 · `README.md` C13 · `docs/ROADMAP.md` C13 | - |
| exemplos do AC 1 (2) | monitores do Mac da rodada C1 (`t` = número de monitores) · 2 monitores C14 | - |

## Swept

- validation: n/a - nenhuma entrada de usuário nova
- failure modes: C8
- idempotency: C7, C19
- authorization: existing - `Permissions.ensureScreenCapture` antes de preparar
- concurrency: C7, C14; C6 (a foto continua antes do seletor)
- data lifecycle: n/a - três chaves ficam órfãs no UserDefaults, sem leitor (C11)
- dependency failure: C8
- state transitions: C1, C4, C7, C8 (Arrastando→Aberto com menos de 4 pt: existing - `SelectionView.mouseUp`, sem mudança)
- observability: C1 (linha `seletor pronto`), C2, C3

## Handoff

- **Settled mid-build:** 2026-12-17 - rodada de interface liberada: "Pode seguir"; nova rodada: "sim, máxiimo de 3 minutos"; rodada final: "vai"; pedido de mais uma rodada (C4/C15 em `bce9d4b`): "Nào." — parado; depois liberou a rodada 5: "roda a rodada"; C4/C15 medidos contra os pontos que o sistema entregou, com mais uma rodada para confirmar: "Mudar C4/C15 (Recomendado)"; limite exato pelo arredondamento para fora: "Corrigir assim (Recomendado)"; C1 a frio em 403 ms: "Investigar com rodadas" (só o teste do atalho a frio, até 3 rodadas de ~20 s); ganhar margem mudando o seletor e rodar a rodada completa, depois Verifier e PR: "pode seguir com a 2"; C4/C15 até o último ponto arrastado: "Corrigir assim (Recomendado)"; rodada final depois dos achados do Verifier: "segue."; seletor sem teclado: "Pedir a frente de novo (Recomendado)", com 1 rodada completa
- **Dispatched:** builder lote 2 (claude opus) a partir de `6f0ef9c` - returned (`6cea69e`, `d6db1ca`); Verifier final (claude opus, só leitura) sobre `04bffac..05fd533`
- **Boundary:** C9–C13 closed at `6f0ef9c`
- **Abandoned:** C4 clicava 3 ms depois de o seletor aparecer, antes de o WindowServer registrar a janela; nenhuma pessoa reage nesse tempo. O teste do C4 passou a esperar 100 ms (a afirmação do C4 não fala de tempo) e o clique imediato virou o C15, com a correção: primeiro quadro desenhado antes de mostrar e o seletor retoma o foco se o perder enquanto aberto.
- **Walked:** rodada de interface 1 (18:52): C1 327 ms na partida a frio (demais aberturas 106–131 ms) e C4 sem nenhum evento recebido. Experimentos com `--so experimento:` mostraram: clique em 0–5 ms após o seletor aparecer se perde e ativa o app de baixo, deixando o seletor sem teclado; com 50 ms, 100 ms e 300 ms chega. Aquecimento na abertura levou a partida a frio a 256 ms. Rodada 2 (`a50938a`): C1 315 ms pelo teste (log 198 ms), C4/C5/C15 contaminados — o `pressGlobal` deixava ⌃⌥⇧⌘fn presos no estado do sistema (flags 0x9E0000), o que também derrubava o teste antigo "ajustes: fundo automático" (lê ⇧ ao vivo). Teclas soltas à mão e helper corrigido em `bc85553`. Rodada 3 (`bc85553`, 1 min 34 s, teclas limpas no fim): C1 307 ms no log/338 ms no teste (foto fria ~147 ms), C4 e C15 entregam a captura mas 1–6 % maior (216 × 143 pt), proporcional ao arraste — aceleração do mouse nos eventos postados. `4ce78fd`: foto de 1 pt no aquecimento (esperada pelo harness antes do 1º teste) e deltas explícitos nos eventos.
- **Lotes:** 1 = S2 (C9–C13): tirar linhas, lupa, coordenadas e ajustes, testes de desenho no `--selftest`, docs · 2 = S1 (C1–C8, C14): fotos em paralelo, linha `seletor pronto`, cursor e primeiro clique, testes `seletor:` no `--selftest-ui` (escritos, não rodados). Em sequência: os dois mexem em `SelectionOverlay.swift`.
- **Base da feature:** `04bffac`

## Roteamento

| Lote | Slices | Builder | Nível | Por quê |
|---|---|---|---|---|
| 1 | S2 | codex gpt-6.1-sol medium (provas pelo orquestrador se a sandbox não abrir o AppKit) | medio | remoção mecânica + teste de desenho headless com padrão no `SelfTest`, 0 portas |
| 2 | S1 | claude opus | pesado | integração atalho → coordenador → ScreenCaptureKit → seletor, concorrência e ativação; provas só na rodada de interface combinada, então o código precisa sair certo sem rodar |

Verificação por lote: lote do Codex → orquestrador Claude roda `Run unit` e as provas de grep; lote do Claude → agente Claude novo (só leitura, sem `--selftest-ui`) · Verifier final: claude opus

Lote 1: verde em `6f0ef9c` (1 tentativa do Codex; o orquestrador corrigiu a leitura das linhas do bitmap no teste do C9, que inverte o eixo y duas vezes — defeito do teste, achado ao rodar as provas fora da sandbox)
Lote 2: `--selftest` verde em `d6db1ca` (1 tentativa); provas de interface (C1–C8) aguardam a rodada combinada com o Lucas. A verificação do lote por agente novo foi absorvida pelo Verifier final, porque as provas do lote só rodam nessa rodada.
Rodada 4 (`4ce78fd`): 7/9 de interface; C1 223 ms; C4/C15 com o clique entregue 2 pt ao lado do pedido (cursor longe). `bce9d4b` estaciona o cursor antes — NÃO confirmado em rodada.
Rodada 5 (`bce9d4b`, `check_proofs.py`): 14 pass, 3 fail. C1–C3 e C5–C8 verdes. C4/C15: todos os eventos chegam ao seletor com o Printou ativo, mas o pressionar chega em (98,1050) em vez de (100,1049) mesmo com o cursor estacionado; captura 216 × 144 pt (C15: 225 × 147 pt) contra 213 × 141 pt. Estacionar o cursor não mudou nada.
Rodada 6 (`5711416`, C4/C15 medidos pelos pontos entregues): 14 pass, 3 fail. C15 verde. C4: captura 216 × 144 pt, arraste entregue 215,1 × 142,5 pt (98,2→313,3; 907,7→1050,2) — é exatamente o `sel.integral` que já existia em `04bffac` (arredonda para fora até 1 pt de cada lado), então o limite de 1 pt do check estava apertado demais. C1 falhou na partida a frio: `seletor pronto ms=403`, 431 ms pelo teste (rodadas 4 e 5 passaram, 223 ms na 4).
C1 a frio, rodada A (`9fa96ff`, foto de 1 pt em cada monitor no aquecimento + linha `etapas` em `captura-etapas`): 255 ms — inicio=7 lista=11 fotos=80 montar=67 mostrar=75. Rodada B (detalhe): 248 ms — fotos=57 montar=77 mostrar=75; detalhe janela=29 dica=6 desenho=28 frente=13 foco=2 cursor=0 flush=73. O maior custo é o `CATransaction.flush` (3 janelas de tela cheia com a foto congelada), seguido de criar as janelas e desenhar o primeiro quadro. Rodada C (experimento sem commit, 2 lançamentos): sem a foto na camada 169 ms (flush=21 desenho=13); sem o desenho da `SelectionView` 186 ms (flush=51 desenho=8). A película do primeiro quadro passa a ser a cor da camada.
Rodada 7 (`13ba573`, completa): 14 pass, 4 fail. C16 verde. C1: 190 ms (etapas fotos=64 montar=45 mostrar=52, flush=48), mas o Esc do fim não achou o seletor com o teclado ("uma janela com o teclado (OverlayWindow)") — 1ª vez em 8 aberturas a frio; o Printou provavelmente não foi ativado. C4: captura 216 × 142, pressionado 98,2 → último arrastado 313,3 dá 216 × 142 pelo `integral`; o soltar chegou em 313,0. C15: captura 217 × 144 = pressionado (100,1049) → último arrastado (317,0; 905,2); arrastes a mais chegaram depois do 313,4. O retângulo do seletor termina no último ponto arrastado (`mouseUp` não muda a seleção, como em `04bffac`), então medir até o ponto solto foi erro do check.
Rodada 8 (`05fd533`, completa): 17 pass, 0 fail. C1 177 ms (fotos=56 montar=42 mostrar=50, flush=48).
Verifier (`05fd533`): FAIL, 10 achados. Correções: C10 conta os pedidos de redesenho (`redrawRequests`; `needsDisplay` não serve de medida, sem janela lê `false` e numa janela fica `true`), confirmado por mutação (redesenho ao mover → FAIL); C9 confere `sizeLabel`; C14 confere a ordem também com 200/50 ms; C1 compara o `ms` do log com o do teste; C4/C15 exigem o arraste entregue a ±6 pt dos 213 × 141 (até 4 pt nas rodadas); C15 diz o caminho em `NOTA` e exige a recuperação ao menos 1 vez; C5 confere `NSCursor.currentSystem`; C17, C18 e C19 novos.
