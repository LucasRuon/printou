# Editor travado ao desfazer — checks

Build: `swift build`
Run unit: `.build/debug/Printou --selftest .build/printou-selftest`
Run ui: `cp -f .build/debug/Printou .build/debug/PrintouTeste && .build/debug/PrintouTeste --selftest-ui .build/printou-selftest-ui`
Plan: `.specs/features/editor-travado-ao-desfazer/plan.md`

33 checks in 4 slices · 0 one-way doors · 0 open

## Checks

### S1 - Desfazer tudo e fechar

**C1** - Conteúdo igual ao da abertura não é alteração: 1 destaque e 1 desfazer → não; 2 destaques e 1 desfazer → sim; 2 destaques, 2 desfazer e 1 refazer → sim; desenhar 1 e apagar → não (S1 AC 1).
Proof: run unit | PASS alterado: compara com a abertura

**C2** - Conteúdo igual ao da última gravação não é alteração: A, salvar, B, desfazer → não; mais um desfazer → sim; refazer → não (S1 AC 2).
Proof: run unit | PASS alterado: compara com a última gravação

**C3** - Fundo, corte e tamanho de saída de volta ao valor inicial não são alteração; qualquer um diferente é (S1 AC 3).
Proof: run unit | PASS alterado: fundo, corte e tamanho

**C4** - Desfazer o objeto que fez a tela crescer devolve o tamanho original da imagem e não é alteração (S1 AC 4).
Proof: run unit | PASS alterado: tela que cresceu

**C5** - Ferramenta, zoom, e cor ou espessura sem objeto selecionado não são alteração; cor com objeto selecionado é (S1 AC 1, Assumptions).
Proof: run unit | PASS alterado: o que não conta

**C6** - Com tudo desfeito, o clique no X fecha o editor com zero perguntas, e ⌘W também (S1 AC 1–4).
Proof: run ui | PASS ui: fecha direto pelo X e por ⌘W

**C7** - Com tudo desfeito, arrastar com a ferramenta Destaque acrescenta exatamente 1 objeto (S1 AC 5).
Proof: run ui | PASS ui: desenha depois de desfazer tudo

**C8** - O editor com tudo desfeito é igual a `.specs/features/editor-travado-ao-desfazer/captures/editor-travado.png` (S1 AC 5).
Proof: browser - abrir a imagem no editor de 1020 × 668 pt na tela Retina, desenhar 1 destaque, desfazer e salvar `captures/editor-travado.running.png`

**C9** - Texto em digitação entra na imagem antes da decisão: "oi" sem Enter → pergunta e 1 objeto de texto "oi"; campo vazio sem outra alteração → fecha (S1 AC 6).
Proof: run ui | PASS ui: texto em digitação ao fechar

**C10** - As quatro gravações (Salvar em imagem, Salvar em projeto, Salvar como imagem, Salvar como projeto) zeram a alteração (S1 AC 2).
Proof: run ui | PASS ui: as quatro gravações

**C33** - Mudar só um campo de um objeto salvo (tipo, cor, espessura, início, fim, pontos, texto, fonte, número ou imagem) conta como alteração (S1 AC 1, 2; achado 2 do Verifier).
Proof: run unit | PASS alterado: cada campo do objeto

### S2 - A pergunta fica na janela

**C11** - Com alterações, o X e ⌘W mostram "Salvar as alterações?" como folha do próprio editor, com "Salvar", "Cancelar" e "Descartar", e sem diálogo modal do app (S2 AC 1).
Proof: run ui | PASS ui: pergunta presa à janela

**C12** - "Salvar" na pergunta grava no arquivo que o ⌘S usaria, com a anotação nos pixels, e fecha (S2 AC 2).
Proof: run ui | PASS ui: pergunta Salvar

**C13** - Falha ao gravar mantém o editor aberto com as mesmas anotações e mostra aviso que começa com "Não consegui salvar" (S2 AC 3).
Proof: run ui | PASS ui: pergunta Salvar com falha

**C14** - "Cancelar" e Esc mantêm o editor aberto com as mesmas anotações, e o arrasto seguinte acrescenta 1 objeto (S2 AC 4).
Proof: run ui | PASS ui: pergunta Cancelar e Esc

