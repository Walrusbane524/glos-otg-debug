# Changelog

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
