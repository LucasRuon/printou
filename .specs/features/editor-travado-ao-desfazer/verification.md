# Editor travado ao desfazer verification

**Verdict**: FAIL
**Proofs**: `proofs.md` at eb0e331
**Verifier**: independent sub-agent (author != verifier)

## Checks

| Check | Test | Holds |
| --- | --- | --- |
| C1 | `SelfTest.swift` `alterado: compara com a abertura` | yes |
| C2 | `SelfTest.swift` `alterado: compara com a última gravação` | yes |
| C3 | `SelfTest.swift` `alterado: fundo, corte e tamanho` | yes - aplicar 100 × 80 numa imagem de 100 × 80 volta a `nil` |
| C4 | `SelfTest.swift` `alterado: tela que cresceu` | yes - agora também só com a imagem base diferente |
| C5 | `SelfTest.swift` `alterado: o que não conta` | yes - só a cor muda, e ignorar a cor derruba o teste |
| C6 | `SelfTestUI.swift` `ui: fecha direto pelo X e por ⌘W` | yes |
| C7 | `SelfTestUI.swift` `ui: desenha depois de desfazer tudo` | yes |
| C8 | `captures/editor-travado.running.png`, `SelfTestUI.swift` `ui: foto do editor` | yes - só o gancho: 1020 × 668 pt em Retina, Destaque, 1 desenho, ⌘Z, exige Desfazer apagado e Refazer aceso; a aparência é do agente de telas |
| C9 | `SelfTestUI.swift` `ui: texto em digitação ao fechar` | yes |
| C10 | `SelfTestUI.swift` `ui: as quatro gravações` | yes |
| C11 | `SelfTestUI.swift` `ui: pergunta presa à janela` | yes |
| C12 | `SelfTestUI.swift` `ui: pergunta Salvar` | yes |
| C13 | `SelfTestUI.swift` `ui: pergunta Salvar com falha` | yes |
| C14 | `SelfTestUI.swift` `ui: pergunta Cancelar e Esc` | yes |
| C15 | `SelfTestUI.swift` `ui: pergunta Descartar` | yes |
| C16 | `SelfTestUI.swift` `ui: outro editor continua livre` | yes |
| C17 | `SelfTestUI.swift` `ui: pergunta depois de trocar de app` | yes |
| C18 | `SelfTestUI.swift` `ui: área com diálogo aberto` | yes |
| C19 | `SelfTestUI.swift` `ui: Esc com diálogo aberto` | yes |
| C20 | `SelfTestUI.swift` `ui: janela e tela inteira com diálogo aberto` | yes - só com o diálogo do histórico |
| C21 | `SelfTestUI.swift` `ui: Tudo em um com diálogo aberto` | yes - só com o diálogo do histórico |
| C22 | `SelfTestUI.swift` `ui: rolagem com diálogo aberto` | yes - só com o diálogo do histórico |
| C23 | `SelfTestUI.swift` `ui: gravação com diálogo aberto` | yes - só com o diálogo do histórico |
| C24 | `SelfTestUI.swift` `ui: diálogo responde depois do print` | yes - só com o diálogo do preset |
| C25 | `SelfTestUI.swift` `ui: área com a pergunta de salvar aberta` | yes |
| C26 | `SelfTestUI.swift` `ui: atalho global com diálogo aberto` | yes |
| C27 | `SelfTestUI.swift` `log: clique no editor` | yes - exige `seletor=sim` com o seletor aberto e usa o app criado em `main.swift` |
| C28 | `SelfTestUI.swift` `log: clique com diálogo aberto` | yes |
| C29 | `SelfTestUI.swift` `log: resultado do fechamento` | yes |
| C30 | `SelfTestUI.swift` `log: sem dados pessoais` | yes |
| C31 | `/usr/bin/log show --last 1h ... \| grep -q "resultado=perguntou"` | yes - aceita linha de qualquer execução da última hora |
| C32 | `SelfTestUI.swift` `ui: diálogo do app não segura o atalho` | no - o atalho é provado; o menu do teste não é o do app e não passa por `AppDelegate.action(_:symbol:)` |
| C33 | `SelfTest.swift` `alterado: cada campo do objeto` | yes - ignorar qualquer um dos 10 campos derruba o teste |

