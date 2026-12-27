# Editor travado depois de desfazer

**Approved**: 2026-12-16 - user: "sim"

> Build this with **tlc-implement**. Every criterion becomes a check with a proof; nothing under
> the open questions is settled while building.

## Problem

Lucas desfez as alterações de um print no editor e a janela parou de responder: não aceitava edição nem fechava no X. Só voltou depois de outro print. Ele não viu nenhum alerta. O print anexado mostra o editor com "Desfazer" apagado e "Refazer" aceso, ou seja, com tudo desfeito.

Uma cópia isolada do código (macOS 27, três monitores, cliques simulados dentro do app) mostrou:

- Depois de desfazer tudo, o documento continua marcado como alterado, porque `changeCount` só cresce. O X abre "Salvar as alterações?" sem haver nada a salvar.
- Esse alerta é modal do app inteiro. Com ele aberto, o editor ignora cliques e o seletor de um novo print cobre a tela sem aceitar mouse nem Esc.
- O alerta abre no centro do monitor, não sobre o editor. Com o editor no canto do monitor de 3440 px, ficou a 560 pt dele. Ao trocar de app, o alerta cai do nível 8 para o 0 e pode ficar atrás de outras janelas.
- O botão "Desfazer" não trava nada: 21 cliques rápidos até ele se desabilitar, e o editor seguiu respondendo.

- Pelas medidas, o print anexado saiu da tela Retina do MacBook (editor de 1020 × 668 pt). Nessa tela, um alerta aberto no centro ficaria sobre o editor e apareceria no print. Isso enfraquece a hipótese do alerta para aquele instante (medido em 2026-12-16, depois da aprovação).

- No print, "Concluir" está aceso. Fotografado em três estados, o editor só fica assim quando tem o teclado; com outro diálogo na frente, o botão apaga. Logo, no instante do print nenhum diálogo bloqueava o editor (medido em 2026-12-17). O travamento reproduzido é real, mas não explica aquele instante.

**A causa do caso relatado continua desconhecida.** O alerta escondido explicaria a janela sem resposta e o X que não fecha, mas não o print anexado nem por que o print novo destravou: na reprodução, ele também ficou bloqueado. Os logs do macOS no horário não registram o momento. Por isso a fatia S4 existe.

Quando isto for entregue, desfazer tudo e fechar funciona na hora, nenhuma pergunta do editor fica perdida em outro ponto da tela, e um print novo sempre responde.

## Shape

Reutiliza o histórico de desfazer, a gravação e o seletor atuais; nenhuma tela nova. A regra "há algo a salvar?" fica em `EditorDocument`, que o `--selftest` já exercita sem interface.

1. X ou ⌘W -> `EditorWindowController` (exists) - confirma o texto em digitação e pergunta ao documento se há algo a salvar
2. `EditorDocument` (exists) - compara o conteúdo atual com o da abertura ou da última gravação: objetos, corte, imagem base, fundo e tamanho de saída
3. `EditorWindowController` (exists) - sem diferença, fecha; com diferença, mostra a pergunta presa à própria janela e fecha, salva ou mantém conforme a resposta
4. Atalho ou menu de captura -> `CaptureCoordinator` (exists) - abre o seletor mesmo com um diálogo do Printou aberto
5. `SelectionSession` (exists), `AllInOneBar` (exists), `ScrollingCaptureSession` (exists) e `RecordingController` (exists) - suas janelas recebem mouse e teclado durante o diálogo
6. out: a janela fecha ou continua editável, e o clique no editor deixa uma linha no log do macOS

```mermaid
sequenceDiagram
    actor Lucas
    participant EditorWindowController
    participant EditorDocument
    participant CaptureCoordinator
    participant SelectionSession
    participant AllInOneBar
    participant ScrollingCaptureSession
    participant RecordingController
    Lucas->>EditorWindowController: 1. X ou ⌘W
    EditorWindowController->>EditorDocument: 2. difere do aberto ou salvo?
    EditorDocument-->>EditorWindowController: 3. não: fecha / sim: pergunta presa à janela
    EditorWindowController-->>Lucas: 6. fecha ou continua editável, com 1 linha no log
    Lucas->>CaptureCoordinator: 4. atalho de captura, com diálogo aberto
    CaptureCoordinator->>SelectionSession: 5. seletor recebe mouse e teclado
    SelectionSession->>AllInOneBar: 5. Tudo em um
    SelectionSession->>ScrollingCaptureSession: 5. rolagem
    SelectionSession->>RecordingController: 5. gravação
```

**Changes underneath**

