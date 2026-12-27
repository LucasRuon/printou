# seletor-rapido-sem-mira proofs

**HEAD**: 89a713c
**Tree**: clean
**Shell**: /bin/sh
**Result**: 20 pass, 0 fail

| Check | Proof | Result |
| --- | --- | --- |
| C1 | `run ui / PASS seletor: atalho abre em até 300 ms` | pass |
| C2 | `run ui / PASS seletor: menu abre em até 300 ms depois da espera` | pass |
| C3 | `run ui / PASS seletor: as outras ações abrem em até 300 ms` | pass |
| C4 | `run ui / PASS seletor: primeiro arraste com outro app ativo` | pass |
| C5 | `run ui / PASS seletor: cursor em cruz desde o início` | pass |
| C6 | `run ui / PASS seletor: foto antes do seletor` | pass |
| C7 | `run ui / PASS seletor: atalho repetido abre um só` | pass |
| C8 | `run ui / PASS seletor: falha na preparação libera o próximo` | pass |
| C15 | `run ui / PASS seletor: clique cedo não trava o seletor` | pass |
| C16 | `run ui / PASS seletor: película parada e retângulo no arraste` | pass |
| C17 | `run ui / PASS seletor: pede a frente de novo quando o macOS recusa` | pass |
| C18 | `grep -q 'SelectionSession.warmUp()' Sources/Printou/App/AppDelegate.swift` | pass |
| C19 | `run ui / PASS seletor: atalho repetido aceita o arraste` | pass |
| C14 | `run unit / PASS seletor: fotos dos monitores em paralelo` | pass |
| C9 | `run unit / PASS seletor: sem linhas, lupa e coordenadas` | pass |
| C10 | `run unit / PASS seletor: mover o mouse não muda a tela` | pass |
| C11 | `run unit / PASS seletor: ajustes antigos ligados não desenham nada` | pass |
| C12 | `! grep -rqE 'Section\("Mira"\)/Mostrar linhas de mira/Mostrar lupa/Mostrar coordenadas/\.crosshair\b.*Settings` | pass |
| C13 | `! grep -niE '\b(mira/lupa/coordenadas)\b' README.md docs/ROADMAP.md` | pass |
| Build | `swift build` | pass |

## Output

`Run ui` - exit 0

```
PASS  seletor: atalho abre em até 300 ms
PASS  seletor: menu abre em até 300 ms depois da espera
PASS  seletor: as outras ações abrem em até 300 ms
PASS  seletor: primeiro arraste com outro app ativo
NOTA  com outro app ativo: o arraste cedo se perdeu e o seletor seguiu aberto
NOTA  com o Printou ativo: o arraste cedo se perdeu e o seletor seguiu aberto
PASS  seletor: clique cedo não trava o seletor
PASS  seletor: cursor em cruz desde o início
PASS  seletor: foto antes do seletor
PASS  seletor: pede a frente de novo quando o macOS recusa
PASS  seletor: atalho repetido aceita o arraste
PASS  seletor: película parada e retângulo no arraste
PASS  seletor: atalho repetido abre um só
PASS  seletor: falha na preparação libera o próximo
RESULTADO: tudo passou (12)
```

`Run unit` - exit 0

```
PASS  disco: espaço livre lido — 26,39 GB
PASS  studio: zoom automático no clique — 0.40–2.00 2.0×
PASS  studio: câmera segue o cursor — x 0.50–1.00
PASS  studio: exportação com zoom — diferença 7.4
PASS  seletor: sem linhas, lupa e coordenadas
PASS  seletor: mover o mouse não muda a tela
PASS  seletor: ajustes antigos ligados não desenham nada
PASS  seletor: fotos dos monitores em paralelo — 153 ms, foto do monitor 1, foto do monitor 2 · invertido: foto do monitor 1, foto do monitor 2
PASS  ajustes: padrão do nome do arquivo — Tela 1969-12-31
PASS  ajustes: opção salva no UserDefaults
PASS  HEIC
PASS  ajustes: reduzir Retina para 1x — 150 px
PASS  ajustes: fundo automático em todas as capturas — 320×220
PASS  minhas cores: hex
RESULTADO: tudo passou
```

`grep -q 'SelectionSession.warmUp()' Sources/Printou/App/AppDelegate.swift` - exit 0

```
(no output)
```

`! grep -rqE 'Section\("Mira"\)/Mostrar linhas de mira/Mostrar lupa/Mostrar coordenadas/\.crosshair\b.*Settings` - exit 0

```
(no output)
```

`! grep -niE '\b(mira/lupa/coordenadas)\b' README.md docs/ROADMAP.md` - exit 0

```
(no output)
```
