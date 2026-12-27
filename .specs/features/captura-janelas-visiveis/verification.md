# Captura de janelas visíveis verification

**Verdict**: FAIL
**Proofs**: `proofs.md` at 34cd43d
**Verifier**: independent sub-agent (author != verifier)

Revisei `1b8ad62..34cd43d`. O build passou. O autoteste completo abortou e os 21 walks não foram realizados. Dos 23 checks, 13 dependem só de walk, 8 combinam walk e teste sintético e 2 são só sintéticos. `no` indica que a prova não sustenta o critério inteiro, não que a falha gráfica foi observada. Não há captura de referência vinculante no plano.

## Checks

| Check | Test | Holds |
| --- | --- | --- |
| C1 | `SelfTest.swift:92–95` `cena: pixels do recorte inicial` + walk Ajustes em Área | no - verifica tamanho, assinatura em cinza e zero releituras de uma área branca; não comprova igualdade RGBA nem Ajustes na seleção e na entrega. Walk pendente. |
| C2 | `SelfTest.swift:40–45` `cena: apenas controles excluídos` + walk das seis janelas e controles | no - testa subconjuntos de IDs em `exclusions`, função que a foto comum nem chama. Não observa o filtro do monitor nem os pixels. Walk pendente. |
| C3 | Walk ⇧⌘I no editor | no - pendente; `EditorWindow.swift:259–266` ordena a saída e a reinserção, sem evidência dos pixels inseridos. |
| C4 | Walk menu sem ação e depois Área com depurador | no - pendente; `AppDelegate.swift:209–212` adia a ação, mas faltam a contagem de leituras e a foto após a saída do menu. |
| C5 | Walk de cobertura dos ícones da mesa | no - pendente; falta comparar a região com e sem cobertura. |
| C6 | Walk Prancheta com ⌃⇧3, ⌃⇧4 e ⌃⇧5 | no - pendente; não há observação da primeira foto permitida, do seletor após perda do foco ou do recorte entregue. |
| C7 | `SelfTest.swift:90–91` `cena: tela congelada sem releitura` + walk clique e ↩ | no - comprova identidade e zero chamadas a `live` no helper; não exercita os três gestos, o monitor escolhido nem as leituras do coordenador. Walk pendente. |
| C8 | `SelfTest.swift:76–77,92–100` `cena: cursor na origem` + walk entre monitores | no - confere uma marca de 2 × 2 e a identidade em B. Não descarta cursor duplicado em A; a marca fica fora do recorte testado. Faltam cursor desligado e recortes de área/painel com cursor dentro. Walk pendente. |
| C9 | `SelfTest.swift:83–88,101–103` `cena: leitura ao vivo` + walk A → B | no - confirma duas chamadas e o retorno da mesma imagem inteira nas duas. Não verifica `sourceRect`, remoção do seletor nem ↩ em Área. Walk pendente. |
| C10 | `SelfTest.swift:49–57` `alvo: janela própria` + walk Janela e Espaço | no - encontra um ID próprio de camada zero, sem testar os dois modos nem o retângulo destacado. Walk pendente. |
| C11 | Walk de janela parcialmente coberta com e sem ⇧ | no - pendente; há contraexemplo de janela normal flutuante e uma segunda leitura de ⇧ após o clique. |
| C12 | `SelfTest.swift:54–59` `alvo: painel da frente` + walk Prancheta sobre Ajustes | no - o teste escolhe o primeiro alvo por conta própria e confere ID, tipo e título. Não confirma a janela fechada nem compara os cantos da foto inicial. Walk pendente. |
| C13 | `SelfTest.swift:60–62` `alvo: interseção 200x120` | no - confere o retângulo local e multiplica por 2 no teste. Passaria se a entrega usasse o monitor errado, outra escala ou uma imagem sem recorte. |
| C14 | `SelfTest.swift:63–66` `alvo: sem destaque` | yes - na camada de elegibilidade, exige lista vazia para camada negativa, Dock, nível de menu e ID não compartilhável. `SelectionOverlay.swift:145–151` seleciona o primeiro da lista ou nenhum. |
| C15 | Walk de fechar o alvo normal e clicar no retângulo anterior | no - pendente; o erro existe para ID ausente em `ScreenCapture.swift:116–117`, mas faltam observar a mensagem exata e a ausência de imagem substituta. |
| C16 | Walk de Área → Copiar, Salvar, Anotar e Fixar | no - quatro destinos pendentes. É preciso configurar os atalhos das variantes no perfil de teste (`Settings.swift:267–280`). |
| C17 | Walk de Tudo em um → Capturar, Copiar, Salvar, Anotar e Fixar | no - cinco destinos pendentes; falta comparar com o recorte anterior à barra. |
| C18 | Walk de OCR padrão, com/sem quebras e Texto da barra | no - quatro leituras de clipboard pendentes; não há prova de `PRANCHETA 742` nesses caminhos. |
| C19 | Walk ⌃⇧6 após posicionar Ajustes na última área | no - pendente; faltam pixels atuais, monitor e região lembrados. |
| C20 | Walk de timer de 5 s com abertura da Prancheta durante a espera | no - pendente; falta observar o painel e a ausência do contador na entrega. |
| C21 | `SelfTest.swift:40–45` `cena: apenas controles excluídos` + walk de rolagem direta e pela barra | no - reutiliza C2. Não passa pela sessão, pelas duas entradas ou pela costura com marcadores. As faixas escuras dependem da geometria, não dos três IDs. Walk pendente. |
| C22 | Walk Esc → conferir histórico e clipboard → nova captura | no - pendente; o roteiro também omite a nova ação após uma captura concluída, exigida em S4 AC10. |
| C23 | Walk de recusa de permissão em perfil de teste | no - pendente; a mensagem consta em `Core/UI.swift:98–113`, sem observação da ordem em relação ao seletor. |
| C24 | Autor após revisão, `8eef607`: `alvo: editor flutuante isolado` e `cena: Shift ignora preset` | yes - com mesma camada elevada, a janela titulada permanece isolada. O preset só aumenta as dimensões sem ⇧. O gesto real segue em C11. |
| C25 | Autor após revisão, `8eef607`: `cena: recorte independente` e `cena: pixels do recorte inicial` | yes - compara o provedor, o passo das linhas, o espaço de cor e os bytes RGBA. Não mede o consumo total do processo. |
| C26 | Autor após revisão, `8eef607`: `rolagem: limite de falhas` | yes - quatro falhas, um sucesso e cinco falhas só atingem o limite na última leitura. A interface real segue em C21. |

