# AGENTS.md - glos-otg-debug

App instalável pelo **App Installer** do goodluckOS (R36S / GA36-MB, A23/A33)
para diagnosticar MTP e rede USB via OTG. Guia para quem for mexer no código; o
passo a passo do usuário está no `README.md` e no `LEIA-ME.txt` do pacote.

## Mapa

- `app/glos-otg-debug/app.puppy`: manifesto do App Installer (nome `OTG Debug`,
  pasta `glos-otg-debug`, `COMMAND=sh run.sh`, `TERMINAL=1`).
- `app/glos-otg-debug/run.sh`: orquestra espera inicial, snapshots, teste ativo
  com `usb-mode.sh`, restauração, relatório, histórico e tela final.
- `app/glos-otg-debug/collect.sh`: coleta somente-leitura (`DIR [RÓTULO]`) e
  grava `facts` (chave=valor) + `raw.txt` no snapshot.
- `app/glos-otg-debug/analyze.sh`: lê `snapshots/*/facts` + `mode`, gera
  `findings.tsv` (código, P1/P2/P3, PT, EN), `snapshot_status.tsv` e o relatório
  PT no stdout.
- `app/glos-otg-debug/issue.sh`: gera `issue.md` em inglês (ambiente, achados,
  matriz de snapshots, checklist do host).
- `app/glos-otg-debug/icon.png`: PNG 48×48 cinza `#D2D2D2` em transparência,
  gerado por `scripts/make_icon.py` (estilo dos ícones do sistema).
- `scripts/package.sh`: monta `dist/glos-otg-debug.zip` e `dist/update.zip`
  (mesmo conteúdo, pasta + 9 arquivos, sem `data/`) e os `.sha256`.
- `tests/`: cenários em sysroot simulado (`test_otg_debug.py`), regras do App
  Installer (`app_zip_test.py`), atualização segura sobre instalação existente
  (`update_zip_test.py`), leitor real C++ do commit fixado
  (`app_installer_real_test.py`), consistência de versão (`check_version.py`).
- `.github/workflows/ci.yml`: CI com `make check-syntax check-version test` e
  `make test-zip`.

## Invariantes

- Licença `GPL-2.0-only`; `LICENSE` na raiz, em `app/glos-otg-debug/LICENSE` e
  dentro do zip. Avisos SPDX/copyright nos scripts/testes.
- Scripts POSIX `sh`/BusyBox ash, sem bashismos, sem Python no console e **sem
  depender de `timeout`** (o BusyBox do goodluckOS não tem esse applet). O
  watchdog de `run_t` em `run.sh` usa processo em segundo plano + stop file +
  TERM/KILL.
- Saída gerada é ASCII (sem acentos) para o console do R36S e editores simples;
  o README pode usar acentuação.
- O app roda como `player`; a única ação privilegiada é
  `doas /usr/local/bin/usb-mode.sh <modo>` (mesma permissão do System Settings).
  Não alterar kernel, DT, configfs diretamente nem arquivos do sistema.
- Coleta é somente-leitura. Escrita apenas em `OUT_ROOT` (padrão
  `HOME/glos-otg-debug`) e no temporário `.work/session-$$`, removido no fim.
- O teste ativo sempre tenta restaurar o modo inicial; `INT/TERM/HUP` disparam
  restauração curta de melhor esforço. Falha de restauração vira
  `RESTAURACAO_FALHOU` P1 no relatório.
- `latest.txt`, `issue.md` e `history/otg-debug-*.txt` (últimos 20) ficam em
  `OUT_ROOT`, fora da pasta do app, para transferência pelo leitor de cartão SD.
  Nada é enviado pela rede.
- Padrão do zip: `glos-otg-debug/` com `app.puppy`, `icon.png`, `LICENSE`,
  `run.sh`, `collect.sh`, `analyze.sh`, `issue.sh`, `LEIA-ME.txt`, `README.md`;
  sem zip64, senha, links, `..`, lixo macOS ou nomes inválidos para FAT.
- Códigos de diagnóstico e textos PT/EN ficam em `analyze.sh`; o `issue.sh` só
  traduz o ambiente e monta o template. Evitar lógica de causa duplicada.
