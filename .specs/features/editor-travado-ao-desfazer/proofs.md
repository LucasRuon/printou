# editor-travado-ao-desfazer proofs

**HEAD**: eb0e331
**Tree**: clean
**Shell**: /bin/sh
**Result**: 34 pass, 0 fail

| Check | Proof | Result |
| --- | --- | --- |
| C1 | `run unit / PASS alterado: compara com a abertura` | pass |
| C2 | `run unit / PASS alterado: compara com a última gravação` | pass |
| C3 | `run unit / PASS alterado: fundo, corte e tamanho` | pass |
| C4 | `run unit / PASS alterado: tela que cresceu` | pass |
| C5 | `run unit / PASS alterado: o que não conta` | pass |
| C6 | `run ui / PASS ui: fecha direto pelo X e por ⌘W` | pass |
| C7 | `run ui / PASS ui: desenha depois de desfazer tudo` | pass |
| C8 | `browser - abrir a imagem no editor de 1020 × 668 pt na tela Retina, desenhar 1 destaque, desfazer e salvar cap` | pass |
| C9 | `run ui / PASS ui: texto em digitação ao fechar` | pass |
| C10 | `run ui / PASS ui: as quatro gravações` | pass |
| C33 | `run unit / PASS alterado: cada campo do objeto` | pass |
| C11 | `run ui / PASS ui: pergunta presa à janela` | pass |
| C12 | `run ui / PASS ui: pergunta Salvar` | pass |
| C13 | `run ui / PASS ui: pergunta Salvar com falha` | pass |
| C14 | `run ui / PASS ui: pergunta Cancelar e Esc` | pass |
| C15 | `run ui / PASS ui: pergunta Descartar` | pass |
| C16 | `run ui / PASS ui: outro editor continua livre` | pass |
| C17 | `run ui / PASS ui: pergunta depois de trocar de app` | pass |
| C18 | `run ui / PASS ui: área com diálogo aberto` | pass |
| C19 | `run ui / PASS ui: Esc com diálogo aberto` | pass |
| C20 | `run ui / PASS ui: janela e tela inteira com diálogo aberto` | pass |
| C21 | `run ui / PASS ui: Tudo em um com diálogo aberto` | pass |
| C22 | `run ui / PASS ui: rolagem com diálogo aberto` | pass |
| C23 | `run ui / PASS ui: gravação com diálogo aberto` | pass |
| C24 | `run ui / PASS ui: diálogo responde depois do print` | pass |
| C25 | `run ui / PASS ui: área com a pergunta de salvar aberta` | pass |
| C26 | `run ui / PASS ui: atalho global com diálogo aberto` | pass |
| C32 | `run ui / PASS ui: diálogo do app não segura o atalho` | pass |
| C27 | `run ui / PASS log: clique no editor` | pass |
| C28 | `run ui / PASS log: clique com diálogo aberto` | pass |
| C29 | `run ui / PASS log: resultado do fechamento` | pass |
| C30 | `run ui / PASS log: sem dados pessoais` | pass |
| C31 | `/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"' / grep -q "resultado=perguntou"` | pass |
| Build | `swift build` | pass |

## Output

`Run unit` - exit 0

```
PASS  cortes: GIF sem o trecho removido — 15 quadros
PASS  recuperação: manifesto gravado e relido
PASS  recuperação: separa trecho íntegro do truncado — 1 ok, 1 truncado
PASS  recuperação: manifesto removido
PASS  disco: espaço livre lido — 33,97 GB
PASS  studio: zoom automático no clique — 0.40–2.00 2.0×
PASS  studio: câmera segue o cursor — x 0.50–1.00
PASS  studio: exportação com zoom — diferença 7.4
PASS  ajustes: padrão do nome do arquivo — Tela 1969-12-31
PASS  ajustes: opção salva no UserDefaults
PASS  HEIC
PASS  ajustes: reduzir Retina para 1x — 150 px
PASS  ajustes: fundo automático em todas as capturas — 320×220
PASS  minhas cores: hex
RESULTADO: tudo passou
```

`Run ui` - exit 0

```
PASS  ui: área com diálogo aberto
PASS  ui: Esc com diálogo aberto
PASS  ui: janela e tela inteira com diálogo aberto
PASS  ui: Tudo em um com diálogo aberto
PASS  ui: rolagem com diálogo aberto
PASS  ui: gravação com diálogo aberto
PASS  ui: diálogo responde depois do print
PASS  ui: área com a pergunta de salvar aberta
PASS  ui: atalho global com diálogo aberto
PASS  ui: diálogo do app não segura o atalho
PASS  log: clique no editor
PASS  log: clique com diálogo aberto
PASS  log: resultado do fechamento
PASS  log: sem dados pessoais
RESULTADO: tudo passou (25)
```

`/usr/bin/log show --last 1h --predicate 'subsystem == "app.printou.Printou"' / grep -q "resultado=perguntou"` - exit 0

```
(no output)
```