## Findings

| Finding | Evidence | Fix | Closed |
| --- | --- | --- | --- |
| Os 21 `pass (Walked)` são falsos positivos de verificação. | `proofs.md:10–40` marca C1–C12 e C15–C23. `check_proofs.py:64,212–213` testa apenas a presença global de `**Walked:**`, sem exigir conteúdo ou evidência por check. | Retirar a marca de conclusão enquanto houver walks pendentes. Executar e documentar cada caso em macOS 26, com perfil sem permissão para C23. Registrar a opção de privacidade da Prancheta, a disponibilidade na primeira foto e observações separadas de seleção e entrega. Incluir em C22 nova captura após concluir e após cancelar. | |
| A execução obrigatória de `--selftest` falhou. | `proofs.md:41–46,58–63`: saída `-6`, asserção do Metal por indisponibilidade de `MTLCompilerService` durante o editor. Os marcadores anteriores não comprovam o fim da suíte. Não há evidência de que a alteração causou o aborto. | Reexecutar a suíte completa em ambiente com o serviço disponível e regenerar `proofs.md` no commit corrigido. | |
| C11: a janela normal do editor perde captura isolada quando “Sempre na frente” está ligado. | `EditorWindow.swift:71–77,119` cria `NSWindow` titulada e muda seu nível para `.floating`. `ScreenCapture.swift:156` trata toda camada positiva como painel. No exemplo independente, nível 3 retornou `isPanel=true`. Com congelamento, `CaptureCoordinator.swift:205–210` entrega o recorte da cena, com o que cobria o editor, e ignora composição e ⇧. | Distinguir janelas normais de painéis transitórios sem usar só a camada; para janelas próprias, confrontar o ID com a janela AppKit. Testar editor flutuante parcialmente coberto, com e sem ⇧, e painel sem título em primeiro plano. | 8eef607 C24 |
| O recorte congelado mantém a foto inteira em memória após a entrega. | `ScreenCapture.swift:100–104` devolve a subimagem que retém a original (`CGImage.h:165–169`). Sem pós-processamento, `Output.swift:223–245` devolve a mesma imagem e `CaptureCoordinator.swift:239–247` a guarda em `lastItem`. No teste de 10 × 5, o provedor ainda continha um marcador externo. Viola a liberação prevista em `plan.md:23,45`; não constatei pixels externos em arquivo ou clipboard. | Materializar o recorte em armazenamento independente, preservando formato, cores e alfa. Verificar a liberação do provedor original com o resultado ainda vivo e comparar os pixels selecionados. | 8eef607 C25 |
| C11: soltar ⇧ depois do clique pode reaplicar um fundo automático. | `SelectionOverlay.swift:250` fixa ⇧ no clique; `CaptureCoordinator.swift:212–217,239` respeita a opção em `WindowBackdrop`, mas após duas esperas `Output.swift:225–230` consulta de novo o teclado. Com preset automático ativo, ⇧ já solto e redução para 1× desligada, o preset é aplicado. | Propagar a opção do clique até o pós-processamento de janela. Testar com preset ativo e soltura de ⇧ antes da entrega. | 8eef607 C24 |
| C21: uma falha persistente de leitura após obter o inventário mantém a rolagem automática em repetição indefinida. | `ScrollingCapture.swift:85–98,191–201` limita apenas a obtenção do inventário. Uma falha de `snapshot` vira `nil`; o laço aguarda 200 ms e continua sem avançar os limites nem informar a falha. | Separar espera por uma leitura em andamento de erro de captura. Limitar erros consecutivos, encerrar a sessão e informar o erro; testar falha persistente após inventário válido e recuperação de falha transitória. | 8eef607 C26 |
| C1, C8, C12 e C13: as provas de pixels não detectam alterações de cor, cursor extra ou erro no recorte final do painel. | `SelfTest.swift:58–62,92–100,146–151` usa geometria isolada ou assinatura em cinza (`ScrollStitcher.swift:86–108`). O comparador retornou `0.0` para preto opaco versus transparente. A marca do cursor em x=10 fica fora da área x=[2,8). | Comparar RGBA completo com padrão assimétrico e cursor contrastante dentro da seleção. Exercitar a entrega do painel com foto distinta por monitor, testar cantos, escala, dimensão 200 × 120 e ausência de releitura. | 8eef607 C1, C8, C13, C25 |
| C2, C7, C9, C10 e C21: os testes não alcançam decisões de produção essenciais. | `SelfTest.swift:40–45,55–59,83–103` não observa o filtro de `ScreenCapture.swift:70–84`, o roteamento dos gestos, a área passada à leitura ao vivo nem a sessão de rolagem. O teste de IDs continua verde mesmo se `snapshot` ignorar `excluding`. | Verificar no ponto de uso os IDs enviados ao filtro, monitor, retângulo, número de leituras e alvo por gesto. Na rolagem, testar inventário incompleto seguido de completo e as duas entradas com marcadores ordenados, prévia sobre a área e ausência dos quatro controles. | |

