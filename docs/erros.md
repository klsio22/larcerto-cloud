# Erros prováveis e o que fazer

Referência dos erros que apareceram ao subir o lab com `./larcerto.sh all`, com a mensagem como ela
aparece no terminal, a causa e a saída. Procure pelo trecho da mensagem (Ctrl+F).

Regra geral: quando uma etapa falha, o `all` imprime `FALHOU na etapa n/18 (<etapa>)` e o comando para
continuar, `./larcerto.sh all --from <etapa>`. Corrija a causa e rode esse comando: as etapas já feitas
não se repetem, e as do Kolla, do Terraform e do Ansible podem ser repetidas sem estrago.

Comandos com `sudo` ficam com você: o `larcerto.sh` nunca instala pacotes do sistema.

## Antes de começar: o que evita a maioria dos erros

- **Não rode `docker system prune -a`, `docker image prune -a` ou `docker rmi -f` com o lab instalado.**
  Sem as imagens, os containers do Kolla não religam (ver [Kolla quebrado](#kolla-quebrado-containers-sem-imagem)).
- **Não rode o `./larcerto.sh bootstrap-servers` com a nuvem no ar.** Ele reescreve o
  `/etc/docker/daemon.json` e reinicia o Docker. O `all` só o roda quando o host ainda não foi preparado.
- **Para só religar uma instalação** (depois de um reboot ou de `./larcerto.sh stop`), use
  `./larcerto.sh start-app`, e não o `all`: repetir o `all` com a nuvem no ar corta a rede das VMs até o
  `deploy` recriar o OVS.
- **Instale os pacotes do sistema uma vez**, antes do primeiro `all`:

  ```bash
  sudo apt install python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
  ```

## Resumo

| Mensagem (trecho) | Etapa | O `all` resolve sozinho? | Seção |
| ----------------- | ----- | ------------------------ | ----- |
| `Falta no sistema: ...` | `venv` | não: `sudo apt install` | [Pacotes do sistema](#pacotes-do-sistema-faltando) |
| `o hostname '...' resolve para '127.0.1.1'` | `prechecks` | sim (`bootstrap-servers`) | [Hostname](#hostname-resolvendo-para-127011) |
| `snapshot ... does not exist` / `failed to start containers` | `start` | sim (`limpa-kolla`) | [Kolla quebrado](#kolla-quebrado-containers-sem-imagem) |
| `container "..." in namespace "moby": not found` | `prechecks` | sim (`limpa-kolla`) | [Kolla quebrado](#kolla-quebrado-containers-sem-imagem) |
| `Timeout when waiting for 10.99.0.1:3306 to stop` | `prechecks` | sim (`limpa-kolla`) | [Processos órfãos](#processos-órfãos-segurando-portas) |
| `Checking that host libvirt is not running` | `prechecks` | não: apagar os sockets | [Sockets do libvirt](#sockets-velhos-do-libvirt) |
| `Timeout when waiting for search string MariaDB` + `...ignoring` | `deploy` | não é erro | [Avisos normais](#avisos-normais-não-são-erro) |
| `WARNING: IPv4 forwarding is disabled` | várias | não é erro | [Avisos normais](#avisos-normais-não-são-erro) |
| `Refresh cell cache in nova scheduler` + `kill: Permission denied` | `deploy` | não: repetir ou sinal à mão | [Cache de células do Nova](#cache-de-células-do-nova-kill-permission-denied) |
| `Unable to bind to port: Cannot assign requested address` (`nova_libvirt` `Exited (6)`) | depois de reboot | não: `./larcerto.sh start` | [Reboot](#depois-de-um-reboot-nova_libvirt-parado) |
| `Nao encontrei uma instalacao anterior` | `start-app` | não: terminar o `all` | [Reboot](#depois-de-um-reboot-nova_libvirt-parado) |
| `interface dummy1 does not support multicast` | `deploy` | não: `./larcerto.sh dummy0` | [Multicast da dummy1](#vip-não-sobe-multicast-da-dummy1) |
| `Falta: certutil` | `cert trust` | não: `sudo apt install libnss3-tools` | [Certificado no navegador](#certificado-no-navegador) |
| `Falta: .../ca.crt: a CA nasce na etapa nuvem` | `cert trust` | sim, ao terminar | [Certificado no navegador](#certificado-no-navegador) |

## Pacotes do sistema faltando

```
Falta no sistema: python3-dev (sem Python.h)
Instale (uma vez) e rode de novo: sudo apt install ...
```

- **Causa:** o `venv` precisa de pacotes do sistema para criar o ambiente do Kolla.
- **O que fazer:** rode a linha `sudo apt install ...` que ele mostrou e depois `./larcerto.sh all --from venv`.

## Hostname resolvendo para 127.0.1.1

```
Erro: o hostname '<nome>' resolve para '127.0.1.1', mas o Kolla exige so o IP da dummy1 (10.99.0.1).
```

Ou, no `prechecks` do RabbitMQ: `Hostname has to resolve uniquely to the IP address of api_interface`.

- **Causa:** o Ubuntu põe `127.0.1.1 <nome>` no `/etc/hosts`; o Kolla exige o IP da `dummy1`.
- **O que fazer:** o `all` resolve na etapa `bootstrap-servers`, que grava `10.99.0.1 <nome>` no
  `/etc/hosts`. Se você rodou as etapas à mão: `./larcerto.sh bootstrap-servers` e depois
  `./larcerto.sh all --from prechecks`.
- **Conferir:** `getent ahostsv4 "$(hostname)"` deve mostrar só `10.99.0.1`.

## Kolla quebrado: containers sem imagem

```
Error response from daemon: NotFound: snapshot <id> does not exist: not found
failed to start containers: <ids>
```

Ou, no `prechecks`: `NotFound: container "<id>" in namespace "moby": not found`.

- **Causa:** as imagens do Kolla sumiram do Docker (`docker images` mostra quase nada) e os containers
  apontam para camadas que não existem mais. Visto em 27/11/2026; a remoção não ficou nos logs.
- **O que fazer:** `./larcerto.sh all --from limpa-kolla`. A etapa `limpa-kolla` apaga só os containers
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
- **O que fazer:** `./larcerto.sh all --from limpa-kolla`. A etapa imprime uma linha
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
  ./larcerto.sh all --from prechecks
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
- **O que fazer:** rode o `all` num **terminal fora do VS Code** (o Terminal do sistema), ou esqueça a
  senha do `sudo` antes:

  ```bash
  sudo -k
  ./larcerto.sh all --from deploy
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

E, se você rodar o `all` em seguida, o `prechecks` para em `Checking that host libvirt is not running`.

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
    ./larcerto.sh all --from deploy   # termina o OpenStack e sobe a app
    ```

  - Não rode o `all` desde o começo com a nuvem no ar: o `prechecks` foi feito para antes do `deploy` e
    tropeça nos serviços que já estão rodando (porta `8000` do Heat, sockets do libvirt).
- **Se o `nova_libvirt` continuar `Exited`:** `docker start nova_libvirt`.

## VIP não sobe: multicast da dummy1

```
docker logs keepalived: interface dummy1 does not support multicast
```

- **Causa:** a `dummy1` nasce sem a flag `MULTICAST`, e o keepalived anuncia o VIP por VRRP multicast.
- **O que fazer:** `./larcerto.sh dummy0` (liga o multicast e reinicia o keepalived) e depois
  `./larcerto.sh all --from deploy`.

## Certificado no navegador

```
Falta: certutil -> sudo apt install libnss3-tools
Falta: .../ansible/files/pki/ca.crt: a CA nasce na etapa nuvem. Termine o ./larcerto.sh all (ou install-app) e rode de novo.
```

- **`certutil` faltando:** `sudo apt install libnss3-tools` e de novo `./larcerto.sh cert trust`.
- **`ca.crt` faltando:** a CA LarCerto só existe depois da etapa `nuvem`. Termine o `all` e rode o
  `cert trust` por último, com o navegador fechado.

## Avisos normais (não são erro)

- **`Timeout when waiting for search string MariaDB in 10.99.0.1:3306` seguido de `...ignoring`:** o Kolla
  só verifica se o banco já está no ar (tarefa com `ignore_errors`). Num lab de um nó só, ele sobe o
  MariaDB de novo sobre o mesmo volume.
- **`WARNING: IPv4 forwarding is disabled. Networking will not work.`:** sem `sudo` liberado, o
  `larcerto.sh` vira root por um container `alpine` descartável, e o Docker avisa que esse container não
  terá rede (`"ip-forward": false`, gravado pelo Kolla). Esse container não precisa de rede.
- **`pulado: host ja preparado para o Kolla`:** o `all` viu que o Docker e o hostname já estão certos e
  não rodou o `bootstrap-servers`.
- **`limpa-kolla: nada a limpar`:** não havia Kolla quebrado.

## Outros

Problemas de OVS, cabo, Horizon `409`, troca de rede e `dnsmasq`: tabela
[Troubleshooting do README](../README.md#troubleshooting-via-larcertosh).
