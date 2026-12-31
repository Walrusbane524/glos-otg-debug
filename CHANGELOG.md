# Changelog

## 1.0.2 - 2026-12-31

- Novo diagnostico `MUSB_MODO_HOST` (P1): detecta pelo log do kernel
  (`MUSB HDRC host driver` / `VBUS_ERROR in a_wait_vrise`) que o controlador
  OTG subiu em modo host. Nesse estado o UDC fica `not attached` e o gadget
  MTP/rede nunca anexa, mesmo com VBUS presente. O relatorio indica a causa
  provavel no GA36-MB A33: falta no DT (`ga36mb-a33.dtsi`) configurar PH8
  (`usb0_id_det-gpios`) como `gpio_in` com `bias-pull-up`, como existe no
  `ga36mb-a23.dtsi`; o `issue.md` inclui a evidencia do log.
- Diagnosticado no segundo log real (R36S GA36-MB A33, app 1.0.1): VBUS
  presente (`online=1 present=1`) e bateria carregando, mas MUSB em modo host
  desde o boot, UDC `not attached` e fallback serial-only apos 15 s. O teste
  ativo `mtp -> network -> mtp` funcionou (`rc=0`); nao e falha de cabo.
- Corrige o registro da 1.0.1: o primeiro log real tambem mostrava MUSB em
  modo host (`MUSB HDRC host driver` e `VBUS_ERROR in a_wait_vrise`), nao
  `b_idle`/`SessEnd`.
- Tres novos cenarios de teste (20 no total): MUSB host com VBUS, MUSB host
  com fallback serial (causa raiz antes do fallback) e texto de modelo nao fixo
  no A33 (A23 nao recebe atribuicao errada ao A33); deteccao de MUSB host no
  log inteiro (nao so na cauda) e case-insensitive.

## 1.0.1 - 2026-12-31

- Corrige falso positivo `FUNCTIONFS_INCOMPLETO` quando o app roda como
  `player`: o FunctionFS e montado por root em modo `0500`, entao os endpoints
  `/dev/ffs-mtp/ep*` nao sao visiveis ao usuario. O app registra
  `ffs_visible=0` e passa a validar apenas mount, `umtprd` e UDC nesse caso.
- `SEM_VBUS` agora orienta a usar cabo USB-A para USB-C de dados no
  GA36-MB/R36S, onde cabo USB-C para USB-C costuma nao entregar VBUS.
- Novo cenario de teste com `/dev/ffs-mtp` sem permissao (17 cenarios).
- Diagnosticado em log real de R36S A33: sem VBUS, UDC `not attached`, MUSB em
  modo host (`MUSB HDRC host driver`, `VBUS_ERROR in a_wait_vrise`);
  `umtprd`, script MTP, `udhcpd` e `dropbear` presentes.

## 1.0.0 - 2026-12-31

- Primeira versão do **OTG Debug** para goodluckOS/R36S (GA36-MB), instalável
  pelo App Installer.
- Coleta somente-leitura do caminho OTG: device tree/PMIC, reguladores,
  `power_supply`, UDC, gadget configfs, FunctionFS/umtprd, `usb0`, `udhcpd`,
  Dropbear, scripts do goodluckOS e logs (`/tmp/usb-gadget.log`,
  `/tmp/umtprd.log`, `/var/log/messages`, `dmesg` quando permitido).
- Teste ativo dos dois modos com `doas usb-mode.sh`, com watchdog POSIX,
  snapshots antes/depois e restauração do modo inicial (inclusive em
  `INT/TERM/HUP`, com melhor esforço).
- Diagnóstico priorizado em português (P1/P2/P3), com hipóteses para VBUS,
  enumeração, UDC ausente, fallback serial, daemons e serviços de rede.
- Relatórios em `HOME/glos-otg-debug/`: `latest.txt`, `issue.md` em inglês e
  histórico dos últimos 20 logs; nenhum envio de rede.
- Pacote `glos-otg-debug.zip` validado pelas regras e pelo leitor real do App
  Installer do goodluckOS (commit `078c829`).
- Após revisão independente: diagnóstico de `usb0` sem carrier
  (`REDE_SEM_CARRIER`, P2), seleção mais estrita de `usb_online` com múltiplos
  `power_supply`, fallback de saída fora da pasta do app, aviso de que o teste
  ativo derruba SSH/console serial USB e textos de tempo/`REDE_OK` corrigidos.