## Retorno do autor em `8eef607`

O parecer acima é sobre `34cd43d`. Resultados de `8eef607` em `proofs.md`; as verificações acrescentadas após o parecer são do autor.

| Achado | Resposta |
| --- | --- |
| 1 | Removida a linha vazia que gerava falsos positivos. Os 21 walks estão pendentes, com roteiro em `checks.md`. |
| 2 | Pendente: a nova execução completa abortou em `MTLCompilerService` no editor. |
| 3 | `8eef607` C24: a janela titulada do editor continua isolada quando flutuante. |
| 4 | `8eef607` C25: imagem materializada em bitmap próprio, com cor e alfa preservados. |
| 5 | `8eef607` C24: ⇧ do clique segue até o pós-processamento, inclusive com preset. |
| 6 | `8eef607` C26: contador único para falhas de inventário e leitura. O quinto erro consecutivo encerra a sessão e informa a falha. |
| 7 | `8eef607` C1, C8, C13, C25: comparação de RGBA, cursor dentro do recorte, painel recortado em 200 × 120 com canto transparente. |
| 8 | `8eef607` C2, C9, C12, C21: o filtro e o destaque usam as mesmas funções testadas; a prova observa o retângulo recebido na releitura. Gestos, conteúdo do sistema e costura real seguem dependentes da sessão gráfica. |

## Exemplos independentes e limites

Executei via `swift -` trechos das funções de `34cd43d` extraídos com `git show`, usando apenas imagens e metadados sintéticos. Não abri aplicativos nem reexecutei as provas do autor.

- Monitor `(70, −100, 120, 100)` e painel `(160, −120, 80, 70)`: `visibleRect` produziu `(90, 0, 30, 50)` e `selectionImage` entregou **60 × 100 px** a 2×. Com o cursor na divisa x=190, a imagem da esquerda manteve a identidade e a da direita mudou.
- Editor `.floating`, retenção e comparação de alfa: reproduções descritas acima. Na imagem 40 × 20, o recorte `(2, 4, 10, 5)` manteve 160 bytes por linha e 680 bytes no provedor, incluindo o marcador em `(24, 4)` no deslocamento 88. A observação é sobre memória, não sobre a codificação do arquivo.
- A leitura inicial de `checks.md` incluiu por engano a seção Handoff. O parecer usa os critérios, as provas, a indicação de walks não realizados, o código e os exemplos independentes. Não houve validação gráfica, de permissões reais nem de conteúdo disponibilizado pelo ScreenCaptureKit.
