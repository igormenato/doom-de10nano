# Controle de PS3 (com fio)

Precisa de:

- um **adaptador OTG micro-USB macho → USB-A fêmea** de verdade (pino ID no terra). Cabo comum micro→micro não serve.
- o cabo USB do controle (mini-USB → USB-A).
- o monitor HDMI ligado na placa.

A porta OTG é a mesma da rede USB (`ssh` em `10.42.0.77`). Com o controle, a rede cai. Deixe o mini-USB da **UART** no notebook, ou use o monitor.

## passo a passo

1. Com a placa ligada, tire o cabo micro-USB do notebook (a rede USB cai).
2. Plugue placa → adaptador OTG → cabo → controle **antes** de abrir o jogo (o crispy só procura controle na inicialização).
3. Aperte o botão **PS**. Os LEDs piscam e um deles fica aceso.
4. Abra o jogo pelo serial (ou deixe o autostart ligado): `doom-funk`.
   `de10-usb-mode status` mostra se o controle apareceu (linha "controles:").
5. Botões:
   - analógico esquerdo: anda e passo lateral
   - analógico direito: vira
   - **R2**: atira · **quadrado**: usar/abrir porta · **L2** (segurar): correr
   - **L1 / R1**: passo lateral
   - **bola / X**: arma anterior / próxima
   - **start**: menu (direcional ou analógico navega, **R2** confirma, **quadrado** volta) · **triângulo**: mapa
   - aperte start e triângulo; se segurar, o jogo abre e fecha de novo (o crispy retoggle a cada 5 tics).
6. Para voltar a rede: saia do jogo, tire o adaptador, ligue o micro-USB no notebook e no serial `de10-usb-mode gadget`. Em alguns segundos `ssh` em `10.42.0.77` volta.

## se a placa não virar host sozinha

Pelo serial: `de10-usb-mode install-dtb`, depois **desliga e liga o 5 V** (`reboot` a quente ainda pode travar). Com esse dtb a placa sobe em modo rede, `de10-usb-mode host` troca para controle na hora e `de10-usb-mode gadget` volta para rede. Para desfazer: `de10-usb-mode restore-dtb` + desliga/liga o 5 V.

Se o controle acender e não responder, `evtest` no "Sony PLAYSTATION(R)3 Controller" confirma se os botões chegam. A porta OTG dá pouca corrente; se o LED ficar piscando, use um hub USB com fonte.

## notas

O mapeamento está em `linux/ds3/joypad.cfg.sh` e nas configs de `doom/config/`; `install-doom-funk.sh` aplica. Rumble e uinput vêm do kernel (`CONFIG_SONY_FF`, `CONFIG_INPUT_UINPUT`). `fake_ds3.py` emula um pad por uinput para teste sem o controle.