| Front | What changes |
| --- | --- |
| domain | "Alterado" significava "houve alguma edição desde a gravação"; passa a significar "o conteúdo difere do que foi aberto ou salvo". Só `windowShouldClose` decide por isso hoje. |
| stored data | Nada a migrar. O formato `.printou` e os arquivos de imagem não mudam. |
| readers | As quatro gravações do editor (Salvar, Salvar como em imagem, Salvar como em projeto, Salvar em projeto) passam a marcar o conteúdo salvo, não um contador. |

Data: none - a comparação vive na memória enquanto a janela está aberta.

```mermaid
stateDiagram-v2
    [*] --> SemAlteracao : abrir
    SemAlteracao --> Alterado : editar, desfazer ou refazer para longe do salvo
    Alterado --> SemAlteracao : voltar ao conteúdo salvo
    Alterado --> SemAlteracao : salvar
    SemAlteracao --> Fechado : X ou ⌘W
    Alterado --> Perguntando : X ou ⌘W
    Perguntando --> Alterado : Cancelar, Esc ou falha ao salvar
    Perguntando --> Fechado : Salvar ou Descartar
    Fechado --> [*]
```

## Surface

None - nothing consumed outside

## Landing

None - mudanças de comportamento locais, sem formato gravado, contrato ou dependência nova. As duas regras que valem para o futuro estão em `.specs/STATE.md` (AD-001 e AD-002).

## Criteria

### S1: Desfazer tudo e fechar (P1)

Sem nada a perder, o X fecha na hora.

**Acceptance Criteria**

1. WHEN Lucas clica no X ou usa ⌘W com o conteúdo igual ao da abertura THEN o editor SHALL fechar com zero perguntas.
   - 1 destaque, 1 desfazer → fecha; 2 destaques, 1 desfazer → pergunta; 2 destaques, 2 desfazer, 1 refazer → pergunta; desenhar 1 objeto e apagá-lo com Delete → fecha
2. WHEN Lucas clica no X com o conteúdo igual ao da última gravação THEN o editor SHALL fechar com zero perguntas.
   - desenhar A, salvar, desenhar B, desfazer → fecha; mais um desfazer → pergunta; e um refazer em seguida → fecha
3. WHEN Lucas liga o fundo, corta ou redimensiona e depois volta ao valor inicial THEN o editor SHALL fechar pelo X com zero perguntas.
   - ligar e desligar o fundo → fecha; fundo ligado → pergunta; cortar e usar "Desfazer corte" → fecha
4. WHEN Lucas desfaz um objeto que tinha feito a tela crescer THEN o editor SHALL voltar ao tamanho original e fechar pelo X com zero perguntas.
5. WHILE o editor está como em `.specs/features/editor-travado-ao-desfazer/captures/editor-travado.png`, com "Desfazer" apagado e "Refazer" aceso, WHEN Lucas arrasta sobre a imagem com a ferramenta Destaque THEN o editor SHALL acrescentar 1 objeto.
6. IF há um texto em digitação quando Lucas clica no X THEN o editor SHALL incluir esse texto na imagem antes de decidir.
   - "oi" digitado sem Enter → pergunta; campo vazio sem outra alteração → fecha

### S2: A pergunta fica na janela (P1)

A pergunta não se perde e bloqueia só o editor que a fez.

**Acceptance Criteria**

1. WHEN Lucas clica no X ou usa ⌘W com alterações não salvas THEN o editor SHALL mostrar, presa à própria janela, a pergunta "Salvar as alterações?" com os botões "Salvar", "Cancelar" e "Descartar".
2. WHEN Lucas clica em "Salvar" na pergunta THEN o editor SHALL gravar no mesmo destino do ⌘S e fechar.
3. IF a gravação falha depois de "Salvar" THEN o editor SHALL continuar aberto com as anotações e mostrar o aviso que começa com "Não consegui salvar".
4. WHEN Lucas clica em "Cancelar" ou pressiona Esc na pergunta THEN o editor SHALL continuar aberto com as mesmas anotações e aceitar um novo desenho.
5. WHEN Lucas clica em "Descartar" THEN o editor SHALL fechar sem modificar o arquivo.
6. WHILE a pergunta está aberta no editor A, WHEN Lucas desenha no editor B THEN o editor B SHALL acrescentar 1 objeto, com a pergunta ainda aberta em A.
7. WHILE a pergunta está aberta, WHEN Lucas vai para outro app e volta ao editor THEN o editor SHALL mostrar a pergunta ainda presa à janela.

### S3: Um print novo sempre responde (P1)

Nenhum diálogo do Printou deixa o seletor preso na tela.

**Acceptance Criteria**

