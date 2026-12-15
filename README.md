# Printou

App de captura de tela e gravação para macOS, de código aberto. Fica na barra de menus, captura com um atalho e abre um acesso rápido com a imagem, pronta para anotar, copiar, salvar ou fixar na tela.

Feito em Swift puro (SwiftUI + AppKit + ScreenCaptureKit), sem dependências externas.

> **Estado do projeto:** uso pessoal em evolução (versão 1.0). Funciona, tem autoteste, mas ainda não foi exercitado por muita gente. Veja [limitações](#limitações) e o [roadmap](docs/ROADMAP.md).

## Recursos

**Captura**
- Área (com tela congelada, mira, lupa e coordenadas), tela inteira, janela (com fundo, margem e sombra), área anterior, captura com timer
- **Captura com rolagem** vertical e horizontal, com prévia ao vivo da imagem montada
- **OCR** (texto e QR code) em vários idiomas, com detecção de links
- Ocultar os ícones da mesa, papel de parede personalizado
- Atalhos opcionais no lugar de ⇧⌘3, ⇧⌘4 e ⇧⌘5 do macOS

**Gravação**
- Vídeo (MP4) e GIF, de uma área ou da tela inteira
- Áudio do sistema, microfone e câmera (à escolha), cliques e teclas na tela, cursor opcional
- Barra de opções antes de gravar, contagem regressiva, pausar/retomar e reiniciar
- **Studio**: zoom automático seguindo o cursor e os cliques
- Aviso de disco cheio e recuperação de gravação interrompida

**Editor de imagem**
- Seta, linha, retângulo, elipse, caneta, marca-texto, texto, contador, pixelar, desfocar, destaque, cortar e redimensionar
- Fundos e degradês, minhas cores, duplicar objetos, imprimir
- Projeto editável (`.printou`): a imagem original e as anotações, para continuar depois

**Editor de vídeo**
- Cortar início e fim, **dividir e remover trechos no meio** (S divide, ⌫ remove), resolução, sem áudio
- Exportar MP4, GIF ou o quadro atual como imagem; zoom do Studio acompanha os cortes

**Resto**
- Acesso rápido (miniaturas flutuantes) com Quick Look, histórico de capturas com busca
- Imagens fixadas na tela (opacidade, cantos, sombra, travar para os cliques atravessarem)
- API por URL: `printou://captureArea`, `printou://recordScreen` etc. (ligue em Ajustes › Avançado)

## Instalação

Requisitos: **macOS 26 (Tahoe) ou mais novo** e **Apple Silicon (arm64)**.

1. Baixe o `Printou-<versão>.dmg` na página de [Releases](../../releases).
2. Abra o DMG e arraste o Printou para **Aplicativos**.
3. O app **não é notarizado pela Apple** (o projeto não tem conta de desenvolvedor paga). Na primeira abertura o macOS vai bloquear. Para liberar:
   - abra **Ajustes do Sistema › Privacidade e Segurança**, role até a mensagem sobre o Printou e clique em **Abrir Mesmo Assim**; ou
   - no Terminal: `xattr -dr com.apple.quarantine /Applications/Printou.app`
4. Dê as permissões quando o macOS pedir: **Gravação de Tela** (obrigatória), **Microfone** e **Câmera** (só se usar), **Monitoramento de Entrada** (só para mostrar as teclas na gravação).

Confira a integridade com o arquivo `.sha256` publicado junto: `shasum -a 256 -c Printou-<versão>.dmg.sha256`.

Se preferir não confiar num binário pronto, compile você mesmo (abaixo).

## Atalhos padrão

| Atalho | Ação |
|---|---|
| ⌃⇧2 | Tudo em um |
| ⌃⇧3 | Tela inteira |
| ⌃⇧4 | Área |
| ⌃⇧5 | Janela |
| ⌃⇧6 | Área anterior |
| ⌃⇧7 | OCR |
| ⌃⇧8 | Captura com rolagem |
| ⌃⇧9 | Gravar tela / parar |

Todos mudam em **Ajustes › Atalhos**, e há dezenas de outras ações (gravar GIF, fixar, anotar, timer…) que você pode associar a uma tecla.

## Compilar

```bash
git clone https://github.com/LucasRuon/printou.git
cd printou
./scripts/build.sh            # gera build/Printou.app (assina com o seu certificado de desenvolvedor, ou ad-hoc)
./scripts/build.sh --install  # também copia para /Applications e abre
./scripts/make-dmg.sh         # gera build/Printou-<versão>.dmg (assinatura ad-hoc)
```

Precisa do Xcode 26 (Swift 6.2). Com um certificado "Apple Development" no Keychain, o `build.sh` o usa e as permissões do macOS persistem entre builds; sem ele, assina ad-hoc e o macOS pede as permissões de novo a cada build.

### Testes

O autoteste roda sem interface e sem permissão de gravação de tela (costura de rolagem, OCR, exportação de vídeo e GIF, zoom do Studio, cortes, recuperação de gravação, ajustes):

```bash
swift build
.build/debug/Printou --selftest /tmp/printou-selftest
```

## Limitações

- Não notarizado (veja acima) e só para Apple Silicon.
- Se o app travar no meio de uma gravação, só os trechos já finalizados (antes de uma pausa) são recuperáveis; o trecho em andamento costuma ser perdido.
- A qualidade da captura com rolagem depende da página (cabeçalhos fixos e conteúdo que carrega ao rolar podem atrapalhar).
- Interface em português do Brasil.

## Contribuindo

Issues e PRs são bem-vindos. Antes de abrir um PR, rode o autoteste. O que falta está no [roadmap](docs/ROADMAP.md).

## Licença e avisos

[MIT](LICENSE). O Printou é um projeto independente, inspirado em apps de captura de tela do macOS, e não tem relação com nenhum deles. Todo o código, ícone e textos são originais deste projeto. Marcas citadas pertencem aos seus donos.
