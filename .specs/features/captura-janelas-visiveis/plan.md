# Capturar as janelas visíveis no Printou

**Approved**: 2026-12-16 - user: "ótimo. Pode seguir."

> Build this with **tlc-implement**. Cada critério precisa de uma prova.

## Problem

Ao fazer um print, Lucas perde janelas que estavam visíveis, inclusive “Ajustes do Printou” e o histórico da Prancheta. Relata a ausência tanto na seleção quanto só no resultado, por atalhos de Área, Tela inteira e Janela, pelo menu e nas demais ações. Isso impede mostrar a interface e obriga a repetir a captura. Não há imagem anexa nem reprodução gráfica nesta etapa.

O usuário deve conseguir selecionar e entregar a cena que viu ao iniciar um print congelado, inclusive se um painel fechar quando o seletor receber o foco. Janelas normais continuam disponíveis para captura isolada.

## Shape

Reutilizar as fotos por monitor, o seletor e as saídas do Printou. As decisões de inclusão, ordenação, origem da imagem e recorte ficam acessíveis ao `--selftest` sem permissão de tela.

1. `AppDelegate` (exists) - encaminha a ação do atalho, URL habilitada ou item selecionado após a saída do menu. Só abrir o menu não dispara foto.
2. `CaptureCoordinator` (exists) - verifica disponibilidade e permissão. Fixa as preferências da ação, respeita a contagem do timer e a opção de ocultar ícones. A captura iniciada dentro do editor continua após o próprio editor sair da tela.
3. `ScreenCapture` (exists) - para fotos, inclui janelas compartilháveis independentemente do processo, excluindo por identidade os controles da operação. Registra a ordem frontal do Quartz, geometria e fotos por monitor **antes** de ativar o Printou ou dar foco ao seletor. Na escolha de janela, cruza os IDs com as janelas compartilháveis: aceita janelas normais e painéis de aplicativos, inclusive sem título em nível flutuante, sem promover a mesa, a capa dos ícones, o Dock ou a barra de menus a alvos. O filtro de gravação continua separado.
4. `SelectionSession` (exists) - exibe a foto ou a tela ao vivo conforme o ajuste. O primeiro alvo elegível sob o ponteiro vence. Devolve a região, a janela e seu monitor de seleção, o monitor inteiro ou o cancelamento, conforme o gesto.
5. `CaptureCoordinator` (exists) - no modo congelado, usa a foto inicial do monitor para área, tela inteira e recorte de painel transitório. Para janela normal usa captura isolada por ID e composição existente; no modo ao vivo obtém a imagem atual após retirar o seletor. Área anterior e timer vão direto à saída. `AllInOneBar` (exists) recebe a área pronta antes de abrir a barra.
6. `ScrollingCaptureSession` (exists) - quando a ação é rolagem, lê quadros novos da área, excluindo borda, prévia, painel e escurecimento da sessão mesmo se surgirem depois da lista inicial. Devolve a imagem costurada.
7. `CaptureCoordinator` (exists) - envia só o resultado escolhido ao fluxo atual de entrega, ao editor solicitante ou a `TextRecognizer` (exists). Libera as fotos da sessão ao concluir, cancelar ou falhar.

```mermaid
flowchart TD
    AppDelegate -->|1. ação| CaptureCoordinator
    CaptureCoordinator -->|2. preparar| ScreenCapture
    ScreenCapture -->|3. cena interativa| SelectionSession
    ScreenCapture -->|3. foto direta| CaptureCoordinator
    SelectionSession -->|4. escolha ou cancelamento| CaptureCoordinator
    CaptureCoordinator -->|5. área pronta| AllInOneBar
    AllInOneBar -->|5. saída escolhida| CaptureCoordinator
    CaptureCoordinator -->|6. rolagem| ScrollingCaptureSession
    ScrollingCaptureSession -->|6. imagem costurada| CaptureCoordinator
    CaptureCoordinator -->|7. OCR| TextRecognizer
    CaptureCoordinator -->|7. entregar imagem| Output
```

**Changes underneath**

| Front | What changes |
| --- | --- |
| domain | Pertencer ao Printou ou estar acima da camada zero deixa de ser motivo suficiente para omissão. A lista de alvos serve ao destaque; ela não filtra os pixels da foto do monitor. |
| stored data | Nada a migrar. Preferências, última área, arquivos e histórico conservam formatos e destinos. Não armazenar a cena completa como efeito colateral de recortar uma região. |
| readers | Seletor, Tudo em um, OCR, rolagem, editor e `Output` (exists) recebem o conteúdo da modalidade escolhida. `ScreenRecorder` mantém sua própria lista de exceções. |