1. WHILE "Limpar o histórico?", "Nome do preset" ou a escolha de pasta está aberta, WHEN Lucas aciona "Capturar área" pelo atalho, arrasta e solta THEN o Printou SHALL fechar o seletor e entregar a área conforme os ajustes de saída.
2. WHILE um desses diálogos está aberto, WHEN Lucas pressiona Esc no seletor THEN o Printou SHALL fechar o seletor com zero capturas e manter o diálogo aberto.
3. WHILE um desses diálogos está aberto, WHEN Lucas clica em "Capturar janela" ou "Capturar tela inteira" sobre o alvo THEN o Printou SHALL entregar a captura correspondente.
4. WHILE um desses diálogos está aberto, WHEN Lucas marca a área em "Tudo em um" THEN a barra de ações SHALL executar o botão clicado e fechar com Esc.
5. WHILE um desses diálogos está aberto, WHEN Lucas inicia uma captura com rolagem ou uma gravação THEN os controles da operação SHALL responder ao clique em iniciar, concluir e cancelar.
6. WHEN a captura termina com um desses diálogos ainda aberto THEN o diálogo SHALL aceitar a resposta de Lucas.
7. WHILE a pergunta de salvar está presa a um editor, WHEN Lucas faz um novo print de área THEN o Printou SHALL entregar a captura.

### S4: Registro para confirmar a causa (P2)

Se travar de novo, o log do macOS diz o que bloqueou.

**Acceptance Criteria**

1. WHEN Lucas clica em uma janela do editor THEN o Printou SHALL gravar no log, com subsistema `app.printou.Printou` e categoria `editor`, 1 linha com: número da janela, ferramenta, se ela é a janela ativa, o diálogo modal aberto ou `nenhum`, e se há seletor de captura aberto.
   - clique com um diálogo modal aberto → a linha também é gravada, com o tipo do diálogo
2. WHEN Lucas tenta fechar o editor THEN o Printou SHALL gravar 1 linha com o resultado `fechou` ou `perguntou`.
3. The Printou SHALL gravar zero nomes de arquivo, textos digitados ou imagens nesse registro.
4. WHEN Lucas executa `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"'` THEN o macOS SHALL listar as linhas da última hora.

## Out of scope

| Excluded | Why |
| --- | --- |
| Prender às suas janelas os outros diálogos (preset, histórico, pastas, nome da captura) | A resposta escolhida foi deixar o print funcionar com eles abertos; continuam como são |
| Perguntar antes de sair do app com ⌘Q | Hoje o app sai sem perguntar; é outro comportamento, não o travamento relatado |
| Desfazer e refazer o fundo e o redimensionamento | Nunca entraram no histórico; seria recurso novo |
| "Contador começa em" como alteração a salvar | Muda só o próximo contador, não a imagem; num projeto `.printou`, o valor novo se perde sem pergunta, como antes |
| "Nome da captura" e recuperação de gravação abertos durante um print | Nascem dentro da própria captura ou da abertura do app; o print seguinte espera a resposta |
| Editor de vídeo | Não tem pergunta de salvar ao fechar |
| Nova versão e instalação | Trocar o app instalado faz o macOS pedir a permissão de Gravação de Tela de novo; decide-se depois do merge |

## Assumptions

| Assumption | Chosen default | Rationale | Confirmed? |
| --- | --- | --- | --- |
| Conteúdo igual ao aberto ou salvo | Fecha direto; o que o Refazer traria se perde | Resposta: "Fechar direto" | y |
| Lugar da pergunta de salvar | Presa à janela do editor | Resposta: "Preso à janela do editor" (AD-001) | y |
| Print com outro diálogo aberto | O print funciona e o diálogo continua lá | Resposta: "Deixar o print funcionar" (AD-002) | y |
| Registro de diagnóstico | Incluído (S4) | Resposta: "Não vi nenhum alerta", opção que traz o registro | y |
| O que conta como alteração | Objetos, corte, imagem, fundo e tamanho de saída; ferramenta, cor sem objeto selecionado e zoom não contam | É o que muda o arquivo final | n |
| Texto ainda em digitação ao fechar | Entra na imagem antes da decisão | Hoje ele se perde sem aviso se não houver outra alteração | n |
| Editor ou miniatura que abre enquanto outro diálogo está aberto | Aparece, mas só responde depois que o diálogo for respondido | É a regra do macOS para diálogos modais; arquivo e cópia saem na hora | n |

**Open questions:** none - all resolved or logged above.

## Differences from the source

None - the product matches the source

## Sources

- Relato de Lucas, 2026-12-16 - binding - "uma janela de print travou depois de voltar as alterações feitas, não tá nem fechando a janela só desbloqueou depois que fiz outro print."
- ![Editor travado](captures/editor-travado.png) - binding - o editor com tudo desfeito; a aparência não muda. A seta vermelha e o que aparece fora da janela (papel de parede, outras janelas) são do print de Lucas, não do editor
- Reprodução em cópia isolada, 2026-12-16 - binding - comportamento do alerta, do botão "Desfazer" e do seletor descrito em `## Problem`
