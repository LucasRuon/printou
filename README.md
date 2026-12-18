<div align="center">

<img src="docs/imagens/icone.png" width="128" alt="Ícone do Printou">

# Printou

**Capture, grave e anote a tela do Mac com um atalho.**

Um app de captura de tela e gravação para macOS, de código aberto, feito em Swift e SwiftUI.<br>
Fica na barra de menus, sem dependências externas.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-ff8a2a)
![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)
![Versão 1.2.4](https://img.shields.io/badge/vers%C3%A3o-1.2.4-blue)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-green)

</div>

<br>

<img src="docs/imagens/destaque.jpg" alt="O editor do Printou sobre a tela, com setas, contadores, texto e desfoque aplicados a uma captura">

> **Estado do projeto:** uso pessoal em evolução (versão 1.0). Funciona e tem autoteste, mas ainda não foi exercitado por muita gente. Veja as [limitações](#limitações) e o [roadmap](docs/ROADMAP.md).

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
- **Studio**: zoom automático seguindo o cursor e os cliques
- Aviso de disco cheio e recuperação de gravação interrompida

**Editor de imagem**
- Seta, linha, retângulo, elipse, caneta, marca-texto, texto, contador, pixelar, desfocar, destaque, cortar e redimensionar
- Fundos e degradês, minhas cores, duplicar objetos, imprimir
- Várias imagens na mesma tela (⌘I adiciona um arquivo, ⇧⌘I uma nova captura) e a tela de desenho cresce sozinha quando algo passa da borda
- Projeto editável (`.printou`): a imagem original e as anotações, para continuar depois

**Editor de vídeo**

<img src="docs/imagens/editor-video.jpg" width="720" align="right" alt="O editor de vídeo, com a faixa de cortes e a faixa de zoom do Studio">

- Cortar início e fim, **dividir e remover trechos no meio** (S divide, ⌫ remove), resolução, sem áudio
- Exportar MP4, GIF ou o quadro atual como imagem; zoom do Studio acompanha os cortes

<br clear="all">

**Resto**
- Tela de boas-vindas na primeira abertura, com o passo a passo da permissão e dos atalhos
- Acesso rápido (miniaturas flutuantes) com Quick Look, histórico de capturas com busca
- Imagens fixadas na tela (opacidade, cantos, sombra, travar para os cliques atravessarem)
- API por URL: `printou://captureArea`, `printou://recordScreen` etc. (ligue em Ajustes › Avançado)

## Instalação e atualização

Requisitos: **macOS 26 (Tahoe) ou mais novo** e **Apple Silicon (arm64)**.

### Pelo Terminal (recomendado)

```bash
curl -fsSL --retry 3 https://raw.githubusercontent.com/LucasRuon/printou/main/scripts/install.sh | bash
```

Use o mesmo comando para instalar ou atualizar. O script procura o Printou em `/Applications` e depois em `~/Applications`.

- **Primeira instalação:** baixa a última versão e instala em `/Applications`.
- **Versão anterior:** confere o SHA-256 e a assinatura da nova cópia antes de substituir a antiga na mesma pasta.
- **Versão igual ou mais recente:** mantém a instalação válida, sem baixar o DMG nem fechar o app.

A partir da 1.2.4, toda release é assinada com o mesmo certificado, então as permissões do macOS (Gravação de Tela, Áudio do Sistema, Microfone, Câmera, Monitoramento de Entrada e Acessibilidade) persistem entre versões. Só na primeira atualização para uma versão com esse certificado o instalador limpa as permissões antigas do Printou (`tccutil reset All app.printou.Printou`) e o macOS pede cada uma uma última vez.

Para instalar uma versão específica, inclusive para reinstalar ou voltar a uma versão anterior, substitua `| bash` por `| PRINTOU_VERSION=1.2.3 bash`.

### Pelo DMG

1. Baixe o `Printou-<versão>.dmg` na página de [Releases](../../releases).
2. Abra o DMG e arraste o Printou para **Aplicativos**.

<img src="docs/imagens/instalacao.png" width="560" alt="A janela de instalação do DMG: o ícone do Printou, uma seta e a pasta Aplicativos">

3. O app **não é notarizado pela Apple** (o projeto não tem conta de desenvolvedor paga), então um DMG baixado pelo navegador é bloqueado ("O item Printou não foi aberto"). Para liberar:
   - no Terminal: `xattr -dr com.apple.quarantine /Applications/Printou.app`; ou
   - abra **Ajustes do Sistema › Privacidade e Segurança**, role até a mensagem sobre o Printou e clique em **Abrir Mesmo Assim**.

### Depois de instalar

1. Na primeira abertura aparece a tela de **boas-vindas**, que leva à permissão de Gravação de Tela, mostra os atalhos e deixa escolher abrir ao iniciar o Mac e a pasta onde salvar (dá para rever depois em *Boas-vindas…* no menu da barra).
2. Dê as permissões quando o macOS pedir: **Gravação de Tela** (obrigatória), **Microfone** e **Câmera** (só se usar), **Monitoramento de Entrada** (só para mostrar as teclas na gravação).

Confira a integridade com o arquivo `.sha256` publicado junto: `shasum -a 256 -c Printou-<versão>.dmg.sha256`.

Se preferir não confiar num binário pronto, compile você mesmo (abaixo).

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
./scripts/make-signing-cert.sh  # uma vez: cria o certificado "Printou" no Keychain (cópia da chave em ~/Documents/Printou-assinatura)
./scripts/build.sh            # gera build/Printou.app (assina com o certificado "Printou")
./scripts/build.sh --install  # também copia para /Applications e abre
./scripts/make-dmg.sh         # gera build/Printou-<versão>.dmg (com a janela de instalação)
```

Precisa do Xcode 26 (Swift 6.2). O `make-dmg.sh` usa o Finder para montar a janela de instalação, então precisa de uma sessão gráfica aberta (e abre a janela por alguns segundos); o fundo vem de `scripts/dmg/` e pode ser redesenhado com `scripts/dmg/make-background.py` (Pillow). O `build.sh` assina com o certificado autoassinado "Printou" quando ele está no Keychain; crie-o uma vez com `scripts/make-signing-cert.sh <pasta>` (a pasta recebe o `printou-assinatura.p12`, a cópia de segurança da chave, que fica fora do repositório). Com ele, as permissões do macOS persistem entre builds, e a release usa o mesmo certificado. Sem ele, o `build.sh` cai no certificado "Apple Development" ou, se não houver nenhum, em assinatura ad-hoc, e avisa que as permissões não vão persistir: o macOS pede as permissões de novo a cada build.

### Testes

O autoteste roda sem interface e sem permissão de gravação de tela (costura de rolagem, OCR, exportação de vídeo e GIF, zoom do Studio, cortes, recuperação de gravação, ajustes):

```bash
swift build
.build/debug/Printou --selftest /tmp/printou-selftest
```

O teste com interface abre janelas e captura a tela por cerca de 2 minutos: precisa de uma sessão gráfica e da permissão de Gravação de Tela no terminal. A cópia com outro nome separa os ajustes dele dos do app. `--so <trecho>` roda só os testes com esse nome:

```bash
cp -f .build/debug/Printou .build/debug/PrintouTeste
.build/debug/PrintouTeste --selftest-ui /tmp/printou-selftest-ui
```

## Limitações

- Não notarizado (veja acima) e só para Apple Silicon. O certificado é autoassinado, então o Gatekeeper não o reconhece; o instalador por curl tira a quarentena.
- As permissões do macOS persistem entre versões assinadas com o mesmo certificado. A primeira atualização para a versão com o certificado novo (1.2.4) pede cada permissão uma última vez.
- Se o app travar no meio de uma gravação, só os trechos já finalizados (antes de uma pausa) são recuperáveis; o trecho em andamento costuma ser perdido.
- A qualidade da captura com rolagem depende da página (cabeçalhos fixos e conteúdo que carrega ao rolar podem atrapalhar).
- Interface em português do Brasil.

## Contribuindo

Issues e PRs são bem-vindos. Antes de abrir um PR, rode o autoteste. O que falta está no [roadmap](docs/ROADMAP.md).

### Releases

As releases saem sozinhas no merge. O `.github/workflows/release.yml` roda o autoteste e gera o `.dmg` em todo PR, e falha quando o PR muda o que vai no `.dmg` (`Sources/`, `Resources/`, `Package.swift`, scripts de build, DMG e `install.sh`) mantendo uma versão que já tem release. Nesse caso, suba `CFBundleShortVersionString` e `CFBundleVersion` em `Resources/Info.plist`, ou ponha o label `no-release` se o conteúdo do `.dmg` não muda.

Quando um merge na `main` traz uma versão sem release, o workflow gera o `.dmg` e publica a release com o `.dmg`, o `.sha256` e o `install.sh`. As notas saem da seção `## Notas da release` de cada PR mesclado desde a última versão; PR sem essa seção fica de fora.

```markdown
## Notas da release
- **Captura de janela:** agora inclui a sombra.
```

## Licença e avisos

[MIT](LICENSE). O Printou é um projeto independente, inspirado em apps de captura de tela do macOS, e não tem relação com nenhum deles. Todo o código, ícone e textos são originais deste projeto. Marcas citadas pertencem aos seus donos.
