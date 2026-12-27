# Principais mudanças no código

O [PR #26](https://github.com/LucasRuon/printou/pull/26) integrou a main em `b242662`. Claude Sonnet revisou 527 blocos em 17 lotes. Os números abaixo comparam o PR completo com a main após o #24. A tabela inclui os 68 arquivos classificados como código.

| Arquivo | + | − | Mudança |
|---|---:|---:|---|
| `.github/workflows/pages.yml` | 48 | 0 | Publica o site na main e confere os arquivos servidos pelo Pages. |
| `.github/workflows/release.yml` | 29 | 33 | Verifica as traduções e o resultado do autoteste. Mantém a importação e a limpeza do certificado e a verificação da assinatura na publicação. |
| `Resources/Info.plist` | 10 | 10 | Define inglês como idioma base e atualiza versão e build. |
| `Resources/en.lproj/InfoPlist.strings` | 6 | 0 | Fornece os nomes de documentos e pedidos de permissão em inglês. |
| `Resources/pt-BR.lproj/InfoPlist.strings` | 6 | 0 | Mantém nomes de documentos e pedidos de permissão em português. |
| `Resources/pt-BR.lproj/Localizable.strings` | 507 | 0 | Mapeia 507 chaves em inglês para a interface em português. |
| `Sources/Printou/App/AppDelegate.swift` | 65 | 55 | Localiza menus e aguarda a instância anterior antes de registrar atalhos ao reabrir. |
| `Sources/Printou/App/SelfTest.swift` | 251 | 166 | Testa idioma, nomes de arquivos e recuperação de gravações em processos separados. |
| `Sources/Printou/App/SelfTestUI.swift` | 474 | 474 | Atualiza as interações, expectativas e mensagens para a interface em inglês. |
| `Sources/Printou/App/main.swift` | 1 | 1 | Traduz o comentário sobre os testes da interface. |
| `Sources/Printou/Capture/AreaChrome.swift` | 17 | 17 | Traduz comentários dos controles da seleção. |
| `Sources/Printou/Capture/CaptureCoordinator.swift` | 22 | 22 | Localiza avisos de captura, câmera e cópia. |
| `Sources/Printou/Capture/CaptureExtras.swift` | 28 | 28 | Localiza as ações de Tudo em um. |
| `Sources/Printou/Capture/CaptureLog.swift` | 17 | 17 | Registra eventos e etapas em inglês. |
| `Sources/Printou/Capture/ScreenCapture.swift` | 19 | 19 | Localiza as descrições de erros de captura. |
| `Sources/Printou/Capture/ScrollStitcher.swift` | 16 | 16 | Traduz os comentários sobre a junção de imagens. |
| `Sources/Printou/Capture/ScrollingCapture.swift` | 26 | 26 | Localiza o andamento e os controles da captura com rolagem. |
| `Sources/Printou/Capture/SelectionOverlay.swift` | 48 | 48 | Localiza as dicas de seleção. |
| `Sources/Printou/Core/AppLanguage.swift` | 35 | 0 | Resolve as preferências do macOS e grava a escolha no domínio do app. |
| `Sources/Printou/Core/BrandMark.swift` | 6 | 6 | Localiza a descrição de acessibilidade do ícone. |
| `Sources/Printou/Core/Geometry.swift` | 5 | 5 | Traduz comentários de geometria. |
| `Sources/Printou/Core/HotKeyCenter.swift` | 4 | 4 | Traduz comentários sobre o registro de atalhos. |
| `Sources/Printou/Core/Output.swift` | 39 | 21 | Gera nomes no idioma ativo e aceita os marcadores antigos de data e hora. |
| `Sources/Printou/Core/Settings.swift` | 96 | 92 | Persiste a preferência de idioma e escolhe o padrão inicial do nome de arquivo. |
| `Sources/Printou/Core/UI.swift` | 15 | 15 | Localiza o pedido de permissão de gravação de tela. |
| `Sources/Printou/Editor/Annotation.swift` | 25 | 25 | Localiza os nomes das ferramentas de anotação. |
| `Sources/Printou/Editor/CanvasView.swift` | 14 | 14 | Localiza a dica de preenchimento das anotações. |
| `Sources/Printou/Editor/EditorDocument.swift` | 15 | 15 | Traduz comentários do documento de edição. |
| `Sources/Printou/Editor/EditorLog.swift` | 14 | 14 | Atualiza os nomes de alertas e registra ações do editor em inglês. |
| `Sources/Printou/Editor/EditorWindow.swift` | 82 | 82 | Localiza barras de ferramentas, estilos, comandos e alertas. |
| `Sources/Printou/Editor/ProjectFile.swift` | 3 | 3 | Traduz comentários da serialização dos projetos. |
| `Sources/Printou/OCR/TextRecognizer.swift` | 9 | 9 | Localiza os avisos de OCR e ações de QR code. |
| `Sources/Printou/Pin/PinWindow.swift` | 14 | 14 | Localiza ações e mensagens de imagens fixadas. |
| `Sources/Printou/QuickAccess/HistoryWindow.swift` | 19 | 19 | Localiza busca, menus, confirmação de limpeza e estado vazio. |
| `Sources/Printou/QuickAccess/QuickAccess.swift` | 32 | 32 | Localiza comandos, menus e avisos das miniaturas. |
| `Sources/Printou/Recording/EditTimeline.swift` | 11 | 11 | Traduz comentários da linha do tempo. |
| `Sources/Printou/Recording/RecordingController.swift` | 54 | 54 | Localiza os controles de gravação, mensagens e nomes de segmentos. |
| `Sources/Printou/Recording/RecordingOverlays.swift` | 12 | 12 | Traduz comentários das sobreposições de gravação. |
| `Sources/Printou/Recording/RecordingRecovery.swift` | 18 | 17 | Localiza a recuperação e mantém a pasta existente no disco. |
| `Sources/Printou/Recording/ScreenRecorder.swift` | 10 | 10 | Localiza erros na criação de GIFs. |
| `Sources/Printou/Recording/StudioEvents.swift` | 9 | 9 | Traduz comentários sobre eventos do Studio. |
| `Sources/Printou/Recording/StudioZoom.swift` | 18 | 18 | Traduz comentários sobre o zoom automático. |
| `Sources/Printou/Recording/VideoEditor.swift` | 57 | 57 | Localiza botões de corte, controles de zoom e andamento da exportação. |
| `Sources/Printou/Settings/SettingsWindow.swift` | 218 | 177 | Adiciona o seletor de idioma, o aviso de reinício e a ação de reabrir. |
| `Sources/Printou/Settings/SystemShortcuts.swift` | 11 | 11 | Localiza o alerta de adoção de atalhos do sistema. |
| `Sources/Printou/Settings/WelcomeWindow.swift` | 31 | 30 | Localiza as etapas de boas-vindas e os pedidos de permissão. |
| `Tests/docs-tests.py` | 50 | 0 | Confere os dois idiomas, links e imagens dos READMEs. |
| `Tests/docs-tests.sh` | 20 | 17 | Confere nos dois idiomas as instruções sobre assinatura e persistência de permissões. |
| `Tests/install-tests.sh` | 16 | 18 | Atualiza os testes de migração para os novos avisos em inglês e mantém os casos de assinatura igual e diferente. |
| `Tests/release-tests.sh` | 96 | 42 | Confere guia, notas e saída do autoteste. Executa também os testes de assinatura, instalação e documentação. |
| `Tests/signing-tests.sh` | 85 | 86 | Atualiza as mensagens esperadas e a validação das etapas da Action em inglês. |
| `Tests/site-tests.py` | 198 | 0 | Exercita os dois idiomas no Chromium e simula falhas de publicação. |
| `Tests/strings-check.sh` | 72 | 0 | Detecta traduções ausentes, chaves sem uso, formatos incompatíveis e acentos indevidos. |
| `Tests/strings-tests.sh` | 113 | 0 | Injeta falhas no catálogo e testa a escolha nativa de idioma. |
| `Tests/verify-pages.sh` | 17 | 0 | Compara cada recurso publicado com o arquivo do pacote enviado ao Pages. |
| `scripts/build.sh` | 17 | 16 | Copia os dois diretórios de localização e mantém a preferência pelo certificado Printou. |
| `scripts/check-selftest.sh` | 20 | 0 | Aceita apenas a exceção conhecida do OCR na máquina virtual. |
| `scripts/ci-signing.sh` | 22 | 23 | Traduz as mensagens de importação do certificado e de limpeza do chaveiro temporário. |
| `scripts/dmg/make-background.py` | 16 | 16 | Gera o fundo do instalador com instruções em inglês. |
| `scripts/install.sh` | 53 | 53 | Traduz as mensagens e preserva a comparação das assinaturas antes de limpar as permissões. |
| `scripts/make-dmg.sh` | 25 | 25 | Inclui o guia bilíngue e ajusta a janela útil para 660 × 400 pt. Usa a identidade de assinatura escolhida no build. |
| `scripts/make-icon.swift` | 6 | 6 | Traduz comentários da geração de ícones. |
| `scripts/make-signing-cert.sh` | 36 | 37 | Traduz os avisos e o texto de ajuda. Mantém as proteções contra criação no repositório e substituição da chave. |
| `scripts/release-notes.py` | 12 | 13 | Gera notas em inglês e explica a persistência de permissões entre versões assinadas com o mesmo certificado. |
| `scripts/release-plan.sh` | 14 | 16 | Traduz os diagnósticos de versionamento. |
| `site/index.html` | 121 | 0 | Define as seções e o conteúdo em inglês e português. |
| `site/language.js` | 73 | 0 | Alterna textos e imagens, persiste a escolha e copia o comando de instalação. |
| `site/style.css` | 148 | 0 | Adapta seções, imagens e tabela de atalhos à largura da tela. |
