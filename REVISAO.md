# REVISAO.md - glos-otg-debug 1.0.1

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

Pacotes em `dist/` (não versionados):
- `glos-otg-debug.zip` (instalação; pasta `glos-otg-debug/` com 9 arquivos) e
  `.sha256`;
- `update.zip` (mesmo conteúdo, sem `data/`, seguro para extrair sobre a
  instalação existente) e `.sha256`.

SHA-256 dos dois zips (idênticos):
`cca88f853a879d7e97402afd8212152b15021c374e9b4effc77a90ea3e7801dd`.
Os dois passam nas regras do App Installer do goodluckOS (commit fixado
`078c829924f59c08a37246c48005c432fcc035b1`), inclusive no leitor C++ real.
O zip é reproduzível: `scripts/package.sh` fixa mtime (2026-12-31 00:00 UTC) e
ordem dos arquivos, então builds repetidos geram o mesmo SHA-256. Não há
binário separado: o app é somente shell/arquivos de texto; `LICENSE`
(GPL-2.0-only) vai na raiz do repo, dentro do zip e como anexo da release.

## Versão 1.0.1 (correção a partir do primeiro log em R36S físico)

O dono instalou e executou a 1.0.0 em um R36S real (GA36-MB A33, AXP223) e
enviou o `latest.txt`. Achados do log:

- `axp20x-usb` com `online=0 present=0` nos três snapshots; UDC
  `musb-hdrc.2.auto` em `not attached`; MUSB em `b_idle` com `SessEnd`;
  `dmesg` com `VBUS_ERROR` durante o boot. Nenhum VBUS do PC chegou à OTG.
- Gadget MTP, `umtprd`, script NCM, `udhcpd`, `udhcpc` e `dropbear` presentes e
  funcionando; a troca ativa `mtp -> network -> mtp` via `doas usb-mode.sh`
  retornou `rc=0` nos dois sentidos. O problema observado não é dos scripts de
  MTP/rede.
- Falso positivo do app: `/dev/ffs-mtp` é montado por root com modo `0500`
  (padrão do FunctionFS), então como `player` o app não enxerga `ep0..ep3` e
  acusou `FUNCTIONFS_INCOMPLETO` P1 indevidamente.

Correções da 1.0.1:
- `collect.sh` registra `ffs_visible=1/0` (permissão de leitura/execução do
  diretório FunctionFS); `analyze.sh` só acusa `FUNCTIONFS_INCOMPLETO` quando o
  diretório é acessível e falta o mount ou `ep1`. Com endpoints ocultos, valida
  mount + `umtprd` + UDC e anota a limitação no snapshot; como root continua
  conferindo os endpoints.
