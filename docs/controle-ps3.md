# DualShock 3 ou 4 com fio

Este guia liga um DualShock 3 ou um DualShock 4 ao micro-USB OTG da placa e mapeia os botões no
doom.

O mapeamento foi validado com um controle virtual (`linux/ds3/fake_ds3.py`).
Um DualShock 4 físico (`054c:09cc`) foi testado na placa: o kernel o reconhece
como gamepad e o crispy o abre como "PS4 Controller", com o mesmo mapeamento.
O DualShock 3 físico ainda não foi testado.

## O que você precisa

- Um adaptador OTG de verdade, de micro-USB macho para USB-A fêmea, com o pino ID
  ligado ao terra. Um cabo micro-USB para micro-USB não serve.
- O cabo USB do controle (mini-USB no DS3, micro-USB no DS4, para USB-A).
- O HDMI ligado na placa.

A porta micro-USB OTG é a porta do controle. O console fica no mini-USB (UART)
e a rede fica no RJ45.

## Ligar o controle

1. Ligue o controle à placa pelo adaptador OTG antes de abrir o jogo. O crispy
   só procura controles quando inicia.
2. No DS3, aperte o botão **PS**: os LEDs piscam e um deles fica aceso. O DS4
   acende a barra de luz sozinho.
3. Reinicie o jogo se ele já estava aberto: `systemctl restart doom-funk`.
4. Confira se o sistema viu o controle com `de10-usb-mode status`. A saída lista
   os dispositivos USB e, em "controles", o "Sony PLAYSTATION(R)3 Controller" ou
   o "Sony Interactive Entertainment Wireless Controller" (DS4).

## Botões

| Controle | Ação no jogo |
|---|---|
| Analógico esquerdo | Anda e dá passo lateral |
| Analógico direito | Vira |
| **R2** | Atira |
| **Quadrado** | Usa objetos e abre portas |
| **L2** (segurado) | Corre |
| **L1** e **R1** | Passo lateral para a esquerda e para a direita |
| **Bola** e **X** | Arma anterior e próxima arma |
| **Start** (DS3) ou **Options** (DS4) | Abre o menu |
| **Triângulo** | Abre o mapa |

No menu, o direcional navega, **R2** confirma e **Quadrado** volta. Se você segurar
**Start** ou **Triângulo**, o botão repete a cada 5 tics, cerca de 0,14 s.

O mapeamento fica em `doom/config/` e o `install-doom-funk.sh` o grava na placa.
Para reaplicá-lo, copie `linux/ds3/joypad.cfg.sh` para a placa e rode `bash joypad.cfg.sh`. O kernel fornece o
rumble e o uinput (`SONY_FF`, `PLAYSTATION_FF` e `INPUT_UINPUT`). O DS4 usa o
driver `hid-playstation` (`HID_PLAYSTATION`).

## Se a placa não reconhecer o controle

O controlador USB (dwc2) vira host quando o pino ID do adaptador vai ao terra.
Não há dtb de role-switch neste repositório.

1. Confirme que o adaptador é OTG de verdade.
2. No console serial, rode `de10-usb-mode host`. O comando só carrega `hid-sony`,
   `hid-playstation` e `joydev`.
3. Se o DS4 desconectar e reconectar a cada ~4,5 s (`dmesg` mostra `USB
   disconnect` em loop), falta o `hid-playstation`: rode `modprobe hid-playstation`.
4. Se o LED do controle piscar sem parar, a porta não dá corrente suficiente.
   Use um hub USB com fonte própria.
5. Para ver os eventos dos botões, instale o `evtest` (precisa de rede) e rode-o:

```
apt-get install -y evtest
evtest
```

   Escolha o dispositivo do controle ("Sony PLAYSTATION(R)3 Controller" ou
   "Sony Interactive Entertainment Wireless Controller"). Sem rede, use
   `cat /proc/bus/input/devices` para ver se o kernel criou o dispositivo.

## Testar sem controle

O script `linux/ds3/fake_ds3.py` cria um DualShock 3 virtual com `uinput` e
executa um roteiro de botões. Copie-o para a placa. Ele precisa de
`python3-evdev` e do módulo `uinput`.

```
apt-get install -y python3-evdev
modprobe uinput
mkdir -p /root/ds3
python3 fake_ds3.py roteiro.txt
```

Cada linha do roteiro tem a forma `<segundos> <ação> [argumento]`. As ações são
`press BOTÃO segundos`, `axis EIXO valor`, `wait segundos` e `shot nome`. A ação
`shot` grava um quadro em `/root/ds3/shot_<nome>.ppm`.

![Cinco quadros do jogo com o controle virtual: tela inicial, menu, mapa, tiro (a munição cai de 50 para 43) e giro](img/ds3_virtual_pad_test.png)
