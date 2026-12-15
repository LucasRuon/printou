#!/usr/bin/env python3
"""Gera o fundo da janela de instalação do DMG (660x400 pt, em 1x e 2x).

Uso: python3 scripts/dmg/make-background.py   (precisa do Pillow: pip install pillow)
O make-dmg.sh só usa os PNGs gerados; este script é para quem quiser mudar o desenho.
"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 660, 400                      # pontos; a janela do Finder tem esse tamanho de conteúdo
ICON_Y = 190                         # centro vertical dos ícones (igual ao make-dmg.sh)
APP_X, APPS_X = 170, 490             # centros horizontais: Printou.app e Aplicativos
FONT = "/System/Library/Fonts/Helvetica.ttc"


def render(scale: int) -> Image.Image:
    s = scale
    img = Image.new("RGB", (W * s, H * s))
    px = ImageDraw.Draw(img)
    # Cinza médio: o Finder desenha os nomes em preto (tema claro) ou branco (escuro); os dois ficam legíveis.
    top, bottom = (132, 132, 142), (96, 96, 108)
    for y in range(H * s):
        t = y / (H * s - 1)
        px.line([(0, y), (W * s, y)], fill=tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))

    d = ImageDraw.Draw(img, "RGBA")
    f = lambda size, bold=False: ImageFont.truetype(FONT, size * s, index=1 if bold else 0)

    def centered(text, y, font, fill):
        w = d.textlength(text, font=font)
        d.text(((W * s - w) / 2, y * s), text, font=font, fill=fill)

    centered("Instalar o Printou", 40, f(30, True), (255, 255, 255, 255))
    centered("Arraste o Printou para a pasta Aplicativos", 84, f(16), (255, 255, 255, 220))

    # Seta entre os dois ícones.
    x0, x1, y = (APP_X + 92) * s, (APPS_X - 92) * s, ICON_Y * s
    sh, hd, hl = 4 * s, 20 * s, 28 * s          # meia espessura do corpo, meia altura e comprimento da ponta
    d.polygon([(x0, y - sh), (x1 - hl, y - sh), (x1 - hl, y - hd), (x1, y), (x1 - hl, y + hd), (x1 - hl, y + sh), (x0, y + sh)],
              fill=(255, 255, 255, 235))   # um polígono só, para não somar transparências na emenda

    note = "Na primeira abertura o macOS pede confirmação (o app não é notarizado):"
    note2 = "Ajustes do Sistema › Privacidade e Segurança › Abrir Mesmo Assim."
    centered(note, 332, f(12), (255, 255, 255, 215))
    centered(note2, 350, f(12), (255, 255, 255, 215))
    return img


if __name__ == "__main__":
    render(1).save(os.path.join(HERE, "background.png"), optimize=True)
    render(2).save(os.path.join(HERE, "background@2x.png"), optimize=True)
    print("ok:", os.path.join(HERE, "background.png"), "+ @2x")
