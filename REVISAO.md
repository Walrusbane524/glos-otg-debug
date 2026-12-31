# REVISAO.md - glos-otg-debug 1.0.2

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
`a954ab77daabe47cde33355396f531767e4a26a9bfb4fae6e67110e7c7e53a7c`.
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

## Versão 1.0.2 (causa raiz a partir do segundo log em R36S físico)

O dono executou a 1.0.1 no mesmo R36S GA36-MB A33, com cabo USB-A para USB-C de
dados em PC ligado, e enviou novo `latest.txt` em 2026-12-31. Achados:

- VBUS agora presente: `axp20x-usb online=1 present=1` nos três snapshots;
  bateria em `Charging`. O cabo entrega energia.
- Scripts e troca ativa continuam funcionando: `umtprd` iniciou, a troca
  `mtp -> network -> mtp` via `doas usb-mode.sh` retornou `rc=0`; no modo rede
  `usb0` existe (`admin_up=1`), mas `operstate=down carrier=0`. O fallback
  serial-only ocorreu 15 s após o MTP não enumerar (consequência).
- Causa raiz: o MUSB subiu em **modo host** desde o boot — `MUSB HDRC host
  driver`, barramento `usb1` registrado, `VBUS_ERROR in a_wait_vrise` em
  4,65–5,11 s — e o UDC `musb-hdrc.2.auto` ficou `not attached` nos três
  snapshots. O gadget nunca anexa porque o controlador está no papel host.
- Correção do registro da 1.0.1: o primeiro log também já mostrava MUSB em modo
  host com `MUSB HDRC host driver` e `VBUS_ERROR in a_wait_vrise`; a descrição
  `b_idle`/`SessEnd` estava errada.
- Evidência no goodluckOS (clone raso da `main` ce36b90, 2026-12-30):
  - `kernel/Dockerfile` usa Linux `v7.2.9` + `sunxi_defconfig` com
    `CONFIG_USB_MUSB_DUAL_ROLE`; `kernel/dts/ga36mb.dtsi` (compartilhado) define
    `dr_mode = "otg"` e `usb0_id_det-gpios = <&pio 7 8 GPIO_ACTIVE_HIGH>` (PH8).
  - `kernel/dts/ga36mb-a23.dtsi` define `usb0_id_det_pin` (PH8, `gpio_in`,
    `bias-pull-up`), `pinctrl-names/pinctrl-0` em `&usbphy`,
    `x-powers,drive-vbus-en` em `&axp22x` e `usb0_vbus-supply = <&reg_drivevbus>`.
  - `kernel/dts/ga36mb-a33.dtsi` não tem o pinctrl/bias do PH8 nem o
    `usb0_vbus-supply`. O PR #115 (fix de USB do A23, testado em A23 Xeno com
    cabo USB-A–USB-C) declara que o fix foi só no A23 e os DTBs do A33 não
    mudaram; a `main` atual segue assim.
  - Em `drivers/phy/allwinner/phy-sun4i-usb.c` do mainline: com `dr_mode=otg` e
    `id_det_gpio`, `id_det=0` (GPIO lido baixo) → host (`EXTCON_USB_HOST=!id_det`,
    PHY roteado para EHCI/OHCI); `id_det=1` → periférico/MUSB. PH8 é lido como
    GPIO de entrada sem bias automático; sem `bias-pull-up` no A33 o pino fica
    baixo e o MUSB permanece host mesmo com VBUS.
  - Issue `CodeZombie/goodluckOS#297` (aberta em 2026-12-31, sem respostas)
    relata OTG parado na 0.2.1 em A33 GA36-MB.

Mudanças da 1.0.2:
- `collect.sh`: registra `musb_host_log` e `musb_host_evidence` a partir de
  `/var/log/messages` e `dmesg` (`MUSB HDRC host driver` /
  `VBUS_ERROR in a_wait_vrise`).
- `analyze.sh`: emite `MUSB_MODO_HOST` (P1) quando há evidência de host, nenhum
  snapshot OK e UDC presente; suprime `VBUS_SEM_ENUMERACAO`/`MTP_NAO_ENUMERA`
  genéricos, anota os snapshots `NAO_ENUMERADO` com "MUSB em modo host
  (ID/PH8)" e indica que `MTP_FALLBACK_SERIAL` é consequência. O texto aponta
  a causa provável no `ga36mb-a33.dtsi` (PH8 sem `bias-pull-up`) e usa o
  `ga36mb-a23.dtsi` como referência.
