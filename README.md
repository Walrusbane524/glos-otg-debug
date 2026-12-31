# goodluckOS OTG Debug

Aplicativo instalável pelo **App Installer** do goodluckOS para diagnosticar, no
R36S (placa GA36-MB, Allwinner A23/A33), por que o **MTP** e a **rede USB via
OTG** não funcionam. Ele coleta o estado do lado do console, testa os dois modos
com `usb-mode.sh`, gera um log de texto fácil de copiar pelo leitor de cartão SD
e monta um rascunho de issue em inglês para o goodluckOS.

Versão atual: **1.0.2**.

> **Escopo da validação:** os scripts são validados em um sistema simulado
> (`/sys`, `/proc`, `/etc`, logs e comandos falsos), com `dash` e com applets
> BusyBox, e o pacote é validado pelo leitor real do App Installer do goodluckOS
> (commit `078c829`). As versões 1.0.0 e 1.0.1 já rodaram em um R36S físico
> (GA36-MB A33), mas a enumeração USB ainda não foi observada nessa unidade:
> o segundo log real mostrou VBUS presente e o MUSB em modo host
> (`MUSB_MODO_HOST`). O diagnóstico aponta a causa provável a partir das
> evidências coletadas; a validação completa depende de corrigir o DT/kernel e
> observar o gadget chegar a `configured` no aparelho.

## Por que existe

O goodluckOS oferece, na porta OTG, um console serial + **MTP** (`umtprd` sobre
FunctionFS) ou um console serial + **rede USB NCM** (`usb0` em `192.168.36.1`,
`udhcpd` e Dropbear na porta 22). Os dois dependem do mesmo caminho de hardware
(PMIC/VBUS, controlador MUSB, PHY, pino de ID, D+/D-) e de scripts específicos
da placa. Em unidades com divergências de hardware (variações de PMIC, SoC A23
vs A33, ligação do OTG, cabo só-carga), um ou ambos falham sem deixar claro onde
está o problema.

O app coleta evidências desse caminho inteiro, exercita os dois modos e separa
falhas de dispositivo das que só podem ser vistas no PC.

## Instalação pelo App Installer

1. Baixe `glos-otg-debug.zip` na página de Releases.
2. Copie o zip (sem extrair) para a pasta `apps` da partição **HOME** do cartão
   SD do R36S.
3. No console, abra **System > App Installer**.
4. Na aba de zips, selecione `glos-otg-debug.zip` e confirme.
5. O app aparece na linha **Apps** do launcher como **OTG Debug**.

O pacote segue o formato do App Installer (`glos-otg-debug/app.puppy`,
`icon.png`, scripts e `LICENSE`), com uma única pasta e `app.puppy` em formato
INI. É só texto e shell; não precisa de binário ARM nem de bibliotecas extras.

### Gerar o zip a partir do código

```sh
make package        # gera dist/glos-otg-debug.zip, dist/update.zip e os .sha256
```

Requisitos: `zip`, `sha256sum`.

- `glos-otg-debug.zip` é o pacote de instalação do zero pelo App Installer.
- `update.zip` traz o mesmo conteúdo (nunca inclui `data/`) e pode ser extraído
  sobre uma instalação existente sem apagar arquivos locais; o teste
  `tests/update_zip_test.py` valida essa atualização.

## Como usar

1. **Antes de abrir o app**, conecte um cabo de dados da porta **OTG (USB-C)**
   do R36S a um PC ligado.
2. No launcher, abra **Apps > OTG Debug** (o app é de terminal e roda
   automaticamente; não precisa navegar).
3. O app espera 5 segundos para você conectar o cabo, coleta o estado inicial,
   troca para o outro modo, espera o PC enumerar, restaura o modo inicial e
   coleta de novo. Leva cerca de **50 a 60 segundos** no total (inclui 5 s
   iniciais, até 17 s em MTP, 6 s em rede e 20 s de contagem final).
4. Ao terminar, a tela mostra as principais causas, os snapshots e onde o log
   foi salvo. **START + SELECT** fecha o app imediatamente (e encurta a espera
   final); sem isso ele volta ao launcher sozinho após cerca de 20 segundos.

O ideal é rodar uma vez com o R36S em **Files (MTP)** e, se quiser, outra com
**Network** em *System Settings > USB*. O teste ativo em si já exercita os dois
modos e restaura o que estava selecionado.

