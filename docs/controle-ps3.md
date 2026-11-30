# controle de ps3 (com fio) no doom do de10-nano

o que precisa:
- um **adaptador otg micro-usb macho → usb-a fêmea** (o de celular antigo serve). tem que ser otg de verdade (com o pino id ligado no terra); cabo comum micro→micro não serve.
- o cabo usb do controle (mini-usb → usb-a, o mesmo de carregar o controle).
- o monitor hdmi ligado na placa.

atenção: a porta otg é a mesma que hoje dá a rede (ssh 10.42.0.77). quando o controle entra, a rede usb cai. então antes de começar, deixa o mini-usb da **uart** no notebook (o console serial é o plano b), ou só usa o monitor.

passo a passo:
1. com a placa ligada, tira o cabo micro-usb do notebook (a rede usb cai, é normal).
2. pluga placa → adaptador otg → cabo → controle. o controle tem que ser plugado **antes** de abrir o jogo (o crispy só procura controle quando inicia).
3. aperta o botão **ps** do controle (o do meio). os leds piscam e um deles deve ficar aceso.
4. abre o jogo pelo console serial (ou deixa o autostart ligado): `doom-funk`
   - se quiser conferir antes: `de10-usb-mode status` mostra se o controle apareceu (linha "controles:").
5. botões:
   - analógico esquerdo: anda (frente/trás) e passo lateral
   - analógico direito: vira
   - **r2**: atira · **quadrado**: usar/abrir porta · **l2** (segurar): correr
   - **l1 / r1**: passo lateral esquerda/direita
   - **bola / x**: arma anterior / próxima arma
   - **start**: menu (no menu: direcional ou analógico navega, **r2** confirma, **quadrado** volta) · **triângulo**: mapa
   - dica: aperta start e triângulo rapidinho; se segurar, o jogo abre e fecha de novo.
6. pra voltar a rede: sai do jogo, tira o adaptador, liga o micro-usb de volta no notebook e roda no serial `de10-usb-mode gadget`. em alguns segundos `ssh igor@10.42.0.77` volta.

se não funcionar (placa não vira host sozinha pelo adaptador):
- pelo serial: `de10-usb-mode install-dtb`, depois **desliga e liga o 5v** (não usa `reboot`, reinício a quente ainda trava a placa). com esse dtb a placa sobe em modo rede como hoje, e aí `de10-usb-mode host` troca pra controle na hora e `de10-usb-mode gadget` volta pra rede. pra desfazer: `de10-usb-mode restore-dtb` + desliga/liga o 5v.
- se o controle acender mas não responder, testa com `evtest` (escolhe "Sony PLAYSTATION(R)3 Controller") pra ver se os botões chegam.
- a porta otg dá pouca corrente; se o controle ficar piscando sem parar, usa um hub usb com fonte.
