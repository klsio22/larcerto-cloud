# Erros prováveis e o que fazer

Referência dos erros que apareceram ao subir o lab com `./larcerto.sh install` e `./larcerto.sh up`, com a mensagem como ela
aparece no terminal, a causa e a saída. Procure pelo trecho da mensagem (Ctrl+F).

Regra geral: quando uma etapa falha, o `install` ou o `up` imprime `FALHOU na etapa n/<total> (<etapa>)` e o comando para
continuar, `./larcerto.sh install --from <etapa>` ou `./larcerto.sh up --from <etapa>`, conforme a fase. Corrija a causa e rode esse comando: as etapas já feitas
não se repetem, e as do Kolla, do Terraform e do Ansible podem ser repetidas sem estrago.

Comandos com `sudo` ficam com você: o `larcerto.sh` nunca instala pacotes do sistema.

## Antes de começar: o que evita a maioria dos erros

- **Não rode `docker system prune -a`, `docker image prune -a` ou `docker rmi -f` com o lab instalado.**
  Sem as imagens, os containers do Kolla não religam (ver [Kolla quebrado](#kolla-quebrado-containers-sem-imagem)).
- **Não rode o `./larcerto.sh bootstrap-servers` com a nuvem no ar.** Ele reescreve o
  `/etc/docker/daemon.json` e reinicia o Docker. O `install` só o roda quando o host ainda não foi preparado.
- **Para só religar uma instalação** (depois de um reboot ou de `./larcerto.sh stop`), use
  `./larcerto.sh start-app`, e não o `up`: repetir o `up` com a nuvem no ar corta a rede das VMs até o
  `deploy` recriar o OVS.
- **Instale os pacotes do sistema uma vez**, antes do primeiro `install`:

  ```bash
  sudo apt install python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
  ```

## Falhou no meio: o que fazer

1. **Ache o erro de verdade.** O bloco `FALHOU na etapa ...` só diz a etapa. A causa está **acima** dele, nas
   linhas `fatal:`, `FAILED!`, `[ERROR]` ou `Error:`. Para guardar tudo e procurar depois:

   ```bash
   ./larcerto.sh install 2>&1 | tee /tmp/larcerto.log    # ou up / clear-all
   grep -nE 'fatal:|FAILED!|\[ERROR\]|Error:' -A6 /tmp/larcerto.log | tail -40
   ```

2. **Rode o comando de "Para continuar"** que o bloco mostra: ele retoma da etapa que falhou, sem refazer o
   que já passou. Não precisa de `sudo` em nenhum deles; nunca rode `sudo ./larcerto.sh` (o `~` vira `/root`).
3. **Procure a mensagem na tabela [Resumo](#resumo)** abaixo. Os casos já vistos neste lab:

| Viu isto | Etapa | Rode |
| -------- | ----- | ---- |
| `Permission denied` em `.ansible/collections/.../__pycache__` | `clear-all` (`tools`) ou `install` (`venv`) | o mesmo comando de novo (`clear-all --yes` ou `install`) |
| `Erro: a API do OpenStack nao respondeu em 60s` logo depois do `post-deploy` | `project` | `./larcerto.sh up --from project` |
| `Checking that host libvirt is not running` | `prechecks` | `./larcerto.sh install --from clean-kolla` |
| `AVISO: a nuvem nao subiu` no começo do `clear-all` | `clear-all` (`start`) | nada: ele segue sozinho e apaga tudo |
| VMs em `ERROR`, `Could not access KVM kernel module: Permission denied` | `terraform` | `./larcerto.sh up --from start` |
| `409 ... Port ... is still in use` | `terraform` | [apagar as VMs órfãs](#terraform-vms-fora-do-estado-409-port--still-in-use) e `./larcerto.sh up --from terraform` |
| a tela volta para o login no meio do `up` | VMs ligando | [liberar memória](#falta-de-memória-a-sessão-cai-para-a-tela-de-login), apagar as VMs órfãs e `./larcerto.sh up --from terraform` |
| `stop` demora, `docker ps` ainda mostra containers | `stop` | esperar (até uns 5 min); ver [`stop` demorado](#stop-demorado-containers-unhealthy) |
| `Rede das VMs quebrada: ...` (ou `No route to host` no `Esperar SSH`) depois de um reboot | `up` (`infra`) | `docker restart neutron_openvswitch_agent` e `./larcerto.sh up --from infra`; ver [agente OVS travado](#depois-de-um-reboot-agente-ovs-travado-no-route-to-host) |
| `Falta: ...` e `rode ./larcerto.sh install` | `up` (`ready`) | `./larcerto.sh install` e depois `./larcerto.sh up` |

Nada resolveu? Recomece do zero sem baixar as imagens de novo:
`./larcerto.sh clear-all --yes --keep-images`, depois `./larcerto.sh install` e `./larcerto.sh up`.

## Resumo

| Mensagem (trecho) | Etapa | O `install`/`up` resolve sozinho? | Seção |
| ----------------- | ----- | ------------------------ | ----- |
| `Falta no sistema: ...` | `venv` | não: `sudo apt install` | [Pacotes do sistema](#pacotes-do-sistema-faltando) |
| `o hostname '...' resolve para '127.0.1.1'` | `prechecks` | sim (`bootstrap-servers`) | [Hostname](#hostname-resolvendo-para-127011) |
| `snapshot ... does not exist` / `failed to start containers` | `start` | sim (`clean-kolla`) | [Kolla quebrado](#kolla-quebrado-containers-sem-imagem) |
| `container "..." in namespace "moby": not found` | `prechecks` | sim (`clean-kolla`) | [Kolla quebrado](#kolla-quebrado-containers-sem-imagem) |
| `Timeout when waiting for 10.99.0.1:3306 to stop` | `prechecks` | sim (`clean-kolla`) | [Processos órfãos](#processos-órfãos-segurando-portas) |
| `Checking that host libvirt is not running` com `"path": "/var/run/libvirt/libvirt-sock"` | `prechecks` | sim (`clean-kolla`) | [Sockets órfãos do libvirt](#prechecks-sockets-órfãos-do-libvirt) |
| `Could not access KVM kernel module: Permission denied` (VMs em `ERROR`, `Exceeded maximum number of retries`) | `up` (`terraform`) | sim (versão nova: o `start` dá o `/dev/kvm` ao qemu do Kolla) | [`/dev/kvm` sem o grupo do Kolla](#terraform-devkvm-sem-o-grupo-do-kolla) |
| `Rede das VMs quebrada: neutron_openvswitch_agent unhealthy` / `... portas do br-int na VLAN 4095` | `up` (`infra`) | não (`docker restart neutron_openvswitch_agent`) | [Agente OVS travado](#depois-de-um-reboot-agente-ovs-travado-no-route-to-host) |
| `got 409 ... Port ... is still in use` | `up` (`terraform`) | não (apagar as VMs órfãs) | [VMs fora do estado do Terraform](#terraform-vms-fora-do-estado-409-port--still-in-use) |
| a sessão gráfica cai para a tela de login no meio do `up` (o kernel mostra `Out of memory: Killed process`) | `up` (`terraform`, VMs ligando) | não (liberar memória) | [Falta de memória](#falta-de-memória-a-sessão-cai-para-a-tela-de-login) |
| `Checking that host libvirt is not running` | `prechecks` | não: apagar os sockets | [Sockets do libvirt](#sockets-velhos-do-libvirt) |
| `Timeout when waiting for search string MariaDB` + `...ignoring` | `deploy` | não é erro | [Avisos normais](#avisos-normais-não-são-erro) |
| `WARNING: IPv4 forwarding is disabled` | várias | não é erro | [Avisos normais](#avisos-normais-não-são-erro) |
| `Refresh cell cache in nova scheduler` + `kill: Permission denied` | `deploy` | não: repetir ou sinal à mão | [Cache de células do Nova](#cache-de-células-do-nova-kill-permission-denied) |
| `Unable to bind to port: Cannot assign requested address` (`nova_libvirt` `Exited (6)`) | depois de reboot | não: `./larcerto.sh start` | [Reboot](#depois-de-um-reboot-nova_libvirt-parado) |
| `Nao encontrei uma instalacao anterior` | `start-app` | não: terminar o `up` | [Reboot](#depois-de-um-reboot-nova_libvirt-parado) |
| `interface dummy1 does not support multicast` | `deploy` | não: `./larcerto.sh dummy0` | [Multicast da dummy1](#vip-não-sobe-multicast-da-dummy1) |
| `cannot bind socket (Cannot assign requested address) for [10.99.0.250:...]` (`haproxy` `Exited (1)`) | `start` (depois de reboot) | sim (versão nova do `start`) | [haproxy sem `ip_nonlocal_bind`](#vip-não-sobe-haproxy-sem-ip_nonlocal_bind) |
| `Falta: certutil` | `cert trust` | não: `sudo apt install libnss3-tools` | [Certificado no navegador](#certificado-no-navegador) |
| `Falta: .../ca.crt: a CA nasce na etapa nuvem` | `cert trust` | sim, ao terminar | [Certificado no navegador](#certificado-no-navegador) |
| Firefox confia, Brave/Chrome mostra "Não seguro" | `cert trust` | sim (versão nova: cria o `~/.pki/nssdb`) | [Certificado no navegador](#certificado-no-navegador) |
| `~/.pki/nssdb: nao consegui criar o banco do ...` | `cert trust` | não: criar o banco à mão | [Certificado no navegador](#certificado-no-navegador) |
| `TASK [db : Conferir o fingerprint da chave da MariaDB ...]` com `FAILED` | `up` (`app`) | não: conferir a chave na doc | [Conferências de segurança](#conferências-de-segurança) |
| `assinatura do SHA256SUMS nao confere com ...: imagem nao usada` | `up` (`project`) | sim, se foi falha de download | [Conferências de segurança](#conferências-de-segurança) |
| `SHA256 da imagem baixada nao confere com o SHA256SUMS: imagem apagada` | `up` (`project`) | sim (baixa de novo) | [Conferências de segurança](#conferências-de-segurança) |
| `sem o chaveiro do Ubuntu: conferindo so o SHA256 ...` | `up` (`project`) | não é erro | [Conferências de segurança](#conferências-de-segurança) |
| `pulado: ... nao parece um venv (sem pyvenv.cfg)` | `clear-all` (`tools`) | não é erro | [Conferências de segurança](#conferências-de-segurança) |
| `Falta: chave SSH ... (so a privada existe)` | `prereqs` | não: refazer o `.pub` | [Chave SSH do lab](#chave-ssh-do-lab) |
| `Falta: senha do banco em ansible/group_vars/all/secrets.yml` | `prereqs` | não: trocar `troque-esta-senha` | [Senha do banco](#senha-do-banco) |
| `rm: cannot remove '.../.ansible/collections/.../__pycache__/...pyc': Permission denied` | `clear-all` (`tools`) | sim (versão nova: apaga como root) | [Coleções com arquivos de root](#clear-all-coleções-com-arquivos-de-root) |
| `PermissionError: [Errno 13] Permission denied: '.../.ansible/collections/.../__pycache__'` | `install` (`venv`, `install-deps`) | sim (versão nova: devolve as coleções ao usuário) | [Coleções com arquivos de root](#clear-all-coleções-com-arquivos-de-root) |
| `Erro: a API do OpenStack nao respondeu em 60s` logo depois do `post-deploy` (`Cloud kolla-admin was not found`) | `up` (`project`) | sim (versão nova: devolve o `clouds.yaml` ao usuário) | [`clouds.yaml` de root](#project-cloudsyaml-de-root) |

## Pacotes do sistema faltando

```
Falta no sistema: python3-dev (sem Python.h)
Instale (uma vez) e rode de novo: sudo apt install ...
```

- **Causa:** o `venv` precisa de pacotes do sistema para criar o ambiente do Kolla.
- **O que fazer:** rode a linha `sudo apt install ...` que ele mostrou e depois `./larcerto.sh install --from venv`.

## Hostname resolvendo para 127.0.1.1

```
Erro: o hostname '<nome>' resolve para '127.0.1.1', mas o Kolla exige so o IP da dummy1 (10.99.0.1).
```

Ou, no `prechecks` do RabbitMQ: `Hostname has to resolve uniquely to the IP address of api_interface`.

- **Causa:** o Ubuntu põe `127.0.1.1 <nome>` no `/etc/hosts`; o Kolla exige o IP da `dummy1`.
- **O que fazer:** o `install` resolve na etapa `bootstrap-servers`, que grava `10.99.0.1 <nome>` no
  `/etc/hosts`. Se você rodou as etapas à mão: `./larcerto.sh bootstrap-servers` e depois
  `./larcerto.sh install --from prechecks`.
- **Conferir:** `getent ahostsv4 "$(hostname)"` deve mostrar só `10.99.0.1`.

## Kolla quebrado: containers sem imagem

```
Error response from daemon: NotFound: snapshot <id> does not exist: not found
failed to start containers: <ids>
```

Ou, no `prechecks`: `NotFound: container "<id>" in namespace "moby": not found`.

- **Causa:** as imagens do Kolla sumiram do Docker (`docker images` mostra quase nada) e os containers
  apontam para camadas que não existem mais. Visto em 27/11/2026; a remoção não ficou nos logs.
- **O que fazer:** `./larcerto.sh install --from clean-kolla`. A etapa `clean-kolla` apaga só os containers
  do Kolla sem imagem e encerra os processos órfãos; os volumes (banco do OpenStack, imagens do Glance,
  discos das VMs) ficam. O `deploy` baixa as imagens de novo (~11 GB) e recria os containers.
- **Conferir:** `docker images | wc -l` volta a dezenas de imagens depois do `deploy`.

## Processos órfãos segurando portas

```
TASK [mariadb : Checking free port for MariaDB]
fatal: ... "Timeout when waiting for 10.99.0.1:3306 to stop."
```

- **Causa:** o Docker esqueceu os containers antigos, mas os processos deles continuam vivos em
  `docker-<id>.scope` do systemd, segurando portas do VIP (`3306` do MariaDB, `5672` do RabbitMQ).
- **O que fazer:** `./larcerto.sh install --from clean-kolla`. A etapa imprime uma linha
  `encerrado: docker-<id>.scope (processo orfao do Kolla)` por processo.
- **Conferir:** `ss -ltn | grep -E ':3306|:5672'` sai vazio antes do `deploy`.

## Sockets velhos do libvirt

```
TASK [nova-cell : Checking that host libvirt is not running]
fatal: ... "path": "/var/run/libvirt/libvirt-sock" ...
```

- **Causa:** o `prechecks` só olha se o arquivo `/var/run/libvirt/libvirt-sock` existe. Há dois casos:
  - **Um libvirt do sistema está ativo** (por exemplo, instalado para o `virt-manager`):
    `systemctl list-units 'libvirt*' 'virt*'` mostra serviços. O `larcerto.sh` para o libvirt do host
    antes das etapas do Kolla; se ele voltar, pare-o com `sudo systemctl stop libvirtd virtqemud`.
  - **Sobra de um `nova_libvirt` que morreu** (Kolla quebrado): nenhum serviço `libvirt*` e nenhum
    processo `libvirtd`/`virtqemud`, e `ss -xl | grep libvirt` sai vazio. Os arquivos ficaram sem dono.
- **O que fazer no segundo caso**, só com `docker ps -a` sem `nova_libvirt` e sem libvirt no host:

  ```bash
  sudo rm -f /var/run/libvirt/libvirt-sock /var/run/libvirt/libvirt-sock-ro /var/run/libvirt/libvirt-admin-sock \
             /var/run/libvirt/virtlogd-sock /var/run/libvirt/virtlogd-admin-sock
  ./larcerto.sh install --from prechecks
  ```

  O `deploy` recria os sockets quando o novo `nova_libvirt` sobe.

## Cache de células do Nova: `kill: Permission denied`

```
TASK [nova : Refresh cell cache in nova scheduler]
fatal: ... "cmd": "kill -HUP `docker inspect -f '{{ .State.Pid }}' nova_scheduler`" ...
"stderr": "/bin/sh: 1: kill: Permission denied"
```

- **Causa:** o terminal do VS Code. O VS Code do `.deb` no Ubuntu 26.04 roda com o perfil AppArmor
  `vscode`, e tudo o que sai do terminal dele herda esse rótulo, mesmo depois de um `sudo`. Os
  containers rodam com o perfil `docker-default`, que só aceita sinais de processos `unconfined` (como o
  Docker). O Kolla manda um `SIGHUP` ao `nova_scheduler` para ele reler as células, e o AppArmor nega.
  - O `larcerto.sh` vira root por dois caminhos: pelo `sudo`, quando ele já está liberado (você digitou a
    senha há poucos minutos), ou por um container `alpine` privilegiado, que é `unconfined`. Só o
    primeiro falha; por isso o erro vai e volta.
- **O que fazer:** rode o `up` num **terminal fora do VS Code** (o Terminal do sistema), ou esqueça a
  senha do `sudo` antes:

  ```bash
  sudo -k
  ./larcerto.sh up --from deploy
  ```

- **Conferir o rótulo do terminal:** `cat /proc/$$/attr/current` mostra `vscode (unconfined)` no terminal
  do VS Code e `unconfined` no Terminal do sistema.
- **Trocar o Docker pelo Podman não resolve:** o `kill` sai do shell do host, não do motor de containers,
  e a troca obrigaria a refazer a nuvem inteira.

## Depois de um reboot: `nova_libvirt` parado

```
docker ps -a: nova_libvirt   Exited (6)
libvirtd.log: Unable to bind to port: Cannot assign requested address
```

E, se você rodar o `install` em seguida, o `prechecks` para em `Checking that host libvirt is not running`.

- **Causa:** as interfaces `dummy0` e `dummy1` somem no reboot, e o systemd sobe os containers do Kolla
  sozinho no boot (`kolla-*-container.service`), antes do `./larcerto.sh start`. O `nova_libvirt` tenta
  escutar em `10.99.0.1`, que ainda não existe, cai em laço e o systemd desiste
  (`Start request repeated too quickly`). Cada tentativa deixa sockets em `/var/run/libvirt/`.
- **O que fazer depois de um reboot:**
  - **Instalação completa** (a app já subiu uma vez): `./larcerto.sh start-app`.
  - **Instalação pela metade** (o `start-app` diz `Nao encontrei uma instalacao anterior`, porque faltam
    `cloud/secrets/clouds.yaml` e `ansible/inventory/hosts.ini`):

    ```bash
    ./larcerto.sh start               # recria as dummy e religa os servicos kolla-*
    ./larcerto.sh up --from deploy   # termina o OpenStack e sobe a app
    ```

  - Não rode o `install` desde o começo com a nuvem no ar: o `prechecks` foi feito para antes do `deploy` e
    tropeça nos serviços que já estão rodando (porta `8000` do Heat, sockets do libvirt).
- **Se o `nova_libvirt` continuar `Exited`:** `docker start nova_libvirt`.

## Depois de um reboot: agente OVS travado (`No route to host`)

```
Rede das VMs quebrada: neutron_openvswitch_agent unhealthy
Rede das VMs quebrada: 3 portas do br-int na VLAN 4095 (qg-... qr-... tap...)
FALHOU na etapa 7/13 (infra), codigo 1
```

Antes da checagem da etapa `infra`, o mesmo caso aparecia só 10 min depois, no Ansible:
`TASK [common : Esperar SSH (VM recem-criada)]` com `ssh: connect to host 172.24.4.x port 22: No route to host`.

- **Causa:** a mesma do `nova_libvirt` acima. O systemd sobe os containers do Kolla no boot, antes do
  `./larcerto.sh start` recriar a `dummy1`. O `neutron_openvswitch_agent` não acha o IP do túnel e registra
  `Tunneling can't be enabled with invalid local_ip '10.99.0.1'`
  (`docker exec neutron_openvswitch_agent grep local_ip /var/log/kolla/neutron/neutron-openvswitch-agent.log`).
  Ele fica `unhealthy` e não liga as portas: o roteador, o DHCP e as VMs ficam com `tag: 4095` (VLAN morta)
  no `br-int`, e o host não alcança os floating IPs. O `start` cria a `dummy1` depois, mas não reinicia um
  container que já está "Up".
- **Conferir:** `docker ps | grep openvswitch_agent` mostra `(unhealthy)`;
  `docker exec openvswitch_vswitchd ovs-vsctl --bare --columns=name find port tag=4095` lista portas.
- **O que fazer:**

  ```bash
  docker restart neutron_openvswitch_agent   # le o IP da dummy1 de novo; ~1 min para religar as portas
  ./larcerto.sh up --from infra
  ```

  `./larcerto.sh stop` seguido do `./larcerto.sh up` também resolve (sobe tudo com a `dummy1` já criada).
  Para não cair nisso, rode `./larcerto.sh stop` antes de desligar o notebook.
- **Não é o caso do AppArmor:** lá as VMs ficam sem IP (console com só `fe80::` e `DataSourceNone`) e o
  `neutron_dhcp_agent` repete `Failed to start DHCP process`, mas o agente OVS está `healthy` e não há
  portas na 4095 ([quickstart](kolla-ansible-quickstart.md#vms-sem-ip-apparmor-bloqueando-o-dnsmasq-do-neutron)).

## VIP não sobe: multicast da dummy1

```
docker logs keepalived: interface dummy1 does not support multicast
```

- **Causa:** a `dummy1` nasce sem a flag `MULTICAST`, e o keepalived anuncia o VIP por VRRP multicast.
- **O que fazer:** `./larcerto.sh dummy0` (liga o multicast e reinicia o keepalived) e depois
  `./larcerto.sh up --from deploy`.

## VIP não sobe: haproxy sem `ip_nonlocal_bind`

```
./larcerto.sh start: AVISO: a API em 10.99.0.250:5000 nao respondeu em 90s
docker ps -a: haproxy   Exited (1)
docker logs haproxy: cannot bind socket (Cannot assign requested address) for [10.99.0.250:5000]
docker logs keepalived: VRRP_Script(check_alive) failed (exited with status 1)
```

- **Causa:** um espera o outro. O haproxy precisa abrir as portas no VIP, e o keepalived só põe o VIP
  na `dummy1` com o haproxy vivo. Quem quebra o ciclo é o `net.ipv4.ip_nonlocal_bind=1`, que deixa o
  haproxy abrir um IP que a máquina ainda não tem. O Kolla grava esse valor no `/etc/sysctl.conf`, mas
  algumas distros não leem esse arquivo no boot, e o valor volta a 0 a cada reboot.
- **O que fazer:** `./larcerto.sh start` (versão nova: liga o `ip_nonlocal_bind` e roda `systemctl reset-failed`
  nas `kolla-*` antes de subir). À mão:

  ```bash
  sudo sysctl -w net.ipv4.ip_nonlocal_bind=1
  sudo systemctl reset-failed kolla-haproxy-container
  sudo systemctl start kolla-haproxy-container
  ```

## Certificado no navegador

```
Falta: certutil -> sudo apt install libnss3-tools
Falta: .../ansible/files/pki/ca.crt: a CA nasce na etapa infra. Termine o ./larcerto.sh up (ou ./larcerto.sh install-app) e rode de novo.
```

- **`certutil` faltando:** `sudo apt install libnss3-tools` e de novo `./larcerto.sh cert trust`.
- **`ca.crt` faltando:** a CA LarCerto só existe depois da etapa `infra`. Termine o `up` e rode o
  `cert trust` por último, com o navegador fechado.

### Firefox confia, mas Brave/Chrome mostra "Não seguro"

- **Sintoma:** `https://cloud.larcerto.com.br` (ou `larcerto.com.br`) abre com cadeado no Firefox,
  mas o Brave, o Chrome ou o Chromium nativo mostra "Não seguro". A saída do `cert trust` não tem
  nenhuma linha `~/.pki/nssdb: ...`.
- **Causa:** esses navegadores leem a CA de `~/.pki/nssdb`, mas nem sempre criam essa pasta. Sem
  ela, a versão antiga do `cert trust` pulava o navegador sem avisar. O Firefox funcionava porque
  cria o banco no próprio perfil. O disco do projeto não influencia: os bancos ficam na home.
- **O que fazer:** rodar de novo `./larcerto.sh cert trust`. A versão nova cria o banco e importa a
  CA (`~/.pki/nssdb: criado (...)` e `~/.pki/nssdb: importado`). Depois, feche o navegador por
  completo (`brave://restart`) e abra de novo.
- **Se aparecer `~/.pki/nssdb: nao consegui criar o banco do ...`**, crie o banco à mão e rode o
  `trust` de novo:

  ```bash
  mkdir -p ~/.pki/nssdb
  certutil -N -d sql:$HOME/.pki/nssdb --empty-password
  ./larcerto.sh cert trust
  ```

- **Conferir:** o servidor está certo se `openssl s_client -connect cloud.larcerto.com.br:443
  -servername cloud.larcerto.com.br -CAfile ansible/files/pki/ca.crt </dev/null | grep 'Verify return'`
  mostrar `0 (ok)`. Aí o problema está só no navegador.

## Conferências de segurança

O lab confere o que baixa e o que apaga (ver "Segurança do lab" em `docs/nuvem-larcerto.md`).

- **`TASK [db : Conferir o fingerprint da chave da MariaDB ...]` com `FAILED`:** a chave baixada de
  `mariadb.org` não tem exatamente uma chave principal com o fingerprint de
  `ansible/roles/db/defaults/main.yml`. Nada foi instalado no apt da VM `db`. Se a MariaDB trocou a
  chave, conferir o fingerprint novo em <https://mariadb.com/kb/en/gpg/>, atualizar
  `mariadb_repo_fingerprint` e rodar `./larcerto.sh up --from app`.
- **`assinatura do SHA256SUMS nao confere com ...: imagem nao usada`:** o `SHA256SUMS` baixado não foi
  assinado pela chave das cloud images do Ubuntu. Nada foi criado no Glance. Repetir a etapa
  (`./larcerto.sh up --from project`); se continuar, não usar a imagem.
- **`SHA256 da imagem baixada nao confere com o SHA256SUMS: imagem apagada`:** download corrompido ou
  imagem trocada no meio. O `.part` foi apagado; repetir a etapa baixa de novo.
- **`sem o chaveiro do Ubuntu: conferindo so o SHA256 ...`:** o host não tem
  `/usr/share/keyrings/ubuntu-cloudimage-keyring.gpg` (pacote `ubuntu-keyring`) ou o `gpgv`. A imagem
  é conferida só pelo hash. Não é erro.
- **`pulado: ... nao parece um venv (sem pyvenv.cfg)`:** o `clear-all` não apagou o `VENV_PATH` porque
  a pasta não é um venv (proteção contra `VENV_PATH` errado). Conferir o caminho; apagar à mão se for
  mesmo o venv.

## Avisos normais (não são erro)

- **`Timeout when waiting for search string MariaDB in 10.99.0.1:3306` seguido de `...ignoring`:** o Kolla
  só verifica se o banco já está no ar (tarefa com `ignore_errors`). Num lab de um nó só, ele sobe o
  MariaDB de novo sobre o mesmo volume.
- **`WARNING: IPv4 forwarding is disabled. Networking will not work.`:** sem `sudo` liberado, o
  `larcerto.sh` vira root por um container `alpine` descartável, e o Docker avisa que esse container não
  terá rede (`"ip-forward": false`, gravado pelo Kolla). Esse container não precisa de rede.
- **`pulado: host ja preparado para o Kolla`:** o `install` viu que o Docker e o hostname já estão certos e
  não rodou o `bootstrap-servers`.
- **`clean-kolla: nada a limpar`:** não havia Kolla quebrado.

## `up` parou no `ready`: falta o `install`

```
Falta: venv do Kolla pronto em ~/venvs/kolla -> rode ./larcerto.sh install
```

- **Causa:** o `./larcerto.sh up` foi rodado numa máquina em que o `install` não foi feito (ou foi
  parcial). A etapa `ready` só lê: confere o venv, o Terraform, a chave do lab, o `secrets.yml`, o
  `passwords.yml` e o host preparado, e para antes do `deploy`.
- **O que fazer:** `./larcerto.sh install` e depois `./larcerto.sh up`. Cada linha `Falta:` diz o que faltou.

## Outros

Problemas de OVS, cabo, Horizon `409`, troca de rede e `dnsmasq`: tabela
[Troubleshooting do README](../README.md#troubleshooting-via-larcertosh).

## Chave SSH do lab

```
Falta: chave SSH /home/<voce>/.ssh/larcerto_ed25519.pub (so a privada existe) -> ssh-keygen -y -f ~/.ssh/larcerto_ed25519 > ~/.ssh/larcerto_ed25519.pub
```

- **Causa:** o `prereqs` cria o par `~/.ssh/larcerto_ed25519` sozinho quando nenhum dos dois existe, mas não
  sobrescreve uma chave que já existe. Aqui só a privada ficou (ou só o `.pub`).
- **O que fazer:** rode o comando que ele mostrou (refaz o `.pub` a partir da privada) e o `./larcerto.sh install --from prereqs`.
  Se só o `.pub` existe, apague-o e rode de novo: o par é criado. A chave pessoal `~/.ssh/id_ed25519` não entra nisso.

## Senha do banco

```
Falta: senha do banco em ansible/group_vars/all/secrets.yml -> cp ansible/group_vars/all/secrets.yml.example ...
```

- **Causa:** o `secrets.yml` existe, mas ainda tem a senha de exemplo `troque-esta-senha` (e não há `app/.env`
  para copiar). Sem o arquivo, o `prereqs` cria um com senha aleatória (`secrets.yml criado com senha aleatoria`).
- **O que fazer:** troque a senha no `secrets.yml`, ou apague o arquivo e rode o `./larcerto.sh install --from prereqs`.

## `clear-all`: coleções com arquivos de root

```
==> [12/13] ferramentas
rm: cannot remove '/home/<voce>/.ansible/collections/ansible_collections/ansible/utils/plugins/filter/__pycache__/ipv6.cpython-314.pyc': Permission denied
FALHOU na etapa 12/13 (ferramentas), codigo 1
```

O mesmo resto quebra o `install` na etapa do venv, quando o `kolla-ansible install-deps` tenta reinstalar
a coleção:

```
Installing 'ansible.utils:6.1.1' to '/home/<voce>/.ansible/collections/ansible_collections/ansible/utils'
[ERROR]: Unexpected Exception, this is probably a bug: [Errno 13] Permission denied: '/home/<voce>/.ansible/collections/ansible_collections/ansible/utils/plugins/filter/__pycache__'
```

- **Causa:** o `kolla-ansible` roda como root (pelo `sudo` ou pelo Docker com `nsenter`) usando as
  coleções do Ansible da sua home. Antes, o Python gravava `__pycache__` de root dentro delas
  (`ansible/utils` e `community/general`), e o seu usuário não consegue apagar esses arquivos.
- **O que fazer:** rode de novo o comando que falhou (`./larcerto.sh clear-all --yes` ou o `install`/`up` que falhou).
  A versão atual resolve sozinha: o `clear-all` repete o `rm` como root só nesse caminho
  (`sem permissao em ...: apagando como root`), e o venv devolve `~/.ansible/collections` ao seu usuário
  antes do `install-deps` (`colecoes com arquivos de root em ...: devolvendo ao usuario ...`). O
  `kolla-ansible` agora roda com `PYTHONDONTWRITEBYTECODE=1`, então os arquivos de root não voltam.
- **Não precisa de `sudo`:** o `larcerto.sh` consegue root sozinho pelo grupo `docker`. Não rode
  `sudo ./larcerto.sh ...`: como root, o `~` vira `/root`, e o lab procura venv, chaves e coleções no
  lugar errado. Se já apagou à mão (`sudo rm -rf ~/.ansible/collections/ansible_collections/...`), tudo
  bem: rode o `clear-all --yes` de novo para terminar as etapas que faltaram.

## `project`: `clouds.yaml` de root

```
==> [10/18] project
==> Esperando a API do OpenStack responder
Erro: a API do OpenStack nao respondeu em 60s (teste ./larcerto.sh status)
FALHOU na etapa 10/18 (project), codigo 1
```

- **Causa:** a API está no ar, mas o cliente `openstack` não consegue ler `kolla-config/clouds.yaml` e
  responde `Cloud kolla-admin was not found`. O `post-deploy` do Kolla roda como root e grava o
  `clouds.yaml` e os `*-openrc*.sh` com dono root e modo `0600` (dono = quem roda o Ansible). Para
  conferir sem abrir o arquivo: `ls -l kolla-config/clouds.yaml` mostra `root root`.
- **O que fazer:** `./larcerto.sh up --from project` (o nome antigo `projeto` ainda funciona, com aviso). A versão atual devolve ao seu usuário os arquivos
  que ele não lê (`clouds.yaml/openrc de root em ...: devolvendo ao usuario ...`), no fim do `post-deploy`
  e no começo da etapa `project`. O modo `0600` fica. Se a API realmente estiver fora do ar, o erro agora
  mostra a última mensagem do cliente (`Ultimo erro do openstack: ...`).
- **Não precisa de `sudo`** nem de `chown` à mão.

## `prechecks`: sockets órfãos do libvirt

```
TASK [nova-cell : Checking that host libvirt is not running]
fatal: [localhost]: FAILED! => {... "path": "/var/run/libvirt/libvirt-sock" ...}
FALHOU na etapa 6/7 (prechecks), codigo 2
```

- **Causa:** o container `nova_libvirt` divide o `/run` com o host. Quando ele morre (por exemplo, numa
  rodada que parou no meio), os sockets dele ficam em `/run/libvirt`. Com o `nova_libvirt` parado, o
  `prechecks` vê o `libvirt-sock` e acha que há um libvirt do host rodando, mesmo sem nenhum processo
  escutando nele. Para conferir: `ss -xl | grep /run/libvirt` não mostra nada e
  `docker ps -a --filter name=nova_libvirt` mostra `Exited`.
- **O que fazer:** `./larcerto.sh install --from clean-kolla` (é o que a dica mostra agora). O `clean-kolla`
  apaga esses sockets como root, mas só quando ninguém os usa: o `nova_libvirt` não roda, nenhum libvirt do
  host está ativo e nenhum processo escuta neles. Um reboot também limpa (o `/run` é apagado no boot).
- **Não precisa de `sudo`** nem de apagar à mão.

## `terraform`: `/dev/kvm` sem o grupo do Kolla

```
Error: Error waiting for instance (...) to become ready: unexpected state 'ERROR', wanted target 'ACTIVE'
FALHOU na etapa 6/13 (terraform), codigo 1
```

O motivo aparece no log do `nova_compute`
(`docker exec nova_compute grep 'KVM' /var/log/kolla/nova/nova-compute.log`):
`Could not access KVM kernel module: Permission denied`.

- **Causa:** o Kolla instala `/etc/udev/rules.d/99-kolla-kvm.rules` com `GROUP="42427"`, o gid do `qemu` dentro do
  `nova_libvirt`. O `systemd-udevd` novo (258 ou mais) ignora `GROUP=` de grupo que não existe no host; o log
  dele mostra `Failed to resolve group '42427', ignoring: Unknown group`
  (`journalctl -b -u systemd-udevd | grep 42427`). O `/dev/kvm` fica com o grupo `kvm` do host, e o `qemu` do
  container não consegue usar o KVM.
- **O que fazer:** `./larcerto.sh up --from start`. A etapa `start` cria no host o grupo `kolla-qemu` com o gid
  da regra (uma vez; fica em `/etc/group`), recarrega o udev, reaplica a regra no `/dev/kvm` e, se o grupo não
  mudar, faz o `chgrp`. O `terraform` seguinte apaga as VMs em `ERROR` e cria de novo.
- **Desfazer:** `sudo groupdel kolla-qemu` (depois disso o `/dev/kvm` volta ao grupo `kvm` no próximo boot).

## `terraform`: VMs fora do estado (409 `Port ... still in use`)

```
Error: Error creating OpenStack server: ... got 409 instead: {"conflictingRequest": {"code": 409,
"message": "Port 108e61ef-... is still in use."}}
FALHOU na etapa 6/13 (terraform), codigo 1
```

- **Causa:** um `terraform apply` anterior criou as VMs e morreu antes de gravar o `terraform.tfstate`
  (por exemplo, a sessão caiu por falta de memória; ver a seção abaixo). As VMs existem no OpenStack,
  mas o Terraform não sabe delas: tenta criar de novo (`Plan: 8 to add`) e as portas de rede já estão
  presas nas VMs antigas.
- **Conferir:** com o `devops1`, `openstack server list` mostra `web`, `db`, `dns` e `ca`, mas
  `terraform state list` (dentro de `terraform/`) não tem `openstack_compute_instance_v2.vm[...]`.
- **O que fazer** (dentro de `larcerto-cloud/`): apagar as VMs órfãs e continuar do `terraform`. Elas ainda
  estão vazias se o `infra` e o `app` não rodaram depois delas.

  ```bash
  export OS_CLIENT_CONFIG_FILE=$PWD/cloud/secrets/clouds.yaml OS_CLOUD=larcerto-devops1
  ~/venvs/kolla/bin/openstack server delete --wait web db dns ca
  ./larcerto.sh up --from terraform
  ```

  O `--wait` só volta quando as portas ficam livres. Se preferir começar do zero:
  `./larcerto.sh clear-all --yes --keep-images` (também apaga as VMs) e depois `install` e `up`.

## Falta de memória: a sessão cai para a tela de login

A tela volta para o login no meio do `up`, quase sempre quando o `terraform` liga as 4 VMs (1 GB cada, em
cima da nuvem). O `journalctl -k | grep -i 'out of memory'` mostra o kernel matando processos (o navegador,
depois o `gnome-shell`). O `terraform` morre junto com a sessão e deixa VMs fora do estado (seção acima).

- **Antes de rodar de novo:** feche o que for pesado (navegador com muitas abas, Discord, VS Code) e confira
  com `free -g` que a coluna `available` tem folga (a nuvem usa uns 10 GB; as 4 VMs, mais 4 GB).
- **Rode num terminal fora da sessão gráfica** (um TTY: Ctrl+Alt+F3, entre com o seu usuário): se a interface
  cair de novo, o `larcerto.sh` continua.
- Depois, se sobraram VMs órfãs, siga a seção acima.

## `clear-all` com a nuvem quebrada

```
==> [1/13] start
...
AVISO: a API em 10.99.0.250:5000 nao respondeu em 90s (o VIP saiu da interface?); veja ./larcerto.sh status
AVISO: a nuvem nao subiu (codigo 1); o clear-all segue sem o destroy-app: ...
```

- **Causa:** a etapa `start` sobe a nuvem para o `destroy-app` apagar as VMs pelo Terraform. Com o Kolla
  quebrado (o `keepalived` e o `haproxy` parados, sem o VIP), a API não responde.
- **O que fazer:** nada. A versão atual avisa, pula o `destroy-app` e segue; a etapa `kolla` apaga as VMs junto
  com os containers e os volumes, e no fim aparece `Tudo apagado em ...`. Numa versão antiga, que parava com
  `FALHOU na etapa 1/13 (start)`, atualize o repositório e rode `./larcerto.sh clear-all --yes` de novo.

## `stop` demorado: containers `unhealthy`

O `./larcerto.sh stop` para todos os serviços `kolla-*-container` de uma vez (`systemctl stop`, como root,
pelo Docker: aparece um container `alpine` com nome aleatório enquanto ele roda). Os containers `unhealthy`
não respondem ao pedido de parada, e o Docker espera o tempo limite do Kolla antes de forçar.

- **O que fazer:** esperar o prompt voltar (até uns 5 minutos). Para acompanhar:
  `systemctl list-units 'kolla-*' --all --no-legend | grep -v 'inactive dead'` mostra os que faltam
  (`deactivating`). No fim, `docker ps --filter label=kolla_version` tem de vir vazio.
- **Não aperte Ctrl+C no meio:** o systemd pode religar parte dos serviços; se apertou, rode o `stop` de novo.
- Serviços `failed` na lista (por exemplo `haproxy`, `openvswitch_db`) já tinham morrido antes; não atrapalham.
