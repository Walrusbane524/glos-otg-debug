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
  daemons/serviços, carrier da rede, reaplicação) e priorização P1/P2/P3;
- `issue.sh`: template de issue em inglês com ambiente, achados, matriz e
  checklist do host.

Pacote `dist/glos-otg-debug.zip` (pasta `glos-otg-debug/` com 9 arquivos),
validado pelo leitor real do App Installer do goodluckOS (commit fixado
`078c829924f59c08a37246c48005c432fcc035b1`). SHA-256 do zip:
`31f8d21323ae8dbe1d0828e11783d3c204821c2327fcca6f54af20bdfdeaa29d`.

## Verificações executadas (evidência local)

- `make verify-all`:
  - `dash -n` + `busybox sh -n` nos quatro scripts: ok;
  - `tests/check_version.py`: versão 1.0.0 consistente em 4 arquivos;
  - `tests/test_otg_debug.py`: 16 cenários em sysroot simulado, nas variantes
    `dash` e BusyBox, todos ok (MTP/rede saudáveis, UDC ausente, sem VBUS, VBUS
    sem enumeração, fallback serial, falhas de umtprd/FunctionFS, falhas de
    interface/IP/udhcpd/dropbear/SSH/NCM, goodluckOS antigo, troca ativa nos
    dois sentidos, falha de troca, falha de restauração, reaplicação que
    resolve, passivo, `usb0` sem carrier e `power_supply` falso com "usb" no
    nome);
  - `tests/app_zip_test.py`: zip estrito, CRC, conteúdo idêntico ao repositório,
    permissões, ícone 48×48, instalação simulada em `HOME/apps/glos-otg-debug`,
    `sh run.sh --help`: ok;
  - `tests/app_installer_real_test.py`: leitor C++ real aceitou o pacote e
    recusou cópia com CRC corrompido: ok.
- Conferido no código do goodluckOS (clone raso da `main` em 2026-12-31) que
  `CONFIG_TIMEOUT` do BusyBox está desligado; por isso o watchdog de `run_t`
  não usa `timeout` externo. Também conferido que `CONFIG_IP`, `NETSTAT`, `PS`,
  `DMESG`, `LSMOD`, `NOHUP`, `SETSID` e `find -maxdepth` estão habilitados.
- `CONFIG_FEATURE_PREFER_APPLETS` está desligado no goodluckOS; a resolução
  explícita de caminho em `find_tool` é defesa extra e necessária para os testes
  com o BusyBox standalone da máquina de desenvolvimento.

## Revisão independente (Seer)

Solicitada antes da release; retorno em 2026-12-31: **sem achados bloqueantes**
(nenhum P1 de quebra), 1 P2 e 6 P3. Tratamento:

| Sev | Achado | Tratamento |
|---|---|---|
| P2 | Teste ativo via console serial USB (`ttyGS0`) ou SSH (`usb0`) derruba a própria conexão ao reiniciar o gadget, podendo deixar o modo intermediário | Documentado no `README.md`, `LEIA-ME.txt`, `--help` e nos achados de `analyze.sh`: nesses canais usar `--passive`, ou rodar destacado com `setsid ... nohup` e ler o log pelo cartão SD; o caminho recomendado é o launcher (`tty1`) |
| P3 | `REDE_OK` exige `dropbear` na porta 22 além da rede em si | Documentada a dependência no `README.md`, `LEIA-ME.txt` e no texto do achado; mudança futura de SSH exige ajuste em `analyze.sh` |
| P3 | Tempo documentado (30-40 s) menor que o real (~50-55 s) | Corrigido para 50-60 s no `README.md` e `LEIA-ME.txt`, com a composição das esperas e a nota de que START+SELECT encurta a espera final |
| P3 | `usb_online` pegava o primeiro `power_supply` com "usb" no nome ou tipo | `collect.sh` agora só aceita `type=USB` (com fallback apenas se `type` estiver vazio); cenário de teste com supply falso `aaa-usb-battery` adicionado |
| P3 | `support_usb_mode` ausente nos facts era rotulado como "usb-mode.sh ausente" | `run.sh` distingue fato ausente (`facts-incompletos`) de `0` (`no-usb-mode-script`); mensagem própria em `analyze.sh` |
| P3 | Fallback de saída em `$APP_DIR/data` poderia misturar log com dados do app preservados em update | Removido; fallback agora é `/tmp/glos-otg-debug-<uid>`, documentado no `README.md` |
| P3 | `usb0_carrier`/`usb0_admin_up` e `udhcpc_running` coletados sem uso | `carrier=0` com `usb0` up agora gera `REDE_SEM_CARRIER` P2 (antecipado antes de IP/serviços); `udhcpc_running` aparece no texto de `REDE_OK` quando ativo; novo cenário de teste para carrier=0 |

Confirmado OK pelo Seer (não é defeito): o App Installer não preserva `+x`,
mas o app não depende disso (`COMMAND=sh run.sh` e chamadas via `sh`);
`doas.conf` permite `usb-mode.sh`; cgroup/reparente do `usb-mode.sh` ok;
START+SELECT manda `SIGTERM` (restauração best-effort) e START+SELECT+FN manda
`SIGKILL` (sem restore), como a documentação promete; `WAIT_MTP=17` cobre o
fallback de 15 s do `S30usb-gadget`; applets usados existem no BusyBox do
goodluckOS e `PATH` do `player` inclui `/sbin:/usr/sbin`.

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
- Valores reais de `power_supply` (nome/type/online) no AXP223/A33, do carrier
  de `usb0` e dos serviços de rede no aparelho.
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
