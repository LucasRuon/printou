# Roadmap

Legenda: ✅ tem · 🟡 parcial · ❌ falta

## Falta fazer

| Recurso | Esforço | Observação |
|---|---|---|
| Várias imagens na mesma tela do editor (adicionar outra captura ou arquivo) | médio | |
| Faixas de áudio separadas na gravação (sistema e microfone), com volume por faixa | grande | exige trocar o `SCRecordingOutput` por um `AVAssetWriter` próprio |
| Recuperar também o trecho em andamento depois de um travamento | grande | mesma troca: MP4 fragmentado (`movieFragmentInterval`) |
| Expandir a tela de desenho automaticamente quando a anotação passa da borda | pequeno | |
| Cores com nome nas "minhas cores" | pequeno | |
| Atualizar o papel de parede ao trocar de Space | pequeno | |
| Zoom da régua da linha do tempo do vídeo | pequeno | |
| Tela de boas-vindas e configuração inicial | pequeno | |
| Notarização e universal binary (Intel) | depende de conta de desenvolvedor | |
| Internacionalização (hoje só português do Brasil) | médio | |

## Já existe

- **Captura:** área (tela congelada, mira, lupa), tela inteira, janela, área anterior, timer, rolagem vertical e horizontal com prévia, OCR com QR code e links, ícones da mesa, papel de parede personalizado.
- **Gravação:** vídeo e GIF, áudio do sistema, microfone e câmera à escolha, cliques e teclas, cursor opcional, barra de opções, contagem, pausa e reinício, esconder o cursor parado, Studio (zoom automático), aviso de disco cheio, recuperação de gravação interrompida.
- **Editor de imagem:** ferramentas de anotação, cortar e redimensionar, fundos e presets (e fundo automático), minhas cores, duplicar, imprimir, projeto `.printou`.
- **Editor de vídeo:** cortar início e fim, dividir e remover trechos, resolução, sem áudio, MP4/GIF, quadro atual como imagem.
- **Outros:** acesso rápido com Quick Look e menu de contexto, histórico com busca, imagens fixadas (travar, opacidade, cantos), API por URL, atalhos do macOS (⇧⌘3/4/5) opcionais.

## Fora do escopo

Nuvem e links compartilháveis, contas e integrações com apps de terceiros.