### Onde está o log (para levar pelo leitor de cartão)

Tudo fica na partição HOME, fora da pasta do app:

```
/home/player/glos-otg-debug/
├── latest.txt          relatório + ações do teste + snapshots brutos
├── issue.md            rascunho de issue em inglês (para o goodluckOS)
└── history/
    └── otg-debug-AAAAMMDD-HHMMSS.txt   últimos 20 logs
```

Para transferir sem depender de MTP/rede: desligue o R36S, remova o cartão SD,
coloque no leitor do PC, abra a partição **HOME** e copie a pasta
`glos-otg-debug`. No Windows, `latest.txt` abre no Bloco de Notas.

## O que o diagnóstico responde

O relatório (`latest.txt`) traz uma lista priorizada:

- **P1** — causa provável ou bloqueio principal;
- **P2** — condição que limita o teste ou problema secundário;
- **P3 / OK** — algo que passou no lado do dispositivo (o PC ainda precisa ser
  conferido).

E uma tabela de snapshots, por exemplo:

```
00-inicial     alvo=mtp     resultado=NAO_ENUMERADO   udc=powered     gadget=mtp     vbus=1
10-network     alvo=network resultado=REDE_OK         udc=configured  gadget=network vbus=1
20-restaurado  alvo=mtp     resultado=NAO_ENUMERADO   udc=powered     gadget=mtp     vbus=1
```

Principais códigos e hipóteses:

| Código | O que significa |
|---|---|
| `SEM_VBUS` | Nenhum snapshot viu `usb_online=1`. Cabo só-carga, PC desligado, cabo USB-C–USB-C (o GA36-MB costuma não entregar VBUS nesse caso; use USB-A–USB-C de dados) ou detecção de VBUS (PMIC/OTG) divergente. |
| `MUSB_MODO_HOST` | O log do kernel mostra o MUSB em modo host (`MUSB HDRC host driver` / `VBUS_ERROR in a_wait_vrise`) e o UDC não chega a `configured` mesmo com VBUS. No GA36-MB A33 falta no DT (`ga36mb-a33.dtsi`) configurar PH8 (`usb0_id_det-gpios`) como `gpio_in` com `bias-pull-up`, como existe no `ga36mb-a23.dtsi`; o controlador trata o console como host e o gadget MTP/rede nunca anexa. Não é falha de cabo. |
| `VBUS_SEM_ENUMERACAO` | Há VBUS e o gadget foi vinculado, mas o UDC nunca chegou a `configured` (sem o MUSB em modo host). Suspeita: D+/D-, pino de ID, PHY USB ou cabo. |
| `UDC_AUSENTE` | `/sys/class/udc` vazio: o driver MUSB/PHY não probeou. Aponta para DT, PMIC/VBUS ou kernel; o trecho do `dmesg` aparece no relatório quando legível. |
| `MTP_FALLBACK_SERIAL` | O log do gadget indica que o goodluckOS desistiu do MTP após 15 s sem enumeração e ficou só com o console serial. Se `MUSB_MODO_HOST` aparecer antes, o fallback é consequência dele. |
| `MTP_NAO_CONFIGURADO` / `REDE_NAO_CONFIGURADA` | O gadget não tem `ffs.mtp` / `ncm.usb0`. |
| `GADGET_NAO_VINCULADO` | Gadget montado mas `UDC` vazio ou apontando para outro controlador. |
| `UMTPRD_PARADO` / `FUNCTIONFS_INCOMPLETO` | O daemon do MTP não está rodando, ou falta o mount/endpoints de FunctionFS. Quando `/dev/ffs-mtp` está montado sem permissão de leitura para `player` (modo padrão root-only do FunctionFS), os endpoints não são verificáveis e o app não acusa essa falha; o mount e o `umtprd` são checados. |
| `REDE_USB0_AUSENTE`, `REDE_USB0_DOWN`, `REDE_SEM_CARRIER`, `REDE_SEM_IP`, `REDE_UDHCPD_PARADO`, `REDE_DROPBEAR_PARADO`, `REDE_SSH_SEM_ESCUTA` | Falhas específicas da rede USB, na ordem em que o script as cria. `REDE_SEM_CARRIER` (P2) indica `usb0` up mas sem link com o host: o UDC enumerou, porém o PC não ativou o NCM (driver/cabo/porta). |
| `REAPLICAR_MTP` / `REAPLICAR_REDE` | O modo falhou no boot mas passou depois de reaplicar `usb-mode.sh`; sugere estado de boot/ordem de inicialização, não hardware. |
| `SISTEMA_ANTIGO` | O goodluckOS não tem os scripts atuais (`usb-mode.sh` / `S30usb-gadget` com MTP e NCM). |
| `RESTAURACAO_FALHOU` | O app não conseguiu voltar ao modo inicial; reaplique em *System Settings > USB*. |
| `TESTE_ATIVO_FALHOU` | A troca de modo via `usb-mode.sh` (doas) retornou erro ou não era permitida. |

