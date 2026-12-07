# DualShock 3 com fio

Este guia liga um DualShock 3 ao micro-USB OTG da placa e mapeia os botões no
doom.

O mapeamento foi validado com um controle virtual (`linux/ds3/fake_ds3.py`).
O teste com o controle físico ainda está pendente.

## O que você precisa

- Um adaptador OTG de verdade, de micro-USB macho para USB-A fêmea, com o pino ID
  ligado ao terra. Um cabo micro-USB para micro-USB não serve.
- O cabo USB do controle (mini-USB para USB-A).
- O HDMI ligado na placa.

A porta micro-USB OTG é a porta do controle. O console fica no mini-USB (UART)
e a rede fica no RJ45.

## Ligar o controle

1. Ligue o controle à placa pelo adaptador OTG antes de abrir o jogo. O crispy
   só procura controles quando inicia.
2. Aperte o botão **PS**. Os LEDs do controle piscam e um deles fica aceso.
3. Reinicie o jogo se ele já estava aberto: `systemctl restart doom-funk`.
4. Confira se o sistema viu o controle com `de10-usb-mode status`. A saída lista
   os dispositivos USB e, em "controles", o "Sony PLAYSTATION(R)3 Controller".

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
| **Start** | Abre o menu |
| **Triângulo** | Abre o mapa |

No menu, o direcional navega, **R2** confirma e **Quadrado** volta. Se você segurar
**Start** ou **Triângulo**, o botão repete a cada 5 tics, cerca de 0,14 s.

O mapeamento fica em `doom/config/` e o `install-doom-funk.sh` o grava na placa.
Para reaplicá-lo, copie `linux/ds3/joypad.cfg.sh` para a placa e rode `bash joypad.cfg.sh`. O kernel fornece o
rumble e o uinput (`SONY_FF` e `INPUT_UINPUT`).

## Se a placa não reconhecer o controle

O controlador USB (dwc2) vira host quando o pino ID do adaptador vai ao terra.
Não há dtb de role-switch neste repositório.

1. Confirme que o adaptador é OTG de verdade.
2. No console serial, rode `de10-usb-mode host`. O comando só carrega `hid-sony`
   e `joydev`.
3. Se o LED do controle piscar sem parar, a porta não dá corrente suficiente.
   Use um hub USB com fonte própria.
4. Para ver os eventos dos botões, instale o `evtest` (precisa de rede) e rode-o:

```
apt-get install -y evtest
evtest
```

   Escolha o dispositivo "Sony PLAYSTATION(R)3 Controller". Sem rede, use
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