- `issue.sh`: inclui `MUSB host-mode evidence in kernel log` no ambiente.
- Três novos cenários de teste (20 no total): MUSB host com VBUS, MUSB host
  com fallback serial (causa raiz antes do fallback) e texto de modelo não
  fixo no A33 (A23 não recebe atribuição errada).
- Versão/docs atualizados para 1.0.2.

Correção sugerida para o goodluckOS (não aplicada no repositório upstream;
aguarda issue/PR com o retorno do dono). Em `kernel/dts/ga36mb-a33.dtsi`:

```dts
&pio {
    usb0_id_det_pin: usb0-id-det-pin {
        pins = "PH8";
        function = "gpio_in";
        bias-pull-up;
    };
};

&usbphy {
    pinctrl-names = "default";
    pinctrl-0 = <&usb0_id_det_pin>;
};
```

Para o modo gadget (MTP/rede) o pinctrl do ID é o mínimo. Se também quiser
modo host OTG funcional no A33, espelhar do A23 `x-powers,drive-vbus-en` em
`&axp22x` e `usb0_vbus-supply = <&reg_drivevbus>` em `&usbphy` (sem o
`drive-vbus-en` o PHY adia o probe para sempre, como documentado no PR #115).

## Verificações executadas (evidência local)

- `make verify-all` (1.0.2):
  - `dash -n` + `busybox sh -n` nos quatro scripts: ok;
  - `tests/check_version.py`: versão 1.0.2 consistente em 4 arquivos;
  - `tests/test_otg_debug.py`: 20 cenários em sysroot simulado, nas variantes
    `dash` e BusyBox, todos ok; inclui MUSB em modo host com VBUS, com fallback
    serial e em placa A23 (texto não fixo no A33), `usb0` sem carrier,
    `power_supply` falso com "usb" no nome e FunctionFS sem permissão para `player`;
  - `tests/app_zip_test.py`: regras estritas, CRC, conteúdo idêntico ao
    repositório, permissões, ícone 48×48, instalação simulada, `--help`: ok
    para `glos-otg-debug.zip` e `update.zip` (40.681 bytes cada);
  - `tests/update_zip_test.py`: atualização sobre instalação com `data/`
    preservado e versão 1.0.2: ok;
  - `tests/app_installer_real_test.py`: leitor C++ real aceitou
    `glos-otg-debug.zip` e `update.zip` e recusou cópia com CRC corrompido: ok;
  - `scripts/package.sh`: zips reproduzíveis; SHA-256 idêntico
    `a954ab77daabe47cde33355396f531767e4a26a9bfb4fae6e67110e7c7e53a7c`.
- Conferido no código do goodluckOS (clone raso da `main` em 2026-12-31) que
  `CONFIG_TIMEOUT` do BusyBox está desligado; por isso o watchdog de `run_t`
  não usa `timeout` externo. Também conferido que `CONFIG_IP`, `NETSTAT`, `PS`,
  `DMESG`, `LSMOD`, `NOHUP`, `SETSID` e `find -maxdepth` estão habilitados.
- `CONFIG_FEATURE_PREFER_APPLETS` está desligado no goodluckOS; a resolução
  explícita de caminho em `find_tool` é defesa extra e necessária para os testes
  com o BusyBox standalone da máquina de desenvolvimento.
- O issue #297 do goodluckOS (aberto em 2026-12-31) relata OTG parado na
  0.2.1 em A33 GA36-MB; os dois logs recebidos são consistentes com o MUSB em
  modo host (o segundo com VBUS presente).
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

### 1.0.2 (concluída em 2026-12-31)

Sem achados bloqueantes (0 P1); 1 P2 + 3 P3 tratados:

| Sev | Achado | Tratamento |
|---|---|---|
| P2 | Texto A33/PH8 no `analyze.sh` era incondicional; uma placa A23 ou outra com MUSB host receberia atribuição errada ao A33 | O achado agora usa `model`/`compatible` coletados: no A33 (compatible/model com `a33`) diz "causa provável" e aponta `ga36mb-a33.dtsi`; em outra placa informa o modelo real, cita o caso conhecido do A33 e pede conferir o pino de ID no DTS da placa. Teste novo com A23 garante que não atribui ao A33. |
| P3 | Detecção de `musb_host_log` olhava só a cauda (100 linhas de `/var/log/messages`, 120 do dmesg filtrado); a linha de boot poderia sair do ring | `collect.sh` usa `grep -Eiq` no `/var/log/messages` inteiro e no dmesg completo (antes do filtro) para o flag e a evidência. |
| P3 | `issue.sh` imprimia a evidência crua com `<SessEnd>` na linha do achado EN, onde o Markdown pode engolir `<...>` como tag | O achado EN remete à seção Environment (que já cita a evidência entre backticks); teste novo verifica que a linha `[P1] MUSB_MODO_HOST` não contém `<SessEnd>`. |
| P3 | Busca de `MUSB HDRC host driver`/`VBUS_ERROR in a_wait_vrise` era case-sensitive | Todas as buscas agora usam `grep -Ei` (case-insensitive). |

## Não verificado em hardware real (pendência explícita)

- Validação pós-patch no R36S físico: o dono relatou em 2026-12-31 que, após
  aplicar o patch do DTS do A33 (PH8 com `bias-pull-up`) e gravar o boot
  image, tanto o MTP quanto o SSH pela rede USB (`usb0`, modo network)
  passaram a funcionar. Falta anexar o `latest.txt` pós-patch (`MTP_OK` /
  `REDE_OK`) e, se possível, repetir em outra unidade/revisão A33.
- Confirmar também FEL sem cartão no mesmo cabo USB-A–USB-C (se aparece
  `1f3a:efe8` no `lsusb`) e testar outra porta/cabo/PC se necessário.
- `doas /usr/local/bin/usb-mode.sh` como `player` já funcionou no aparelho
  real (os dois sentidos, `rc=0`), e a 1.0.1 já rodou no R36S físico; a
  enumeração real MTP/rede após VBUS continua não observada.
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

Recebido em 2026-12-31 (1.0.0): execução no R36S GA36-MB A33, via launcher;
log mostrou ausência total de VBUS (`SEM_VBUS`) e revelou o falso positivo de
FunctionFS corrigido na 1.0.1. O log já indicava MUSB em modo host.

Recebido em 2026-12-31 (1.0.1): mesmo R36S GA36-MB A33 com cabo USB-A–USB-C de
dados em PC ligado; VBUS presente (`online=1 present=1`), troca ativa ok, mas
MUSB em modo host (`MUSB HDRC host driver`, `VBUS_ERROR in a_wait_vrise`) e UDC
`not attached` nos três snapshots, com fallback serial após 15 s. Causa
provável: PH8 (`usb0_id_det`) sem `bias-pull-up` no DTS do A33. Próximo passo:
corrigir o DTS no goodluckOS, testar a 1.0.2 no aparelho e confirmar a
enumeração.

Recebido em 2026-12-31 (1.0.2, antes do patch do DTS): o R36S GA36-MB A33
rodou a 1.0.2 e o relatório apontou `MUSB_MODO_HOST` como primeiro P1, com a
evidência `[2.731603] musb-hdrc musb-hdrc.2.auto: MUSB HDRC host driver` e a
causa provável no PH8/`ga36mb-a33.dtsi`; os três snapshots ficaram
`NAO_ENUMERADO` com a nota "MUSB em modo host (ID/PH8)", `vbus=1`, e
`MTP_FALLBACK_SERIAL` apareceu como consequência. A troca ativa
`mtp -> network -> mtp` retornou `rc=0`. O app 1.0.2 se comportou como
esperado; falta agora aplicar o patch no DTS do A33, reconstruir o boot image
e confirmar a enumeração.

Relatado em 2026-12-31 (pós-patch): depois de aplicar
`goodluckos-a33-id-pinctrl.patch` (PH8 como `gpio_in` com `bias-pull-up`) e
regravar o boot image no R36S GA36-MB A33, **MTP e SSH via cabo no modo
network funcionaram**. Isso confirma a causa raiz (pino de ID/PH8) e a
correção; o próximo `latest.txt` da 1.0.2 deve mostrar o UDC `configured` e
`MTP_OK`/`REDE_OK`. Pendências: anexar esse log e propor o patch upstream
(issue #297 / PR no goodluckOS).
