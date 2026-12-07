# DualShock 3 (com fio)

- Adaptador **OTG micro-USB macho → USB-A fêmea** de verdade (pino ID no terra).
  Cabo micro→micro não serve.
- Cabo USB do controle (mini-USB → USB-A).
- HDMI ligado na placa.

A porta OTG (micro-USB) é o controle. Console: mini-USB UART. Rede: RJ45.

## Passo a passo

1. Placa → OTG → cabo → controle **antes** de abrir o jogo (o crispy só enumera
   na inicialização).
2. Botão **PS**. Os LEDs piscam e um deles fica aceso.
3. O jogo sobe no HDMI no boot. Plugue o controle **antes**. `de10-usb-mode status` lista o controle.

| | |
|---|---|
| Analógico esquerdo | anda / passo lateral |
| Analógico direito | vira |
| **R2** | atira |
| **Quadrado** | usar / abrir porta |
| **L2** (segurar) | correr |
| **L1 / R1** | passo lateral |
| **Bola / X** | arma anterior / próxima |
| **Start** | menu (direcional navega, R2 confirma, quadrado volta) |
| **Triângulo** | mapa |

Start e triângulo retoggle a cada 5 tics se ficarem apertados.

## Se a placa não virar host

O dwc2 segue o pino ID: adaptador OTG de verdade (ID no GND) = host. Não há
dtb de role-switch neste repo — um overlay não testado arriscaria o USB.

Se `de10-usb-mode status` não listar o controle: confira se o adaptador é OTG
de verdade (cabo micro→micro não serve), rode `de10-usb-mode host` no serial
(só carrega hid-sony e joydev) e, se o LED do DS3 piscar sem parar, use um
hub com fonte. `evtest` no "Sony PLAYSTATION(R)3 Controller" confirma os botões.

O mapeamento está em `linux/ds3/joypad.cfg.sh` e em `doom/config/`;
`install-doom-funk.sh` aplica. Rumble e uinput vêm do kernel (`SONY_FF`,
`INPUT_UINPUT`). `linux/ds3/fake_ds3.py` emula um pad por uinput.
