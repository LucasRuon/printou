# Editor travado depois de desfazer screens

**Verifier**: independent sub-agent (author != verifier)
**Round**: 2
**HEAD**: eb0e331

| Screen | Compared with | Verdict | Finding |
| --- | --- | --- | --- |
| `captures/editor-travado.running.png` | `captures/editor-travado.png` | matches | 0 rows differ; shade notes on the pills, `Salvar como...`, `Concluir` and the window buttons |

Left out of the inventory, as `## Sources` says: the red arrow and everything outside the window (wallpaper, other windows). The arrow also appears inside the picture's image because that image was cropped from the capture.

### `captures/editor-travado.running.png`

| Element | Result | Picture draws |
| --- | --- | --- |
| window: one window, rounded corners, purple-to-navy dark background, no title text | same | |
| arrangement: top bar, image centred below it, bottom bar | same | |
| top bar arrangement: window buttons, 3-icon pill, tools pill in the centre, two buttons on the right | same | |
| bottom bar arrangement: zoom menu left, drag pill centre, 4-icon pill right | same | |
| scale: labels and icons at the capture's size, no sign of a resized wider window | same | |
| window buttons: red, yellow, green, at the top left | same | note: glossy shading, darker green; the capture's are flat |
| left pill: rounded outline around 3 icons | same | note: fill lighter than the window and brighter edge; the capture's fill is darker than the window with a faint edge |
| left pill: crop icon | same | |
| left pill: resize icon, two diagonal arrows | same | |
| left pill: background icon, dashed square behind a solid one | same | |
| tools pill: rounded outline around all tools, colour, undo and redo | same | note: same lighter fill and brighter edge as the left pill |
| tool: selection pointer | same | |
| tool: arrow | same | |
| tool: line | same | |
| tool: outlined rectangle | same | |
| tool: filled rectangle | same | |
| tool: ellipse | same | |
| tool: freehand scribble | same | |
| tool: pencil over a line | same | |
| tool: text `Aa` | same | |
| tool: numbered circle `1` | same | |
| tool: pixelate, checkered rectangle | same | |
| tool: blur, half-filled drop | same | |
| tool: Destaque, flashlight, selected with a filled blue circle | same | |
| vertical divider between the tools and the colour | same | |
| colour swatch: red circle with a light ring | same | |
| `Desfazer` icon, dimmed (disabled) | same | |
| `Refazer` icon, bright (enabled) | same | |
| `Salvar como...` button, rounded rectangle with a thin edge | same | note: lighter fill and brighter edge; the capture's fill is darker than the window |
| `Concluir` button, filled blue, rightmost | same | note: white label; the capture's label is light cyan |
| image: dark rectangle with a soft shadow, same size and position, fully visible | same | |
| image content: illustration, `Nenhuma reunião agendada para hoje`, `Agende uma reunião ou aproveite seu tempo livre`, green `Nova` button with blue ring | same | |
| image state: no annotation, selection or handles drawn by the editor | same | |
| `Ajustar` zoom menu with a down chevron, filled rounded rectangle | same | |
| `Arraste-me` pill, grip lines on both sides, dimmed text | same | note: lighter fill and brighter edge; text contrast a little lower than in the capture, still readable |
| right pill: rounded outline around 4 icons | same | note: same lighter fill and brighter edge |
| right pill: share icon, dimmed | same | |
| right pill: pin icon | same | |
| right pill: copy icon, two documents | same | |
| right pill: save icon, arrow down into a tray | same | |
| no dialog, sheet or alert over the window | same | |
| render: nothing overlapping, cut off or scrolled off the window | same | |
