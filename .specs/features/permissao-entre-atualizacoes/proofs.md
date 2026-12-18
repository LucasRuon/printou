# permissao-entre-atualizacoes proofs

**HEAD**: f24e69b
**Tree**: clean
**Shell**: /bin/sh
**Result**: 36 pass, 0 fail

| Check | Proof | Result |
| --- | --- | --- |
| C1 | `run release / ✅ release: certificado criado assina e exporta o p12` | pass |
| C2 | `run release / ✅ release: certificado existente não é recriado` | pass |
| C3 | `git check-ignore -q x.p12 && ! git ls-files / grep -Eq '\.(p12/key)$'` | pass |
| C4 | `run release / ✅ release: identidade Printou vence o Apple Development` | pass |
| C4 | `run release / ✅ release: só Apple Development usa ele e avisa` | pass |
| C4 | `run release / ✅ release: sem certificado assina ad-hoc e avisa` | pass |
| C4 | `run release / ✅ release: app assinado com Printou tem o requisito do certificado` | pass |
| C5 | `run release / ✅ release: binários diferentes com o mesmo certificado têm o mesmo requisito` | pass |
| C6 | `run release / ✅ release: CI importa o p12 e assina com Printou` | pass |
| C6 | `run release / ✅ release: workflow importa antes do DMG e confere o requisito ao publicar` | pass |
| C7 | `run release / ✅ release: publicação sem certificado falha` | pass |
| C7 | `run release / ✅ release: publicação com p12 inválido falha` | pass |
| C8 | `run release / ✅ release: PR sem certificado assina ad-hoc e avisa` | pass |
| C9 | `run release / ✅ release: cleanup apaga o keychain temporário` | pass |
| C9 | `run release / ✅ release: workflow limpa o keychain sempre` | pass |
| C23 | `run release / ✅ release: pasta do repositório escrita com outra caixa é recusada` | pass |
| C24 | `run release / ✅ release: certificado com nome parecido com Printou não é escolhido` | pass |
| C24 | `run release / ✅ release: certificado Printou vencido não é escolhido` | pass |
| C10 | `run release / ✅ release: instalador limpa as permissões quando o cdhash vira certificado` | pass |
| C10 | `run release / ✅ release: instalador limpa as permissões quando o certificado muda` | pass |
| C11 | `run release / ✅ release: instalador mantém as permissões com o mesmo certificado` | pass |
| C12 | `run release / ✅ release: primeira instalação não mexe nas permissões` | pass |
| C13 | `run release / ✅ release: falha do tccutil não derruba a instalação` | pass |
| C14 | `run release / ✅ release: versão já atualizada não mexe nas permissões` | pass |
| C15 | `walk - com o Lucas, depois da publicação da 1.2.4: curl install.sh por cima da 1.2.3, permitir, capturar uma á` | pass (Walked) |
| C16 | `walk - com o Lucas: build.sh --install, dar as permissões, mudar CFBundleVersion local, build.sh --install de ` | pass (Walked) |
| C21 | `run release / ✅ release: instalador lê o requisito novo sem ler o STAGE do root` | pass |
| C22 | `run release / ✅ release: reinstalar a mesma versão ad-hoc não mexe nas permissões` | pass |
| C25 | `run release / ✅ release: versão instalada mais nova que a publicada não mexe nas permissões` | pass |
| C17 | `run release / ✅ release: README explica que as permissões persistem` | pass |
| C17 | `run release / ✅ release: README não fala mais em release ad-hoc` | pass |
| C18 | `run release / ✅ release: README explica o certificado do build local` | pass |
| C19 | `test "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = 1.2.4 && test "$(plutil -extra` | pass |
| C20 | `run release / ✅ release: testes do instalador usam dublê do tccutil e nenhuma rede` | pass |
| Build | `swift build` | pass |
| Build | `find scripts Tests -name '*.sh' -print0 / xargs -0 -n1 bash -n` | pass |

## Output

`Run release` - exit 0

```
✅ release: workflow limpa o keychain sempre
✅ release: testes de assinatura deixam a lista de keychains do usuário como estava
✅ release: instalador limpa as permissões quando o cdhash vira certificado
✅ release: instalador limpa as permissões quando o certificado muda
✅ release: instalador mantém as permissões com o mesmo certificado
✅ release: primeira instalação não mexe nas permissões
✅ release: falha do tccutil não derruba a instalação
✅ release: versão já atualizada não mexe nas permissões
✅ release: versão instalada mais nova que a publicada não mexe nas permissões
✅ release: instalador lê o requisito novo sem ler o STAGE do root
✅ release: reinstalar a mesma versão ad-hoc não mexe nas permissões
✅ release: testes do instalador usam dublê do tccutil e nenhuma rede
✅ release: README explica que as permissões persistem
✅ release: README não fala mais em release ad-hoc
✅ release: README explica o certificado do build local
```

`git check-ignore -q x.p12 && ! git ls-files / grep -Eq '\.(p12/key)$'` - exit 0

```
(no output)
```

`test "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = 1.2.4 && test "$(plutil -extra` - exit 0

```
(no output)
```