**C15** - "Descartar" fecha e o arquivo continua byte a byte igual (S2 AC 5).
Proof: run ui | PASS ui: pergunta Descartar

**C16** - Com a pergunta aberta em A, um arrasto em B acrescenta 1 objeto em B e a pergunta continua em A (S2 AC 6).
Proof: run ui | PASS ui: outro editor continua livre

**C17** - Depois de ir a outro app e voltar, a pergunta continua presa ao editor, visível e respondendo (S2 AC 7).
Proof: run ui | PASS ui: pergunta depois de trocar de app

### S3 - Um print novo sempre responde

**C18** - Com cada um dos três diálogos aberto (limpar histórico, nome do preset, escolha de pasta), arrastar e soltar fecha o seletor e entrega 1 imagem do tamanho da área vezes a escala (S3 AC 1).
Proof: run ui | PASS ui: área com diálogo aberto

**C19** - Com cada um dos três diálogos aberto, Esc fecha o seletor com zero capturas e o diálogo continua aberto (S3 AC 2).
Proof: run ui | PASS ui: Esc com diálogo aberto

**C20** - Com diálogo aberto, "Capturar janela" entrega a janela clicada e "Capturar tela inteira" entrega o monitor clicado (S3 AC 3).
Proof: run ui | PASS ui: janela e tela inteira com diálogo aberto

**C21** - Com diálogo aberto, a barra de "Tudo em um" executa o botão clicado e fecha com Esc (S3 AC 4).
Proof: run ui | PASS ui: Tudo em um com diálogo aberto

**C22** - Com diálogo aberto, a rolagem faz 2 ou mais leituras da área, "Concluir" entrega 1 imagem e "Cancelar" entrega zero (S3 AC 5).
Proof: run ui | PASS ui: rolagem com diálogo aberto

**C23** - Com diálogo aberto, na gravação o botão de iniciar começa a gravar, o tempo avança, o de parar encerra e o de cancelar fecha a barra sem gravar (S3 AC 5).
Proof: run ui | PASS ui: gravação com diálogo aberto

**C24** - Depois da captura, o diálogo aceita a resposta e devolve o botão clicado (S3 AC 6).
Proof: run ui | PASS ui: diálogo responde depois do print

**C25** - Com a pergunta presa a um editor, um print novo de área entrega 1 imagem (S3 AC 7).
Proof: run ui | PASS ui: área com a pergunta de salvar aberta

**C26** - O atalho global dispara a ação com um diálogo aberto (S3 AC 1).
Proof: run ui | PASS ui: atalho global com diálogo aberto

**C32** - Com "Abrir imagem" aberto pelo atalho ou pelo menu do app, o atalho global de captura abre o seletor em todas as telas, e o diálogo continua aberto (S3 AC 1, 2; achado 5 do Verifier).
Proof: run ui | PASS ui: diálogo do app não segura o atalho

### S4 - Registro para confirmar a causa

**C27** - Um clique no editor grava exatamente 1 linha com subsistema `app.printou.Printou`, categoria `editor`, número da janela, ferramenta, janela ativa, modal `nenhum` e seletor (S4 AC 1).
Proof: run ui | PASS log: clique no editor

**C28** - Um clique no editor com diálogo modal aberto também grava 1 linha, com o tipo do diálogo (S4 AC 1).
Proof: run ui | PASS log: clique com diálogo aberto

**C29** - Tentar fechar grava 1 linha com `fechou` sem alteração e 1 com `perguntou` com alteração (S4 AC 2).
Proof: run ui | PASS log: resultado do fechamento

**C30** - Nenhuma linha traz o nome do arquivo nem o texto digitado (S4 AC 3).
Proof: run ui | PASS log: sem dados pessoais

**C31** - `/usr/bin/log show --last 1h` com o filtro do subsistema lista as linhas gravadas (S4 AC 4).
Proof: `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"' | grep -q "resultado=perguntou"`

## Coverage