```mermaid
erDiagram
    CaptureCoordinator ||--|| Settings : consulta
    CaptureCoordinator ||--o| LastArea : reutiliza
    CaptureCoordinator ||--o| CaptureItem : entrega
    History o|--o{ CaptureItem : referenciaArquivosSalvos
```

New: nothing - a correção só muda os pixels que chegam aos destinos existentes. `LastArea` representa as preferências já existentes de monitor e retângulo.

```mermaid
stateDiagram-v2
    [*] --> Livre
    Livre --> Preparando : ação autorizada
    Preparando --> Selecionando : cena inicial pronta
    Preparando --> Resultado : área anterior ou fim do timer
    Selecionando --> Resultado : área, janela ou monitor
    Selecionando --> Escolhendo : Tudo em um
    Escolhendo --> Resultado : ação de imagem ou texto
    Selecionando --> Rolando : iniciar rolagem
    Escolhendo --> Rolando : escolher Rolagem
    Escolhendo --> Livre : encaminhar gravação ou cancelar
    Rolando --> Resultado : concluir
    Rolando --> Livre : cancelar ou falhar
    Selecionando --> Livre : Esc ou falha
    Preparando --> Livre : falha
    Resultado --> Livre : entregar ou informar erro
```

## Surface

None - nothing consumed outside. Os atalhos e o esquema `printou://` mantêm as assinaturas.

## Landing

None - mudanças locais na captura, sem novos contratos ou dependências.

## Criteria

### S1: O que já estava visível entra no print (P1)

O print inclui as próprias janelas do Printou.

**Acceptance Criteria**

1. WHEN o usuário inicia “Capturar área” com “Ajustes do Printou” em primeiro plano e congelamento ligado THEN o Printou SHALL mostrar a janela de Ajustes na seleção.
2. WHEN o usuário arrasta sobre parte dos Ajustes e solta THEN o Printou SHALL entregar a porção selecionada da janela, com os mesmos pixels da foto inicial antes do pós-processamento.
3. WHEN o usuário captura um monitor com imagem fixada, miniatura e aviso anteriores à ação THEN o Printou SHALL incluir os três elementos visíveis.
4. WHEN o usuário captura o editor, o Histórico de capturas ou Boas-vindas pelo atalho global THEN o Printou SHALL incluir cada janela visível na região correspondente.
5. WHEN o usuário inicia uma captura por ⇧⌘I dentro do editor THEN o Printou SHALL inserir no editor a imagem selecionada sem a janela que ele próprio retirou da tela.
6. WHEN o usuário abre e fecha o menu do Printou sem escolher uma captura THEN o Printou SHALL fazer zero leituras de imagem da tela por essa abertura.
7. WHEN o usuário escolhe “Capturar área” no menu THEN o Printou SHALL fotografar a cena disponível após a saída do menu, sem o menu do Printou.
8. WHILE “Ocultar ícones da mesa” está ativo, WHEN o usuário captura a mesa THEN o Printou SHALL manter os ícones cobertos na imagem.
9. WHEN o usuário confirma uma captura interativa THEN o Printou SHALL entregar uma imagem sem a mira, a lupa, as instruções, o destaque ou a barra da própria operação.

### S2: Painéis transitórios continuam na foto (P1)

A seleção congelada preserva o painel que perde o foco.

**Acceptance Criteria**

1. WHILE “Congelar a tela ao capturar” está ligado, WHEN o usuário aciona o atalho de Área, Janela ou Tela inteira com o histórico da Prancheta aberto e capturável THEN o Printou SHALL mostrar o painel no seletor mesmo após a perda de foco.
2. WHEN o usuário recorta o painel nessa cena congelada após ele fechar THEN o Printou SHALL entregar a porção do histórico visível na foto inicial.
3. WHEN o usuário confirma “Capturar tela inteira” por clique ou ↩ após o painel fechar THEN o Printou SHALL entregar a foto inicial do monitor escolhido sem uma segunda leitura da tela no modo congelado.
4. WHEN o usuário pressiona ↩ em Área sem retângulo marcado com o congelamento ligado THEN o Printou SHALL entregar a mesma cena inicial do monitor sob o mouse.
5. WHILE o congelamento e “Mostrar o cursor nas capturas” estão ligados, WHEN o usuário confirma tela inteira THEN o Printou SHALL mostrar o cursor apenas na posição da foto inicial do monitor que o continha.
   - Ponteiro inicia em A e confirma A → posição inicial em A; inicia em A e confirma B → zero cursores em B.