Além disso, o log bruto inclui: modelo/compatible do device tree, PMIC,
reguladores, `power_supply`, UDC, árvore do configfs, processos, interfaces,
rotas, `/proc/net/*`, scripts e os logs `/tmp/usb-gadget.log`,
`/tmp/umtprd.log`, `/var/log/messages` e `dmesg` (quando permitido ao usuário
`player`).

### Checklist do lado do PC

O R36S não vê o outro lado do cabo. O `issue.md` inclui campos para você
preencher:

- cabo/adaptador usado (precisa ser cabo de dados; adaptador OTG se for o caso);
- Linux: `lsusb -t` e `dmesg -w` ao conectar — o gadget deve aparecer como
  `1d6b:0104` (Serial + MTP ou Serial + Network);
- Linux em modo rede: `ip -br addr` deve mostrar a interface USB do PC em
  `192.168.36.x`; teste `ping 192.168.36.1` e `ssh root@192.168.36.1`;
- Windows: Gerenciador de Dispositivos (MTP/Portable Device ou adaptador NCM);
- se já funcionou em outra versão do goodluckOS ou no firmware de fábrica.

## Propor uma issue no goodluckOS

1. Rode o app e copie a pasta `glos-otg-debug` do cartão.
2. Leia o `latest.txt`; confira se não há nada que você não queira publicar
   (o arquivo contém configuração de hardware e logs, **não** contém ROMs nem
   arquivos pessoais; o MAC do adaptador USB pode aparecer).
3. Abra o `issue.md`, preencha a checklist do PC e revise o texto em inglês.
4. Abra uma issue em <https://github.com/CodeZombie/goodluckOS/issues> e
   anexe o `latest.txt`.

O app **não envia nada pela rede**; o `issue.md` é só um rascunho local.

## Opções de linha de comando (console serial / SSH)

> **Atenção no console serial USB (`ttyGS0`) e no SSH por `usb0`:** o teste
> ativo chama `usb-mode.sh`, que reinicia o gadget e faz unbind do USB. A
> própria conexão de onde o app foi chamado cai no meio do teste (o `usb0` some
> ao trocar para MTP; o console serial some junto com o gadget). Nesses canais
> use `--passive`, que só lê o estado atual. Se precisar mesmo do teste ativo
> sem estar pelo launcher, rode destacado para não morrer com o SIGHUP e leia
> o resultado pelo cartão SD depois:
>
> ```sh
> setsid sh run.sh --no-wait >/tmp/otg-debug-run.log 2>&1 &
> ```
>
> O app trata `INT/TERM/HUP` com uma restauração curta de melhor esforço, mas
> a queda da conexão pode deixar o modo intermediário; se isso acontecer,
> reaplique em *System Settings > USB*. O caminho pretendido é abrir pelo
> launcher (`TERMINAL=1`, `tty1`), onde a tela não depende do USB.

Executando na pasta do app (ou via `sh /home/player/apps/glos-otg-debug/run.sh`):

```sh
sh run.sh                 # coleta + teste ativo dos dois modos + restauração
sh run.sh --passive       # só coleta o estado atual; não chama usb-mode.sh
sh run.sh --no-wait       # não espera no fim (bom para scripts)
sh run.sh --wait 30       # espera 30 s no fim
sh run.sh --out /caminho  # outra pasta de saída
sh run.sh --help
```

Variáveis equivalentes: `GLOS_OTG_END_WAIT`, `GLOS_OTG_SETUP_WAIT`,
`GLOS_OTG_WAIT_MTP` (padrão 17 s), `GLOS_OTG_WAIT_NET` (padrão 6 s),
`GLOS_OTG_OUT`. O teste ativo usa `doas /usr/local/bin/usb-mode.sh <modo>` como
o System Settings; se `doas` não permitir, o app registra a falha e continua com
o modo atual.