- `find_tool` em `collect.sh`: comandos externos (`ip`, `dmesg`, `ps`,
  `netstat`, `lsmod`) são resolvidos para caminho absoluto antes de executar;
  isso evita que um BusyBox `standalone` ignore o PATH (usado nos testes).
- `/dev/ffs-mtp` é montado por root com modo padrão `0500`; o app roda como
  `player`, então não consegue listar `ep0..ep3`. `collect.sh` grava
  `ffs_visible=0` e `analyze.sh` não pode transformar isso em
  `FUNCTIONFS_INCOMPLETO`: valide mount, umtprd e UDC nesse caso.
- Ordem dos snapshots: `00-inicial`, `10-<outro-modo>`, `20-restaurado`.
  `TROCA_FALHOU` é marcado por `tentativa_falhou` e não conta como causa do
  modo. `REAPLICAR_*` tem prioridade sobre P1 do modo quando o primeiro snapshot
  falhou mas um posterior passou.

## Comandos

- `make test`: cenários completos em sysroot simulado, nas variantes `dash` e
  BusyBox (quando `busybox` está no PATH).
- `make check-syntax`: `dash -n` + `busybox sh -n` nos quatro scripts.
- `make check-version`: versão igual em `run.sh`, `app.puppy`, `README.md`,
  `CHANGELOG.md`.
- `make test-zip`: gera os pacotes, roda regras estritas nos dois, valida a
  atualização preservando `data/` e o leitor real C++ do App Installer
  (commit fixado; baixa o arquivo ou use
  `INSTALLER_SRC=/caminho/app-installer.cpp`).
- `make verify-all`: sintaxe + versão + cenários + pacote/leitor real.

## Âncora do App Installer (PR #103 na main)

- PR: `https://github.com/CodeZombie/goodluckOS/pull/103`
- Commit fixado: `078c829924f59c08a37246c48005c432fcc035b1`
- Arquivo: `rootfs/package/app-installer/app-installer.cpp`
- SHA-256: `b609a769820bfb6b209fa1940bf7c79e8af4babf1110c903df3de7302c7c3b46`
- Regras replicadas em `tests/app_zip_test.py`; se o arquivo mudar, revisar o
  diff antes de atualizar a âncora nos dois testes e aqui.

## Pendências e limites conhecidos

- **Não testado em R36S físico.** Validado em sysroot simulado (dash + BusyBox)
  e no leitor real do App Installer. Ainda sem prova em hardware: tela do App
  Installer/launcher, terminal `tty1` com o app, chamada `doas usb-mode.sh`
  real, permissões de `/sys`/`/tmp` como `player`, `dmesg` real e o
  comportamento em uma unidade com divergência de hardware.
- O R36S não vê o host; o diagnóstico do dispositivo não substitui a checklist
  do PC no `issue.md`.
- Se o teste ativo for interrompido (START+SELECT, queda de energia), o modo
  pode ficar no estado intermediário; reaplique em System Settings > USB.

## Portão de revisão

Antes de entregar ou publicar release:

1. Rodar `make verify-all` (sem teste vermelho/pulado sem justificativa).
2. Pedir revisão independente ao Seer (segurança/limpeza, Bash/POSIX, caminhos
   de erro, coerência do diagnóstico e das instruções); corrigir e repetir.
3. Registrar em `REVISAO.md` o que foi verificado, o que não foi e o retorno do
   dono no R36S físico quando houver. Rodar a skill `mattpocock-retro`.
4. Publicar a release com `dist/glos-otg-debug.zip` e `.sha256`; manter o
   commit da release igual ao da `main` (tag + main no mesmo commit) e anotar a
   pendência de validação física.

## Versão e release

Arquivos com a versão: `app/glos-otg-debug/run.sh` (`APP_VERSION`),
`app/glos-otg-debug/app.puppy` (`VERSION`), `README.md` e `CHANGELOG.md`.
Ao subir a versão, atualizar os quatro + changelog, rodar `make verify-all`,
commitar, criar tag `vX.Y.Z`, empurrar `main` e a tag e anexar na release
`glos-otg-debug.zip` e `glos-otg-debug.zip.sha256`.
