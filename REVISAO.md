# REVISAO.md - glos-otg-debug 1.0.0

Data: 2026-12-31

## O que foi entregue

App de terminal instalável pelo App Installer do goodluckOS para diagnosticar
MTP e rede USB via OTG no R36S (GA36-MB, A23/A33). Quatro scripts POSIX:

- `run.sh`: espera inicial, snapshots, teste ativo via `doas usb-mode.sh`,
  restauração, watchdog em shell puro, relatório e histórico;
- `collect.sh`: coleta somente-leitura de DT/PMIC/reguladores/power supply, UDC,
  configfs, FunctionFS/umtprd, `usb0`, `udhcpd`/Dropbear, scripts e logs;
- `analyze.sh`: regras de causa (VBUS, enumeração, UDC ausente, fallback serial,
  daemons/serviços, reaplicação) e priorização P1/P2/P3;
- `issue.sh`: template de issue em inglês com ambiente, achados, matriz e
  checklist do host.

Pacote `dist/glos-otg-debug.zip` (pasta `glos-otg-debug/` com 9 arquivos),
validado pelo leitor real do App Installer do goodluckOS (commit fixado
`078c829924f59c08a37246c48005c432fcc035b1`). SHA-256 do zip: 
`c8e60c1b2551a225b87318b08128c90a630d35d69fd7ce02a07ed3791124ca4b`.

## Verificações executadas (evidência local)

- `make verify-all`:
  - `dash -n` + `busybox sh -n` nos quatro scripts: ok;
  - `tests/check_version.py`: versão 1.0.0 consistente em 4 arquivos;
  - `tests/test_otg_debug.py`: 14 cenários em sysroot simulado, nas variantes
    `dash` e BusyBox, todos ok (MTP/rede saudáveis, UDC ausente, sem VBUS, VBUS
    sem enumeração, fallback serial, falhas de umtprd/FunctionFS, falhas de
    interface/IP/udhcpd/dropbear/SSH/NCM, goodluckOS antigo, troca ativa nos
    dois sentidos, falha de troca, falha de restauração, reaplicação que
    resolve, passivo);
  - `tests/app_zip_test.py`: zip estrito, CRC, conteúdo idêntico ao repositório,
    permissões, ícone 48×48, instalação simulada em `HOME/apps/glos-otg-debug`,
    `sh run.sh --help`: ok;
  - `tests/app_installer_real_test.py`: leitor C++ real aceitou o pacote e
    recusou cópia com CRC corrompido: ok.
- Conferido no código do goodluckOS (clone raso da `main` em 2026-12-31) que
  `CONFIG_TIMEOUT` do BusyBox está desligado; por isso o watchdog de `run_t`
  não usa `timeout` externo. Também conferido que `CONFIG_IP`, `NETSTAT`, `PS`,
  `DMESG`, `LSMOD` e `find -maxdepth` estão habilitados.
- `CONFIG_FEATURE_PREFER_APPLETS` está desligado no goodluckOS; a resolução
  explícita de caminho em `find_tool` é defesa extra e necessária para os testes
  com o BusyBox standalone da máquina de desenvolvimento.

## Revisão independente (Seer)

Pendente: revisão solicitada ao Seer antes da publicação da release. Este
arquivo será atualizado com os achados e correções.

## Não verificado em hardware real (pendência explícita)

- Instalação pela tela do App Installer e abertura pela linha Apps do launcher
  em um R36S físico.
- Execução do app em `tty1` via `appctl`/`cage`, incluindo cores/rolagem e a
  contagem final.
- `doas /usr/local/bin/usb-mode.sh <modo>` como `player` dentro do cgroup do app
  e restauração após troca real do gadget (com o `usb-mode.sh` real, que pode
  levar alguns segundos no unbind).
- Permissões reais de `/sys/class/udc`, `/sys/class/net`, `/sys/kernel/config`,
  `/dev/ffs-mtp`, `/tmp/usb-gadget.log`, `/tmp/umtprd.log` e `/var/log/messages`
  para o usuário `player`; leitura de `dmesg` como `player`.
- Comportamento em unidade com divergência de hardware (PMIC/SoC/OTG/cabo) e
  utilidade prática dos códigos de diagnóstico nesse cenário.
- Riscos aceitos: o teste ativo troca o modo USB duas vezes e depende de
  `usb-mode.sh`; se o processo for morto com SIGKILL ou faltar energia no meio,
  o modo pode ficar no estado intermediário (o app avisa para reaplicar em
  System Settings > USB). O `issue.md` é um rascunho local e não é enviado.

## Retorno no R36S físico

Pendente do dono: instalar `glos-otg-debug.zip` pelo App Installer, rodar com o
cabo OTG conectado ao PC e disponibilizar `latest.txt`/`issue.md` para confirmar
a causa (VBUS, enumeração, UDC, fallback serial, daemon/rede ou host).
