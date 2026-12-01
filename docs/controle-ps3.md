# Controle de PS3 (com fio)

Precisa de:

- um **adaptador OTG micro-USB macho → USB-A fêmea** de verdade (pino ID no terra). Cabo comum micro→micro não serve.
- o cabo USB do controle (mini-USB → USB-A).
- o monitor HDMI ligado na placa.

A porta OTG (micro-USB) é o controle. Console: mini-USB UART. Rede: RJ45.

## passo a passo

1. Plugue placa → adaptador OTG → cabo → controle **antes** de abrir o jogo (o crispy só procura controle na inicialização).
2. Aperte o botão **PS**. Os LEDs piscam e um deles fica aceso.
3. Abra o jogo pelo serial (ou deixe o autostart ligado): `doom-funk`.
   `de10-usb-mode status` mostra se o controle apareceu (linha "controles:").
4. Botões:
   - analógico esquerdo: anda e passo lateral
   - analógico direito: vira
   - **R2**: atira · **quadrado**: usar/abrir porta · **L2** (segurar): correr
   - **L1 / R1**: passo lateral
   - **bola / X**: arma anterior / próxima
   - **start**: menu (direcional ou analógico navega, **R2** confirma, **quadrado** volta) · **triângulo**: mapa
   - aperte start e triângulo; se segurar, o jogo abre e fecha de novo (o crispy retoggle a cada 5 tics).

## se a placa não virar host sozinha

O dwc2 segue o pino ID: adaptador OTG (ID no GND) = host. Se não aparecer nada em `de10-usb-mode status`, pelo serial: `de10-usb-mode install-dtb`, depois **desliga e liga o 5 V** (`reboot` a quente ainda pode travar). Com esse dtb, `de10-usb-mode host` força host. Para desfazer: `de10-usb-mode restore-dtb` + desliga/liga o 5 V.

Se o controle acender e não responder, `evtest` no "Sony PLAYSTATION(R)3 Controller" confirma se os botões chegam. A porta OTG dá pouca corrente; se o LED ficar piscando, use um hub USB com fonte.

## notas

O mapeamento está em `linux/ds3/joypad.cfg.sh` e nas configs de `doom/config/`; `install-doom-funk.sh` aplica. Rumble e uinput vêm do kernel (`CONFIG_SONY_FF`, `CONFIG_INPUT_UINPUT`). `fake_ds3.py` emula um pad por uinput para teste sem o controle.
