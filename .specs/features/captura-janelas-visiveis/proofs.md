# captura-janelas-visiveis proofs

**HEAD**: 8eef607
**Tree**: clean
**Shell**: /bin/sh
**Result**: 15 pass, 22 fail

| Check | Proof | Result |
| --- | --- | --- |
| C1 | `walk - abrir Ajustes, usar ⌃⇧4, conferir a janela durante o arraste e na imagem entregue.` | **no Walked line** |
| C1 | `run unit / PASS cena: pixels do recorte inicial` | pass |
| C2 | `run unit / PASS cena: apenas controles excluídos` | pass |
| C2 | `walk - capturar editor, histórico, boas-vindas, pin, miniatura e aviso em tela inteira e conferir ausência de ` | **no Walked line** |
| C3 | `walk - iniciar no editor, selecionar região sob ele e conferir a inserção.` | **no Walked line** |
| C4 | `walk - abrir e fechar o menu sem ação, observar zero fotos no depurador e repetir escolhendo Área, conferindo ` | **no Walked line** |
| C5 | `walk - ocultar os ícones e capturar uma região com ícones antes visíveis.` | **no Walked line** |
| C6 | `walk - abrir o painel com conteúdo de teste para cada atalho ⌃⇧3, 4 e 5, observar o seletor congelado e recort` | **no Walked line** |
| C7 | `run unit / PASS cena: tela congelada sem releitura` | pass |
| C7 | `walk - confirmar o painel por clique e Enter em Tela inteira e Enter em Área.` | **no Walked line** |
| C8 | `run unit / PASS cena: cursor na origem` | pass |
| C8 | `walk - mover de A para B e confirmar cada monitor com e sem cursor; conferir recortes sem cursor.` | **no Walked line** |
| C9 | `run unit / PASS cena: leitura ao vivo` | pass |
| C9 | `walk - mudar o conteúdo durante o seletor ao vivo e conferir Área, Tela inteira e Enter em Área.` | **no Walked line** |
| C10 | `run unit / PASS alvo: janela própria` | pass |
| C10 | `walk - apontar para Ajustes por ⌃⇧5 e ⌃⇧4 seguido de Espaço.` | **no Walked line** |
| C11 | `walk - clicar em Ajustes e outra janela parcialmente cobertas com e sem Shift, conferir sombra, margem e fundo` | **no Walked line** |
| C12 | `run unit / PASS alvo: painel da frente` | pass |
| C12 | `walk - destacar o histórico da Prancheta sobre Ajustes e clicar depois de perder o foco, conferir os cantos.` | **no Walked line** |
| C13 | `run unit / PASS alvo: interseção 200x120` | pass |
| C14 | `run unit / PASS alvo: sem destaque` | pass |
| C15 | `walk - fechar o alvo normal após abrir o seletor, clicar no retângulo anterior e verificar aviso sem imagem su` | **no Walked line** |
| C16 | `walk - recortar pelos atalhos de copiar, salvar, anotar e fixar e verificar cada saída.` | **no Walked line** |
| C17 | `walk - repetir ⌃⇧2 e escolher Capturar, Copiar, Salvar, Anotar e Fixar.` | **no Walked line** |
| C18 | `walk - selecionar o marcador no painel com OCR padrão, com e sem quebras e Texto da barra, ler o texto copiado` | **no Walked line** |
| C19 | `walk - posicionar Ajustes sobre a região anterior e usar ⌃⇧6.` | **no Walked line** |
| C20 | `walk - iniciar o timer, abrir a Prancheta e conferir a imagem.` | **no Walked line** |
| C21 | `run unit / PASS cena: apenas controles excluídos` | pass |
| C21 | `walk - rolar Ajustes por ambas as entradas e comparar a costura com os dois marcadores, sem prévia, borda, bar` | **no Walked line** |
| C22 | `walk - cancelar, conferir histórico e clipboard, mudar o conteúdo e capturar novamente.` | **no Walked line** |
| C23 | `walk - iniciar sem permissão em perfil de teste e verificar o alerta.` | **no Walked line** |
| C24 | `run unit / PASS alvo: editor flutuante isolado` | pass |
| C24 | `run unit / PASS cena: Shift ignora preset` | pass |
| C25 | `run unit / PASS cena: recorte independente` | pass |
| C26 | `run unit / PASS rolagem: limite de falhas` | pass |
| Run unit | `.build/debug/Printou --selftest .build/printou-selftest` | **fail** - exit -6 |
| Build | `swift build` | pass |

## Output

`Run unit` - exit -6

```
PASS  cena: recorte independente
PASS  cena: cursor na origem
PASS  cena: leitura ao vivo
PASS  rolagem: altura — esperado 4200, obtido 4200; passos [Printou.ScrollStitcher.AddResult.first, Printou.ScrollStitcher.AddResult.unchanged, Printou.ScrollStitcher.AddResult.appended(140), Printou.ScrollStitcher.AddResult.appended(250), Printou.ScrollStitcher.AddResult.appended(20), Printou.ScrollStitcher.AddResult.appended(280), Printou.ScrollStitcher.AddResult.appended(390), Printou.ScrollStitcher.AddResult.appended(380), Printou.ScrollStitcher.AddResult.appended(340), Printou.ScrollStitcher.AddResult.appended(410), Printou.ScrollStitcher.AddResult.appended(390), Printou.ScrollStitcher.AddResult.appended(350), Printou.ScrollStitcher.AddResult.appended(250)]
PASS  rolagem: prévia ao vivo cabe na caixa — 180×840
PASS  rolagem: conteúdo igual ao original — diferença média 0.000
PASS  rolagem com cabeçalho fixo: altura — esperado 4200, obtido 4200; passos [Printou.ScrollStitcher.AddResult.first, Printou.ScrollStitcher.AddResult.unchanged, Printou.ScrollStitcher.AddResult.appended(140), Printou.ScrollStitcher.AddResult.appended(250), Printou.ScrollStitcher.AddResult.appended(20), Printou.ScrollStitcher.AddResult.appended(280), Printou.ScrollStitcher.AddResult.appended(390), Printou.ScrollStitcher.AddResult.appended(380), Printou.ScrollStitcher.AddResult.appended(340), Printou.ScrollStitcher.AddResult.appended(410), Printou.ScrollStitcher.AddResult.appended(390), Printou.ScrollStitcher.AddResult.appended(350), Printou.ScrollStitcher.AddResult.appended(250)]
PASS  rolagem: quadro sem relação não é colado — unchanged
PASS  rolagem horizontal — horizontal 3000×700
PASS  editor: próximo número do contador
PASS  editor: desfazer disponível
PASS  editor: desfazer remove o último
PASS  editor: refazer recoloca
/AppleInternal/Library/BuildRoots/4~CdCUugDqZiB2PE8MJv1DTqlCVlK5nKlQgPPxkWY/Library/Caches/com.apple.xbs/TemporaryDirectory.pQ8z1A/Sources/MetalPerformanceShaders/MPSCore/Utility/MPSLibrary.mm:529: failed assertion `MPSLibrary::MPSKey_Create internal error: Unable to get MPS kernel D8F18H. Error: Unable to reach MTLCompilerService. The process is unavailable because the compiler is no longer active. Latest invalidation reason: Connection init failed at lookup with error 141 - Reentrancy avoided
'
```
