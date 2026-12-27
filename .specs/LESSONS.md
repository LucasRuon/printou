# LESSONS - auto-maintained by scripts/lessons.py

> Machine-owned. Do NOT hand-edit. Changes are overwritten on the next `lessons.py` write.
> Canonical state lives in `.specs/lessons.json`. Edit lessons only via the script.
> promote_threshold=2 distinct features · window_days=45 · quarantine_threshold=2

## Confirmed (load these at Plan/Checks)

Corroborated across multiple features. Safe to apply as guidance.

_none_

## Candidates (under observation - do NOT load as guidance yet)

Seen once or not yet corroborated. Tracked, not trusted.

### L-001 - Não use needsDisplay como medida de redesenho em teste: sem janela lê sempre false e numa janela fica true; conte os pedidos no setter.
- signal: `weak_test` · recurrence: 1 feature(s) · scope: `Sources/Printou/Capture` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C10 (Sources/Printou/Capture)
- last seen: 2026-12-18T03:37:09Z

### L-002 - Teste com ramo condicional (se o caso aconteceu) precisa dizer na saída qual ramo rodou e exigir que o caso alvo rode ao menos uma vez.
- signal: `weak_test` · recurrence: 1 feature(s) · scope: `Sources/Printou/App/SelfTestUI.swift` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C15 (Sources/Printou/App/SelfTestUI.swift)
- last seen: 2026-12-18T03:37:09Z

### L-003 - Para o cursor visível use NSCursor.currentSystem; NSCursor.current é só o último cursor que o próprio processo definiu.
- signal: `weak_test` · recurrence: 1 feature(s) · scope: `Sources/Printou/App/SelfTestUI.swift` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C5 (Sources/Printou/App/SelfTestUI.swift)
- last seen: 2026-12-18T03:37:09Z

### L-004 - Toda regra de recuperação nova (repetir ativação, aquecer na abertura) precisa de um check que falhe quando ela é removida, com um gancho que simule a falha.
- signal: `ac_gap` · recurrence: 1 feature(s) · scope: `Sources/Printou/Capture` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C17 (Sources/Printou/Capture)
- last seen: 2026-12-18T03:37:09Z

### L-005 - Ordem de resultados concorrentes se prova com atrasos diferentes em que o primeiro termina por último, não com atrasos iguais.
- signal: `weak_test` · recurrence: 1 feature(s) · scope: `Sources/Printou/App/SelfTest.swift` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C14 (Sources/Printou/App/SelfTest.swift)
- last seen: 2026-12-18T03:37:09Z

### L-006 - Em arraste por CGEvent, meça contra os pontos que o seletor recebeu (pressionado até o último arrastado, com integral) e limite o desvio do pedido: o sistema entrega até 4 pt fora.
- signal: `spec_precision_gap` · recurrence: 1 feature(s) · scope: `Sources/Printou/App/SelfTestUI.swift` · harmful: 0
- features: seletor-rapido-sem-mira
- evidence: C4 (Sources/Printou/App/SelfTestUI.swift)
- last seen: 2026-12-18T03:37:09Z

### L-007 - Meça a área útil do Finder descontando a barra de título observada na captura e aplicando a escala do monitor.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C2
- last seen: 2026-12-18T04:39:24Z

### L-008 - Injete literais sem tradução nos inicializadores e nas propriedades dos controles SwiftUI e AppKit que o app usa.
- signal: `ac_gap` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C16
- last seen: 2026-12-18T04:39:24Z

### L-009 - Teste os valores padrão em uma abertura com preferências vazias e em outra com valor salvo.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C20
- last seen: 2026-12-18T04:39:24Z

### L-010 - Injete cada caractere proibido em linha própria em cada diretório e confira arquivo e linha no diagnóstico.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C23
- last seen: 2026-12-18T04:39:24Z

### L-011 - Confirme o idioma das capturas do README lendo os controles visíveis de cada imagem.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C28
- last seen: 2026-12-18T04:39:25Z

### L-012 - Compare os recursos publicados do Pages byte a byte com o artefato e simule versões antigas de cada tipo de arquivo.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C40
- last seen: 2026-12-18T04:39:25Z

### L-013 - Leia um manifesto legado com segmentos conhecidos em dois processos com idiomas diferentes após uma mudança de idioma.
- signal: `weak_test` · recurrence: 1 feature(s) · harmful: 0
- features: ingles-primeiro
- evidence: C41
- last seen: 2026-12-18T04:39:25Z

## Quarantined (failed when applied - ignore)

A confirmed lesson that recurred alongside failure. Kept for the maintainer to review.

_none_
