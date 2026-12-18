[English](README.md) · [Site](https://lucasruon.github.io/printou/?lang=pt) · [Baixar](https://github.com/LucasRuon/printou/releases/latest)

<div align="center">

<img src="docs/imagens/icone.png" width="128" alt="Ícone do Printou">

# Printou

**Capture, grave e anote a tela do Mac com um atalho.**

Um app de captura de tela e gravação para macOS, de código aberto, feito em Swift e SwiftUI.<br>
Fica na barra de menus, sem dependências externas.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-ff8a2a)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![Versão 1.3.0](https://img.shields.io/badge/vers%C3%A3o-1.3.0-blue)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-green)

</div>

<br>

<img src="docs/imagens/destaque.jpg" alt="O editor do Printou sobre a tela, com setas, contadores, texto e desfoque aplicados a uma captura">

> **Estado do projeto** — O Printou é um projeto pessoal em evolução, com autotestes e poucos usuários. Veja as [limitações](#limitações) e o [roadmap](docs/ROADMAP.md).

## Recursos

**Captura**
- Área (com tela congelada), tela inteira, janela (com fundo, margem e sombra), área anterior, captura com timer
- **Captura com rolagem** vertical e horizontal, com prévia ao vivo da imagem montada
- **OCR** (texto e QR code) em vários idiomas, com detecção de links
- Ocultar os ícones da mesa, papel de parede personalizado
- Atalhos opcionais no lugar de ⇧⌘3, ⇧⌘4 e ⇧⌘5 do macOS

**Gravação**
- Vídeo (MP4) e GIF, de uma área ou da tela inteira
- Áudio do sistema, microfone e câmera (à escolha), cliques e teclas na tela, cursor opcional
- Barra de opções antes de gravar, contagem regressiva, pausar/retomar e reiniciar
- O **Studio** ajusta o zoom automaticamente para acompanhar o cursor e os cliques
- Aviso de disco cheio e recuperação de gravação interrompida

**Editor de imagem**
- Seta, linha, retângulo, elipse, caneta, marca-texto, texto, contador, pixelar, desfocar, destaque, cortar e redimensionar
- Fundos e degradês, minhas cores, duplicar objetos, imprimir
- Várias imagens na mesma tela (⌘I adiciona um arquivo, ⇧⌘I uma nova captura) e a tela de desenho cresce sozinha quando algo passa da borda
- Salve a imagem original e as anotações em um projeto editável (`.printou`) para continuar depois

**Editor de vídeo**

<img src="docs/imagens/editor-video.jpg" width="720" align="right" alt="O editor de vídeo, com a faixa de cortes e a faixa de zoom do Studio">

- Cortar início e fim, **dividir e remover trechos no meio** (S divide, ⌫ remove), resolução, sem áudio
- Exporte em MP4 ou GIF ou salve o quadro atual como imagem. O zoom do Studio acompanha os cortes

<br clear="all">

**Outros recursos**
- Interface em inglês e português do Brasil. O Printou segue o idioma do Mac. Para escolher outro, vá a **Ajustes › Geral › Idioma** e reabra o app. O nome padrão dos arquivos acompanha o idioma e os padrões personalizados são preservados.
- Tela de boas-vindas na primeira abertura, com o passo a passo da permissão e dos atalhos
- Acesso rápido (miniaturas flutuantes) com Quick Look, histórico de capturas com busca
- Imagens fixadas na tela (opacidade, cantos, sombra, travar para os cliques atravessarem)
- Ative a API por URL em **Ajustes › Avançado** para executar ações como `printou://captureArea` e `printou://recordScreen`.

## Instalação e atualização

Requer **macOS 26 (Tahoe) ou mais novo** e **Apple Silicon (arm64)**.

### Pelo Terminal (recomendado)

```bash
curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
```

Use o mesmo comando para instalar ou atualizar. O script procura o Printou em `/Applications` e depois em `~/Applications`.

- **Primeira instalação** — Baixa a última versão e instala em `/Applications`.
- **Versão anterior** — Confere o SHA-256 e a assinatura da nova cópia antes de substituir a antiga na mesma pasta.
- **Versão igual ou mais recente** — Mantém a instalação válida, sem baixar o DMG nem fechar o app.

Desde a versão 1.2.4, as releases do Printou usam o mesmo certificado de assinatura. As permissões do macOS persistem entre atualizações para Gravação de Tela, Áudio do Sistema, Microfone, Câmera, Monitoramento de Entrada e Acessibilidade. Na primeira atualização a partir de uma versão com assinatura diferente, o instalador limpa as permissões antigas do Printou com `tccutil reset All app.printou.Printou`. O macOS pede cada permissão uma última vez à medida que você usa o recurso correspondente.

Para instalar uma versão específica, inclusive para reinstalar ou voltar a uma versão anterior, substitua `| bash` por `| PRINTOU_VERSION=1.3.0 bash`.

### Pelo DMG

1. Baixe o `Printou-<versão>.dmg` na página de [Releases](../../releases).
2. Abra o DMG e arraste o Printou para **Aplicativos**. O arquivo `Read Me - Leia-me.txt` traz instruções em inglês e português.

<img src="docs/imagens/instalacao.png" width="560" alt="Versão anterior da janela de instalação do DMG com o ícone do Printou, uma seta e a pasta Aplicativos">

3. O projeto não tem conta de desenvolvedor paga, por isso a Apple **não notarizou o app**. Se o macOS bloquear a primeira abertura depois de um download pelo navegador, confira a origem do arquivo e escolha uma destas opções.
   - No Terminal, execute `xattr -dr com.apple.quarantine /Applications/Printou.app`.
   - Abra **Ajustes do Sistema › Privacidade e Segurança**, role até a mensagem sobre o Printou e clique em **Abrir Mesmo Assim**.

### Depois de instalar

1. Na primeira abertura aparece a tela de **boas-vindas**, que leva à permissão de Gravação de Tela, mostra os atalhos e deixa escolher abrir ao iniciar o Mac e a pasta onde salvar (dá para rever depois em *Boas-vindas…* no menu da barra).
2. Permita a **Gravação de Tela** quando o macOS pedir. O uso do **Microfone** e da **Câmera** é opcional. O **Monitoramento de Entrada** só é necessário para mostrar as teclas na gravação.

Para conferir a integridade com o arquivo `.sha256` da release, execute `shasum -a 256 -c Printou-<versão>.dmg.sha256`.

Você também pode [compilar a partir do código-fonte](#compilar).

## Atalhos padrão

<img src="docs/imagens/ajustes.png" width="420" align="right" alt="Janela de ajustes do Printou">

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

<br clear="all">

## Compilar

```bash
git clone https://github.com/LucasRuon/printou.git
cd printou
./scripts/make-signing-cert.sh  # Cria o certificado local "Printou" uma vez por chaveiro
./scripts/build.sh              # Gera e assina build/Printou.app
./scripts/build.sh --install    # Também copia para /Applications e abre o app
./scripts/make-dmg.sh           # Gera build/Printou-<versão>.dmg com a janela de instalação
```

Precisa do Xcode 26 (Swift 6.2). Rode `make-dmg.sh` numa sessão gráfica aberta. Ele abre o Finder por alguns segundos para montar a janela de instalação. Para mudar o fundo em `scripts/dmg/`, rode `scripts/dmg/make-background.py` com o Pillow instalado.

O script de build dá preferência ao certificado autoassinado "Printou" no Keychain. Rode `scripts/make-signing-cert.sh <pasta>` uma vez para criá-lo. O script salva `printou-assinatura.p12` e `printou-assinatura-senha.txt` na pasta indicada, por padrão `~/Documents/Printou-assinatura`. Guarde uma cópia segura dos dois arquivos fora do repositório.

Continue usando o mesmo certificado para que as permissões persistam entre builds locais. O certificado que você cria tem uma chave própria, então alternar entre builds locais e oficiais pode exigir novas permissões. Sem o certificado "Printou", o `build.sh` dá um aviso e usa Apple Development, Developer ID Application ou assinatura ad-hoc.

### Testes

O autoteste roda sem interface e sem permissão de gravação de tela (costura de rolagem, OCR, exportação de vídeo e GIF, zoom do Studio, cortes, recuperação de gravação, ajustes).

```bash
swift build
.build/debug/Printou --selftest /tmp/printou-selftest
```

O teste com interface abre janelas e captura a tela por cerca de 2 minutos. Ele precisa de uma sessão gráfica e da permissão de Gravação de Tela no terminal. A cópia com outro nome separa os ajustes dele dos do app. `--so <trecho>` roda só os testes com esse nome.

```bash
cp -f .build/debug/Printou .build/debug/PrintouTeste
.build/debug/PrintouTeste --selftest-ui /tmp/printou-selftest-ui
```

Para conferir o site sem publicá-lo, instale Playwright e PyYAML em um ambiente Python, rode `python3 -m playwright install chromium` e depois `python3 Tests/site-tests.py`. O teste copia as imagens para uma pasta temporária, como faz a publicação no GitHub Pages. Para conferir os READMEs, rode `python3 Tests/docs-tests.py` e `bash Tests/docs-tests.sh`.

## Limitações

- O Printou só roda em Macs com Apple Silicon. A Apple não notarizou o app, e o Gatekeeper não reconhece o certificado autoassinado. O instalador pelo Terminal remove a quarentena.
- As permissões do macOS persistem entre versões assinadas com o mesmo certificado. A primeira atualização para o certificado introduzido na versão 1.2.4 pede as permissões uma última vez.
- Se o app travar no meio de uma gravação, só os trechos já finalizados (antes de uma pausa) são recuperáveis. O trecho em andamento costuma ser perdido.
- A qualidade da captura com rolagem depende da página (cabeçalhos fixos e conteúdo que carrega ao rolar podem atrapalhar).

## Contribuindo

Escreva issues, commits e pull requests em inglês. Use inglês nos textos da interface e inclua as traduções em `Resources/pt-BR.lproj/Localizable.strings` no mesmo commit. Antes de abrir um PR, rode o autoteste e `bash Tests/strings-check.sh`. O que falta está no [roadmap](docs/ROADMAP.md).

### Releases

As releases saem sozinhas no merge. O `.github/workflows/release.yml` roda o autoteste e gera o `.dmg` em todo PR, e falha quando o PR muda o que vai no `.dmg` (`Sources/`, `Resources/`, `Package.swift`, scripts de build, DMG e `install.sh`) mantendo uma versão que já tem release. Nesse caso, suba `CFBundleShortVersionString` e `CFBundleVersion` em `Resources/Info.plist`, ou ponha o label `no-release` se o conteúdo do `.dmg` não muda.

Quando um merge na `main` traz uma versão sem release, o workflow gera o `.dmg` e publica a release com o `.dmg`, o `.sha256` e o `install.sh`. As notas saem da seção `## Release notes` de cada PR mesclado desde a última versão. PRs sem essa seção ficam de fora.

```markdown
## Release notes
- Window captures now include the window shadow.
```

## Licença e avisos

[MIT](LICENSE). O Printou é um projeto independente, inspirado em apps de captura de tela do macOS, e não tem relação com nenhum deles. Todo o código, ícone e textos são originais deste projeto. Marcas citadas pertencem aos seus donos.