6. WHILE “Mostrar o cursor nas capturas” está desligado, WHEN o usuário confirma tela inteira THEN o Printou SHALL entregar zero cursores na imagem.
7. WHEN o usuário recorta uma área ou um painel com a opção de cursor ligada THEN o Printou SHALL entregar o recorte sem o cursor do sistema.
8. WHILE o congelamento está desligado, WHEN o conteúdo muda de A para B antes de confirmar Área ou Tela inteira THEN o Printou SHALL entregar B, inclusive quando o usuário usa ↩ para tela inteira em Área.

### S3: Janela seleciona o alvo da frente (P1)

O usuário pode destacar Ajustes e painéis flutuantes sem capturar por engano a janela de trás.

**Acceptance Criteria**

1. WHEN o usuário inicia “Capturar janela” ou pressiona Espaço antes de arrastar em Área e aponta para Ajustes THEN o Printou SHALL destacar o retângulo de “Ajustes do Printou”.
2. WHEN o usuário confirma uma janela normal do Printou ou de outro app parcialmente coberta pelo clique na parte exposta THEN o Printou SHALL entregar a janela isolada completa segundo a configuração de sombra, fundo e margem existente.
3. WHEN o usuário mantém ⇧ ao clicar numa janela normal THEN o Printou SHALL omitir o fundo composto como na captura isolada atual.
4. WHEN o usuário aponta para o histórico da Prancheta sobre outra janela na cena congelada THEN o Printou SHALL destacar o painel da frente, mesmo sem título e em nível `.statusBar`.
5. WHILE o congelamento está ligado, WHEN o usuário clica no painel transitório que fechou THEN o Printou SHALL entregar o retângulo visível da foto inicial, incluindo os pixels de fundo aparentes nos cantos, sem recompor transparência ou adicionar outra sombra.
6. WHEN o painel selecionado ultrapassa o monitor do clique THEN o Printou SHALL limitar o recorte congelado à interseção com esse monitor, na escala dele.
   - Monitor com origem Quartz (−1440, 0), escala 2×; painel (−100, 20, 180, 60) pt → recorte local (1340, 20, 100, 60) pt, 200 × 120 px antes de reduzir para 1×.
7. WHEN o usuário aponta para a mesa vazia sem janela elegível THEN o Printou SHALL mostrar zero destaques de janela.
8. IF o alvo não está mais disponível e não há recorte congelado aplicável THEN o Printou SHALL exibir “A janela não está mais disponível.” sem entregar outra janela.

### S4: Os outros caminhos usam a imagem certa (P1)

As ações derivadas recebem a mesma área; as ações temporizadas ou contínuas respeitam seu próprio momento.

**Acceptance Criteria**

1. WHEN o usuário aciona as variantes de Área para copiar, salvar, anotar ou fixar e recorta o painel congelado THEN o Printou SHALL enviar o painel ao destino solicitado em cada variante.
2. WHEN o usuário seleciona a área congelada em “Tudo em um” e escolhe Capturar, Copiar, Salvar, Anotar ou Fixar THEN o Printou SHALL entregar o recorte anterior à abertura da barra na saída escolhida.
3. WHEN o usuário seleciona o texto de teste “PRANCHETA 742” no painel congelado para OCR direto, com ou sem quebras, ou Texto em Tudo em um THEN o Printou SHALL copiar “PRANCHETA 742” para a área de transferência.
4. WHEN o usuário aciona “Capturar área anterior” após abrir Ajustes sobre o último retângulo válido THEN o Printou SHALL entregar os pixels atuais de Ajustes nesse retângulo do monitor lembrado.
5. WHEN o usuário inicia o timer de 5 segundos e abre a Prancheta durante a contagem, mantendo-a capturável até o fim THEN o Printou SHALL entregar a cena do fim da contagem com o painel e sem o contador.
6. WHEN o usuário inicia “Captura com rolagem” diretamente ou via Tudo em um e rola uma lista de Ajustes com dois marcadores sucessivos THEN o Printou SHALL entregar a imagem costurada com os dois marcadores em ordem.
7. WHEN o usuário conclui a rolagem THEN o Printou SHALL entregar zero elementos de borda, escurecimento, prévia ou controles da própria rolagem na imagem costurada.
8. WHEN o usuário cancela o seletor com Esc THEN o Printou SHALL encerrar a sessão sem entregar imagem, alterar o clipboard ou adicionar entrada ao histórico.
9. IF falta permissão e o usuário não a concede THEN o Printou SHALL exibir “O Printou precisa de permissão para gravar a tela” antes de qualquer seleção.
10. WHEN o usuário inicia outra captura após cancelar ou concluir a primeira THEN o Printou SHALL usar a cena da nova ação sem reutilizar quadros da anterior.