## Segurança e limites

- O app roda como `player`; a única ação com privilégio é chamar `usb-mode.sh`
  via `doas`, exatamente como o System Settings faz. Nada de kernel, DT ou
  arquivos do sistema é alterado.
- A troca de modo usa um watchdog em shell POSIX (o BusyBox do goodluckOS não
  tem o applet `timeout`), com `TERM` e depois `KILL`, para não travar se o
  `usb-mode.sh` pendurar.
- Ao terminar o teste ativo, o app tenta restaurar o modo inicial. Se você
  fechar no meio (START+SELECT) ou faltar energia, confira *System Settings >
  USB* e reaplique o modo desejado. O sinal `INT/TERM/HUP` dispara uma
  restauração curta de melhor esforço.
- O `dmesg` pode não ser legível como `player`; nesse caso o log registra a
  restrição e recomenda `/var/log/messages` ou o console serial.
- O resultado do lado do dispositivo não prova que o PC enumerou. `MTP_OK` /
  `REDE_OK` significam que o gadget chegou a `configured` e os serviços
  subiram; se o PC não vê, o problema restante é host/cabo/driver.
- `REDE_OK` é estrito como o goodluckOS atual: exige `usb0` com carrier, IP
  `192.168.36.1`, `udhcpd` rodando e `dropbear` escutando na porta 22. Se um
  build futuro remover ou mudar o SSH, o código de `analyze.sh` precisa
  acompanhar para não acusar `REDE_DROPBEAR_PARADO`/`REDE_SSH_SEM_ESCUTA`.
- Se `HOME` não for gravável, o app tenta `/tmp/glos-otg-debug-<uid>` em vez
  de gravar dentro da pasta do app (que o App Installer preserva em updates e
  misturaria logs com dados do app); nesse caso copie o log antes de
  reiniciar.
- O FunctionFS é montado por root com modo `0500`; rodando como `player`, o app
  não consegue listar `/dev/ffs-mtp/ep*`. Ele registra `ffs_visible=0` e não
  trata isso como `FUNCTIONFS_INCOMPLETO` (verifica mount, `umtprd` e o estado
  do UDC). Rodando como root, os endpoints são conferidos normalmente.
- O app não promete um "fix" automático para divergência de hardware: ele
  coleta a evidência, testa reaplicação de modo e gera o material para corrigir
  ou abrir a issue com dados úteis.

## Desenvolvimento e testes

```sh
make test               # cenários em sysroot simulado (dash + BusyBox)
make test-zip           # valida os dois zips, a atualização e o leitor real do App Installer
make check-version      # versão consistente entre run.sh, app.puppy e docs
make verify-all         # tudo acima + empacotamento
```

- `tests/test_otg_debug.py` monta `/sys`, `/proc`, `/etc`, `/run`, `/dev` e
  comandos falsos, e executa `run.sh` de ponta a ponta. Cobre MTP e rede
  saudáveis, UDC ausente, ausência de VBUS, VBUS sem enumeração, fallback
  serial, MUSB em modo host (com VBUS e com fallback serial), falhas de
  umtprd/FunctionFS, falhas de rede, goodluckOS antigo, troca ativa nos dois
  sentidos, falha de troca, falha de restauração e o caso em que reaplicar o
  modo resolve.
- `tests/app_zip_test.py` reproduz as regras estritas do App Installer e
  confere conteúdo, permissões, ícone 48×48 e execução do app extraído.
- `tests/app_installer_real_test.py` baixa o `app-installer.cpp` do commit
  fixado, confere o SHA-256, compila o leitor real e testa o zip (e um zip com
  CRC corrompido). Requer `g++` e `zlib1g-dev`; sem rede, use
  `--source CAMINHO`.
- Requisitos para `make verify-all`: `python3`, `dash`, `busybox`, `zip`,
  `sha256sum`, `g++` e `zlib1g-dev`; o teste do leitor real acessa o GitHub
  (ou use `INSTALLER_SRC=/caminho/app-installer.cpp`).

### Estrutura

```
app/glos-otg-debug/   app.puppy, icon.png, run.sh, collect.sh, analyze.sh, issue.sh
scripts/              package.sh, make_icon.py
tests/                cenários, regras do zip, leitor real, check_version.py
```

## Licença

GPL-2.0-only. Veja `LICENSE`.