- `SEM_VBUS` agora orienta usar cabo USB-A para USB-C de dados no GA36-MB/R36S
  (cabo USB-C para USB-C costuma não entregar VBUS nessa placa; relatos nos
  issues #128 e #160 do goodluckOS), além de conferir cabo/porta/PC.
- `package.sh` gera também `update.zip` + `.sha256` (mesmo conteúdo, sem
  `data/`; a preservação de dados vem da extração não-destrutiva);
  `update_zip_test.py` valida que não há `data/` no pacote, que extrair sobre
  uma instalação existente preserva `data/`, que o pacote contém a versão do
  repositório (`VERSION`/`APP_VERSION` = 1.0.1) e que `run.sh --help` funciona.
- Novo cenário de teste com `/dev/ffs-mtp` sem permissão (17 cenários).

## Verificações executadas (evidência local)

- `make verify-all` (commit da `main` da 1.0.1):
  - `dash -n` + `busybox sh -n` nos quatro scripts: ok;
  - `tests/check_version.py`: versão 1.0.1 consistente em 4 arquivos;
  - `tests/test_otg_debug.py`: 17 cenários em sysroot simulado, nas variantes
    `dash` e BusyBox, todos ok; inclui `usb0` sem carrier, `power_supply` falso
    com "usb" no nome e FunctionFS sem permissão para `player`;
  - `tests/app_zip_test.py`: regras estritas, CRC, conteúdo idêntico ao
    repositório, permissões, ícone 48×48, instalação simulada, `--help`: ok
    para `glos-otg-debug.zip` e `update.zip`;
  - `tests/update_zip_test.py`: atualização sobre instalação com `data/`
    preservado e versão 1.0.1: ok;
  - `tests/app_installer_real_test.py`: leitor C++ real aceitou
    `glos-otg-debug.zip` e `update.zip` e recusou cópia com CRC corrompido: ok;
  - `scripts/package.sh` rodado duas vezes gerou o mesmo SHA-256 (zip
    reproduzível).
- Conferido no código do goodluckOS (clone raso da `main` em 2026-12-31) que
  `CONFIG_TIMEOUT` do BusyBox está desligado; por isso o watchdog de `run_t`
  não usa `timeout` externo. Também conferido que `CONFIG_IP`, `NETSTAT`, `PS`,
  `DMESG`, `LSMOD`, `NOHUP`, `SETSID` e `find -maxdepth` estão habilitados.
- `CONFIG_FEATURE_PREFER_APPLETS` está desligado no goodluckOS; a resolução
  explícita de caminho em `find_tool` é defesa extra e necessária para os testes
  com o BusyBox standalone da máquina de desenvolvimento.
- O issue #297 do goodluckOS (aberto em 2026-12-31) relata OTG parado na
  0.2.1 em A33 GA36-MB; o log recebido é consistente com ausência de VBUS.
  `os-release` do goodluckOS 0.2.1 ainda diz `0.0.1` no repositório oficial.

## Revisão independente (Seer)

### 1.0.0 (concluída em 2026-12-31)

Sem achados bloqueantes (nenhum P1 de quebra); 1 P2 + 6 P3 tratados e
registrados no commit `6d0c0b9`: aviso de que o teste ativo derruba SSH/console
serial USB, dependência do dropbear em `REDE_OK`, tempos 50–60 s, seleção
estrita de `usb_online` (`type=USB`), distinção de `support_usb_mode` ausente,
fallback de saída fora da pasta do app, `REDE_SEM_CARRIER` P2 e uso de
`udhcpc` no texto.

### 1.0.1 (concluída em 2026-12-31)

Sem achados bloqueantes (0 P1, 0 P2); 5 P3 menores. Tratamento:

| Sev | Achado | Tratamento |
|---|---|---|
| P3 | `ffs_visible` exigia `-r` e `-x`; para `-e` nos endpoints basta `-x` (busca) | `collect.sh` agora usa apenas `-x` no diretório FunctionFS; um diretório pesquisável mas não listável continua verificável |
| P3 | Como `player` no mount `0500`, `FUNCTIONFS_INCOMPLETO` só é alcançável como root | Limitação inerente documentada no `README.md`, `LEIA-ME.txt` e `REVISAO.md`; troca evita o falso P1 |
| P3 | `update.zip` é cópia byte-a-byte do zip de instalação | Aceito pelo requisito ("mesmo conteúdo, sem `data/`"); `update_zip_test.py` valida a extração preservando `data/`, e o leitor real é rodado nos dois pacotes |
| P3 | `update_zip_test.py` lia a versão do próprio zip (tautológico) | Agora compara `VERSION`/`APP_VERSION` do zip com `app/glos-otg-debug/app.puppy` do repositório (1.0.1) e `check_version.py` segue validando os 4 arquivos |
| P3 | SHA do zip não era reproduzível (mtime embutido pelo `zip -r`) | `package.sh` fixa mtime e ordem dos arquivos; dois builds produziram o mesmo SHA-256 (`cca88f85...`) |

## Não verificado em hardware real (pendência explícita)

- Validação da 1.0.1 no R36S físico: reinstalar/atualizar pelo App Installer,
  confirmar que o falso `FUNCTIONFS_INCOMPLETO` sumiu e que o relatório aponta
  apenas `SEM_VBUS` enquanto não houver VBUS.
- Confirmar VBUS e enumeração com cabo USB-A–USB-C de dados em PC ligado
  (outro cabo/porta/PC) e, se possível, teste de FEL sem cartão no mesmo cabo
  para separar cabo/hardware de regressão do goodluckOS (issue #297).
- `doas /usr/local/bin/usb-mode.sh` como `player` já funcionou no aparelho
  real (os dois sentidos, `rc=0`), mas a enumeração real MTP/rede após VBUS
  continua não observada.
- Permissões reais de `/sys/class/udc`, `/sys/class/net`, `/sys/kernel/config`,
  `/tmp/usb-gadget.log`, `/tmp/umtprd.log` e `/var/log/messages` para `player`
  (o log real mostrou leitura de logs e dmesg funcionando para diagnóstico).
- Comportamento em unidade com divergência de hardware (PMIC/SoC/OTG/cabo) e
  utilidade prática dos códigos de diagnóstico nesse cenário.
- Riscos aceitos: o teste ativo troca o modo USB duas vezes e depende de
  `usb-mode.sh`; se o processo for morto com SIGKILL ou faltar energia no meio,
  o modo pode ficar no estado intermediário (o app avisa para reaplicar em
  System Settings > USB). O `issue.md` é um rascunho local e não é enviado.

## Retorno no R36S físico

Recebido em 2026-12-31: execução da 1.0.0 no R36S GA36-MB A33, via launcher;
log mostra ausência total de VBUS (`SEM_VBUS`) e revelou o falso positivo de
FunctionFS corrigido na 1.0.1. Próximo retorno necessário: log da 1.0.1 com
cabo USB-A–USB-C de dados em PC ligado, para confirmar a causa (cabo/porta,
VBUS/PMIC ou regressão do goodluckOS).