## Findings

| Finding | Evidence | Fix | Closed |
| --- | --- | --- | --- |
| 1. Produto, média: redimensionar e aplicar de novo o tamanho original deixa o editor "alterado", e o X pergunta sem nada a salvar (S1 AC 3) | `EditorWindow.swift:592` grava `outputSize` igual ao natural em vez de `nil`. Exemplo descartável no HEAD: `outputSize = naturalSize` em 100 × 80 → `isDirty` verdadeiro, saída nas mesmas 100 × 80 | tratar tamanho igual ao natural como `nil` e afirmar isso no teste de C3 | `bfd68f7` - C3 |
| 2. Teste frouxo, alta: nada prova que mover, editar texto, mudar espessura, número ou imagem de um objeto conta como alteração. Uma regressão aqui fecha o editor e perde trabalho sem perguntar. O produto está certo hoje | `Annotation.hasSameContent`: ignorar posição/pontos, texto/fonte, espessura, número ou imagem, um de cada vez, deixou o `--selftest` verde; nenhum teste `ui` move ou reedita objeto | depois de `markSaved`, alterar um campo por vez e afirmar `isDirty` | `bfd68f7` - C33 |
| 3. Teste frouxo, média: C5 não prova que a cor do objeto selecionado conta | ignorar `color` na comparação passa: `lineWidth` já tinha virado 10 e `applyStyleToSelection` muda a espessura junto | igualar a espessura do objeto antes, para só a cor mudar | `bfd68f7` - C5 |
| 4. Teste frouxo, baixa: o campo `seletor` do log só é conferido como `nao` (C27, S4 AC 1) | `seletor` fixo em `nao` passa em `log: clique no editor` | postar um clique no editor com o seletor aberto e exigir `seletor=sim` | `bf098fd` - C27 |
| 5. Produto, baixa, fora dos três diálogos citados e anterior ao diff: com "Abrir imagem…" aberta pelo atalho ou pela barra de menus, o atalho de captura não faz nada até o diálogo fechar. Por leitura, "Nome da captura" e "Há uma gravação interrompida" têm o mesmo problema | `HotKeyCenter.swift:25` e `AppDelegate.swift:256` chamam o handler dentro da fila principal, que para durante o `runModal`. Exemplo descartável: 2 s com o painel aberto, o bloco que o atalho usa não rodou; rodou ao fechar | abrir esses diálogos fora da fila principal (`RunLoop.main.perform`) ou registrar o limite no plano | `1e7669e` - C32; os dois restantes declarados em Out of scope |
| 6. Produto, baixa: mudar "Contador começa em" num projeto `.printou` e fechar perde a mudança sem perguntar | `ProjectFile.swift:48` grava `counterStart`, `isDirty` não o compara; o teste de C5 fixa isso, mas nem C5 nem o plano o citam | incluir na comparação quando há projeto, ou declarar no plano | `bfd68f7` - teste não fixa mais; declarado em Out of scope |
| 7. Teste frouxo, baixa: nenhum teste passa pela linha do `main.swift` que cria `PrintouApplication`; trocá-la por `NSApplication` desligaria o log de cliques no app real com tudo verde | `SelfTestUI.run` cria o próprio `PrintouApplication` e nunca retorna ao `main.swift` | criar o app num ponto único usado pelos dois caminhos | `bf098fd` - C27 |
| 8. Teste frouxo, baixa: C32 não prova a metade "pelo menu do app". O produto está certo hoje, por leitura | os itens reais, como "Abrir…", passam por um segundo adiamento em `AppDelegate.swift:211`; o teste monta um `ClosureMenuItem` próprio que chama `perform` direto. Voltar só essa linha para `DispatchQueue.main.async` traz de volta o achado 5 pelo menu com o teste verde (por leitura: nenhum teste cria o `AppDelegate`) | chamar `perform` direto em `AppDelegate.swift:211`, já que `ClosureMenuItem` adia 0,12 s fora da fila, ou montar o item do teste pela mesma função do menu real | `06c4881` - C32 |