**Verification**

- Na implementação, executar `swift build` e `.build/debug/Printou --selftest <diretório-temporário>`. Cobrir decisões de filtro, ordem, foto inicial versus atual e coordenadas com IDs e imagens sintéticas distinguíveis.
- Em sessão gráfica macOS 26 com permissão, reproduzir com Ajustes e a Prancheta real usando conteúdo de teste. Comparar seleção e resultado separadamente para os três atalhos, menu e timer; exercitar congelamento ligado/desligado e cursor entre monitores. Registrar a opção da Prancheta em Configurações → Privacidade → “Mostrar durante o compartilhamento de tela”. Distinguir o painel já ausente da primeira foto permitida pelo sistema daquele perdido depois da seleção. Um autoteste sem interface não comprova esses casos.

## Out of scope

| Excluded | Why |
| --- | --- |
| Alterar a Prancheta ou contornar restrições do macOS | A entrada do Printou é a imagem disponibilizada pelo sistema. |
| Restaurar o painel real depois do print ou recuperar conteúdo fechado antes da ação | O congelamento preserva uma imagem. Se o clique no menu já fechou a Prancheta, usar o atalho ou abri-la durante o timer. |
| Congelar durante a costura de rolagem ou manter painéis fechados no modo ao vivo | Ambos precisam ler a tela atual. |
| Vídeo e GIF | Escopo confirmado: todos os prints. A gravação mantém filtros próprios, inclusive câmera, teclas e cliques. |

## Assumptions

| Assumption | Chosen default | Rationale | Confirmed? |
| --- | --- | --- | --- |
| Reprodução | Área, Tela inteira, Janela, menu e “todas as outras tambén.”; some na seleção ou só no resultado | Relato de Lucas | y |
| Instante | Respeitar “Congelar a tela ao capturar”; desligado mantém ao vivo | Lucas escolheu “Respeitar congelamento” | y |
| Conteúdo próprio | Tudo que já estava visível, até miniaturas e avisos; excluir os controles da captura atual | Lucas escolheu “Tudo que já estava visível” | y |
| Painel fechado | Recorte visível, inclusive o fundo que aparece nos cantos; janelas normais mantêm captura isolada | Lucas escolheu “Recorte visível” | y |
| Menu | Começar ao escolher a ação; não guardar foto ao abrir o menu | Lucas escolheu “Ao escolher a ação” | y |
| Modalidades | Todos os prints, incluindo OCR, timer, área anterior, variantes, Tudo em um e rolagem | Lucas escolheu “Todos os prints” | y |
| Cursor | Em tela inteira congelada, posição inicial apenas no monitor em que estava | Lucas escolheu “Posição inicial” | y |
| Condição para reproduzir | Painel aberto, animação de entrada concluída e pixels disponíveis na foto do sistema | A preferência de privacidade da Prancheta pode afetar a disponibilidade; não foi medida nesta sessão | n |

**Open questions:** none - all resolved or logged above.

## Sources

- Lucas, 16/12/2026: “várias telas estão ficando de fora, um exemplo é a tela de configurações do próprio Printou. Outro exemplo é que quando o Pracnheta está aberto e eu vendo o clipboard ele oculta se eu quero tirar print..”
- `Sources/Printou/Capture/ScreenCapture.swift:44–49,94–105` — o filtro de monitor exclui o processo salvo exceções; o de seleção exige camada zero e outro PID.
- `Sources/Printou/Capture/CaptureCoordinator.swift:96–239` e `SelectionOverlay.swift:75–122,145–152` — a área congelada já recorta a primeira foto; Tela inteira refaz a foto após 80 ms; Janela consulta o ID após a seleção. O seletor ativa o Printou e pede foco.
- `Sources/Printou/Settings/SettingsWindow.swift:504–519`, `Core/Settings.swift:449–451` — congelamento ligado e cursor desligado por padrão. `App/AppDelegate.swift:116–123,205–214` — atalhos e menu compartilham ações.
- `Sources/Printou/Capture/CaptureExtras.swift`, `ScrollingCapture.swift`, `AreaChrome.swift`, `Sources/Printou/Recording/ScreenRecorder.swift` — capa da mesa, barra, leituras contínuas, timer e gravação.
- `Prancheta/Shelf/PanelController.swift` no projeto local Prancheta — painel `.statusBar`, `windowDidResignKey` chama `hide()` e o app define `sharingType` ao abrir.
