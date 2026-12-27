# Captura de janelas visíveis — checks

Build: `swift build`
Run unit: `.build/debug/Printou --selftest .build/printou-selftest`
Plan: `.specs/features/captura-janelas-visiveis/plan.md`

26 checks in 4 slices · 0 one-way doors · 0 open

## Checks

### S1 - Cena

**C1** - Ajustes aparece na seleção e no recorte da foto inicial (S1 AC 1–2).
Proof: walk - abrir Ajustes, usar ⌃⇧4, conferir a janela durante o arraste e na imagem entregue.
Proof: run unit | PASS cena: pixels do recorte inicial

**C2** - O filtro da foto inclui janelas próprias preexistentes e exclui só controles da operação (S1 AC 3–4, 9).
Proof: run unit | PASS cena: apenas controles excluídos
Proof: walk - capturar editor, histórico, boas-vindas, pin, miniatura e aviso em tela inteira e conferir ausência de destaque, lupa, instruções e barra.

**C3** - ⇧⌘I insere a região sem o editor solicitante (S1 AC 5).
Proof: walk - iniciar no editor, selecionar região sob ele e conferir a inserção.

**C4** - Menu só fotografa ao escolher ação e não aparece na imagem (S1 AC 6–7).
Proof: walk - abrir e fechar o menu sem ação, observar zero fotos no depurador e repetir escolhendo Área, conferindo a imagem.

**C5** - Mesa oculta preserva a cobertura (S1 AC 8).
Proof: walk - ocultar os ícones e capturar uma região com ícones antes visíveis.

### S2 - Instante

**C6** - O histórico capturável da Prancheta permanece visível no seletor e no recorte (S2 AC 1–2).
Proof: walk - abrir o painel com conteúdo de teste para cada atalho ⌃⇧3, 4 e 5, observar o seletor congelado e recortar no modo Área.

**C7** - Tela congelada entrega a primeira foto, sem releitura, por clique e Enter (S2 AC 3–4).
Proof: run unit | PASS cena: tela congelada sem releitura
Proof: walk - confirmar o painel por clique e Enter em Tela inteira e Enter em Área.

**C8** - Cursor inicial somente no monitor de origem em tela inteira congelada quando habilitado (S2 AC 5–7).
Proof: run unit | PASS cena: cursor na origem
Proof: walk - mover de A para B e confirmar cada monitor com e sem cursor; conferir recortes sem cursor.

**C9** - Ao vivo entrega a cena B após mudança de A para B (S2 AC 8).
Proof: run unit | PASS cena: leitura ao vivo
Proof: walk - mudar o conteúdo durante o seletor ao vivo e conferir Área, Tela inteira e Enter em Área.

### S3 - Alvos

**C10** - Ajustes é alvo tanto em Janela como via Espaço (S3 AC 1).
Proof: run unit | PASS alvo: janela própria
Proof: walk - apontar para Ajustes por ⌃⇧5 e ⌃⇧4 seguido de Espaço.

**C11** - Janela normal continua isolada, com composição opcional (S3 AC 2–3).
Proof: walk - clicar em Ajustes e outra janela parcialmente cobertas com e sem Shift, conferir sombra, margem e fundo.

**C12** - Painel sem título à frente vence a janela de trás e conserva pixels da cena congelada (S3 AC 4–5).
Proof: run unit | PASS alvo: painel da frente
Proof: walk - destacar o histórico da Prancheta sobre Ajustes e clicar depois de perder o foco, conferir os cantos.

**C13** - Painel no monitor esquerdo recorta 200 × 120 pixels na escala 2× (S3 AC 6).
Proof: run unit | PASS alvo: interseção 200x120

**C14** - Mesa, Dock, barra e alvos indisponíveis não recebem destaque (S3 AC 7).
Proof: run unit | PASS alvo: sem destaque

**C15** - Alvo perdido sem recorte aplicável retorna “A janela não está mais disponível.” (S3 AC 8).
Proof: walk - fechar o alvo normal após abrir o seletor, clicar no retângulo anterior e verificar aviso sem imagem substituta.

### S4 - Destinos

**C16** - As quatro variantes de área entregam o painel ao destino escolhido (S4 AC 1).
Proof: walk - recortar pelos atalhos de copiar, salvar, anotar e fixar e verificar cada saída.

**C17** - As cinco saídas de imagem de Tudo em um recebem a área anterior à barra (S4 AC 2).
Proof: walk - repetir ⌃⇧2 e escolher Capturar, Copiar, Salvar, Anotar e Fixar.

**C18** - OCR devolve PRANCHETA 742 nos quatro caminhos (S4 AC 3).
Proof: walk - selecionar o marcador no painel com OCR padrão, com e sem quebras e Texto da barra, ler o texto copiado.

**C19** - Área anterior entrega os pixels novos de Ajustes (S4 AC 4).
Proof: walk - posicionar Ajustes sobre a região anterior e usar ⌃⇧6.

**C20** - Timer de 5 s inclui o painel aberto durante a espera, sem contador (S4 AC 5).
Proof: walk - iniciar o timer, abrir a Prancheta e conferir a imagem.