| Set (size) | Member -> proof | Unproven |
| --- | --- | --- |
| exemplos da abertura, S1 AC 1 (4) | 1 e 1 desfazer C1 · 2 e 1 desfazer C1 · refazer C1 · apagar C1 | - |
| exemplos da gravação, S1 AC 2 (3) | desfazer B C2 · desfazer A C2 · refazer C2 | - |
| exemplos do fundo e corte, S1 AC 3 (3) | fundo volta C3 · fundo ligado C3 · desfazer corte C3 | - |
| conteúdo comparado (5) | objetos C1 · corte C3 · imagem base C4 · fundo C3 · tamanho de saída C3 | - |
| campos do objeto (10) | tipo C33 · cor C33 · espessura C33 · início C33 · fim C33 · pontos C33 · texto C33 · fonte C33 · número C33 · imagem C33 | - |
| texto em digitação, S1 AC 6 (2) | com texto C9 · vazio C9 | - |
| gravações do editor (4) | Salvar imagem C10 · Salvar projeto C10 · Salvar como imagem C10 · Salvar como projeto C10 | - |
| formas de fechar (2) | X C6 C11 · ⌘W C6 C11 | - |
| respostas da pergunta (5) | Salvar C12 · falha C13 · Cancelar C14 · Esc C14 · Descartar C15 | - |
| diálogos do Printou, S3 (3) | limpar histórico C18 C19 · nome do preset C18 C19 · escolha de pasta C18 C19 | - |
| operações com diálogo aberto (6) | área C18 · janela C20 · tela inteira C20 · Tudo em um C21 · rolagem C22 · gravação C23 | - |
| estados do fechamento (4) | sem alteração C6 · alterado C11 · perguntando C14 · fechado C12 C15 | - |
| controles da captura (2) | Desfazer C6 · Destaque C7 | - |

## Swept

- validation: C9
- failure modes: C13
- idempotency: existing - com a folha aberta, o botão de fechar da janela fica desabilitado pelo AppKit
- authorization: existing - `Permissions.ensureScreenCapture` antes de qualquer captura
- concurrency: C16 C25; existing - `CaptureCoordinator.busy` serializa as capturas
- data lifecycle: C10 C12 C15
- dependency failure: C13
- state transitions: C1 C2 C14
- observability: C27 C28 C29 C30

## Handoff

- **Settled mid-build:** 2026-12-17, Lucas: "Chega de teste. Ajusta, e sobe o PR logo." Por isso as provas completas, a foto e o gate não foram refeitos em `06c4881`; a última rodada completa verde é `eb0e331`.
- **Dispatched:** Verifier em `44f529f` returned; telas rodada 1 em `44f529f` returned; telas rodada 2 em `eb0e331` returned (matches); depois do julgamento, a foto ganhou só uma margem cinza de 2 a 8 px para ter o tamanho do print, sem mudar a escala nem a janela
- **Boundary:** base `3444841`; lote 1 = C1–C5; lote 2 = C6–C31
- **Abandoned:** none
- **Walked:** editor aberto por `PrintouTeste --selftest-ui <pasta> --foto <base> 1020 668` na tela Retina, 1 destaque desenhado e desfeito; janela fotografada a 2040 × 1336 px e reduzida à mesma escala do print de Lucas, que já veio reduzido (1020 pt = 1270 px). Para chegar ao estado: abrir uma captura no editor, usar Destaque (H) e ⌘Z. Toda a S1–S4 foi exercitada com eventos de mouse e teclado pela suíte `ui`.

## Roteamento

| Lote | Checks | Builder | Nível | Por quê |
| --- | --- | --- | --- | --- |
| 1 | C1–C5 | codex gpt-6.1-sol medium | medio | regra de comparação em `EditorDocument` com prova no autoteste do host, 0 portas |
| 2 | C6–C31 | claude opus | pesado | janelas AppKit, folha, diálogo modal, log e autoteste com interface, sem padrão a copiar |

Verificação por lote: lote do Codex → orquestrador Claude roda as provas; lote do Claude → agente Claude novo · Verifier final: claude opus

Lote 1: verde em 009ac8d (1 tentativa)

Lote 2: verde em 44f529f (1 tentativa). Verificação do lote 2: feita pelo Verifier final, agente novo, por ser o último lote.