**C21** - Rolagem direta e pela barra preserva dois marcadores em ordem, sem os quatro controles (S4 AC 6–7).
Proof: run unit | PASS cena: apenas controles excluídos
Proof: walk - rolar Ajustes por ambas as entradas e comparar a costura com os dois marcadores, sem prévia, borda, barra ou escurecimento.

**C22** - Esc mantém histórico e clipboard e a nova ação usa outra cena (S4 AC 8, 10).
Proof: walk - cancelar, conferir histórico e clipboard, mudar o conteúdo e capturar novamente.

**C23** - Sem permissão o alerta “O Printou precisa de permissão para gravar a tela” antecede o seletor (S4 AC 9).
Proof: walk - iniciar sem permissão em perfil de teste e verificar o alerta.

**C24** - Editor titulado em nível flutuante mantém captura isolada e ⇧ ignora o preset automático (S3 AC 2–3).
Proof: run unit | PASS alvo: editor flutuante isolado
Proof: run unit | PASS cena: Shift ignora preset

**C25** - O recorte possui armazenamento próprio e preserva RGBA (S1 AC 2, S4 AC 10).
Proof: run unit | PASS cena: recorte independente

**C26** - A quinta falha consecutiva interrompe a leitura; sucesso reinicia o limite (S4 AC 6–7).
Proof: run unit | PASS rolagem: limite de falhas

## Coverage

| Set (size) | Member -> proof | Unproven |
| --- | --- | --- |
| Janelas (7) | Ajustes C1 · editor C2 · histórico C2 · boas-vindas C2 · pin C2 · miniatura C2 · aviso C2 | - |
| Entrada (5) | Área C1 · Janela C10 · Tela inteira C7 · menu C4 · editor C3 | - |
| Cena (5) | congelada C7 · ao vivo C9 · cursor A C8 · cursor B C8 · sem cursor C8 | - |
| Alvos (5) | normal C11 · painel C12 · parcial C13 · ausente C14 · perdido C15 | - |
| Saídas (5) | capturar C17 · copiar C16 C17 · salvar C16 C17 · anotar C16 C17 · fixar C16 C17 | - |
| OCR (4) | padrão C18 · com quebras C18 · sem quebras C18 · barra C18 | - |
| Outros (4) | anterior C19 · timer C20 · rolagem direta C21 · rolagem pela barra C21 | - |
| Dados existentes (4) | Settings C5 C8 · LastArea C19 · CaptureItem C16 · History C22 | - |

## Swept

- validation: C13 C14
- failure modes: C15 C23
- idempotency: n/a - duas ações intencionais são duas capturas
- authorization: C23
- concurrency: existing - CaptureCoordinator.busy serializa a seleção
- data lifecycle: C22
- dependency failure: C15
- state transitions: C6 C7 C9 C22
- observability: existing - HUD.error mostra a falha

## Handoff

- **Settled mid-build:** none
- **Dispatched:** Verifier `34cd43d` returned
- **Boundary:** base `1b8ad62`, implementação `34cd43d`, correções da revisão `8eef607`; 13 verificações sintéticas passam com `--capture-only`. Autoteste completo bloqueado por MTLCompilerService no editor. Visitas pendentes em sessão gráfica (0 monitores, sem permissão de captura).
- **Abandoned:** none
- **Visitas pendentes:** todos os itens `walk`. O validador detectou incorretamente a linha vazia de visitas na primeira execução.

## Roteamento

| Lote | Slices | Builder | Nível | Por quê |
| --- | --- | --- | --- | --- |
| 1 | S1–S4 | OpenCode local | medio | Um único fluxo AppKit e ScreenCaptureKit; verificações no host Swift e revisão independente. |

## Retomada em sessão gráfica

1. Sair da versão anterior do Printou para evitar disputa de atalhos. Abrir `build/captura-janelas/Printou.app` e conferir a permissão de captura. Conferir “Congelar a tela ao capturar” ligado.
2. Abrir Ajustes do Printou; conferir seleção e resultado com ⌃⇧4, ⌃⇧5 e ⌃⇧3. Testar também Espaço e ↩ a partir de Área.
3. Usar conteúdo de teste identificável na Prancheta, por exemplo `PRANCHETA 742`. Registrar a preferência “Mostrar durante o compartilhamento de tela”. Reabrir o histórico antes de cada atalho e esperar a animação terminar. Conferir o painel primeiro no seletor, depois na imagem. Se faltar na foto inicial, verificar se o macOS forneceu os pixels antes de avaliar o recorte.
4. Testar pelo menu com Ajustes aberto; para a Prancheta, iniciar o timer de 5 s e reabrir o histórico durante a contagem. Completar as visitas C1–C23 acima, registrando apenas as efetivamente realizadas. Em C22, repetir a nova captura após concluir a anterior, além de cancelar.
5. Rodar `swift build` e `.build/debug/Printou --selftest .build/printou-selftest`. Para diagnosticar isoladamente as decisões de captura, acrescentar `--capture-only` depois do diretório de saída.
