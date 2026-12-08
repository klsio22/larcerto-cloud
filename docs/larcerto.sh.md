# `larcerto.sh`

Entrypoint único do lab AIO (dummy0, OVS host, testes, stop/start, fixes e deploy Kolla).

```bash
./larcerto.sh <comando> [opções]
```

Código: [`../larcerto.sh`](../larcerto.sh). O `larcerto.sh` só carrega os módulos de `scripts/` com `source`, imprime o `usage` e despacha o comando.

## Arquivos dos scripts

A descrição de cada arquivo fica aqui, e não em comentários no meio do código. Nos scripts sobra
só uma linha de cabeçalho por arquivo e o "porquê" que o código não mostra, sempre em inglês (spec
`lab-comentarios`). As mensagens que os scripts imprimem continuam em pt-BR.

| Arquivo | Quem usa | O que faz |
|---------|----------|-----------|
| [`larcerto.sh`](../larcerto.sh) | o aluno | entrada única: carrega os módulos, imprime o `usage` e despacha o comando; nomes antigos viram apelidos com aviso |
| [`scripts/common.sh`](../scripts/common.sh) | todos os módulos | `step`, `run_as_root` (root sem senha: `NOPASSWD`, senão Docker+`nsenter`, senão `sudo` interativo), `docker_cmd`, `read_globals` e `stop_host_libvirt` (para o libvirt do host sem `disable`: volta no boot) |
| [`scripts/lab/rede.sh`](../scripts/lab/rede.sh) | `larcerto.sh` | `dummy0` (Neutron), `dummy1` (rede só do host, com o VIP; o IP do host é `<3 primeiros octetos do VIP>.1/24`), `fix-wired`, `ext-net` (NAT das floating IPs pela placa da rota padrão, regras com comentário para remover depois) e `dns-host` (split DNS de `*.larcerto.com.br` para a VM `dns`, não persiste no reboot); `wait_vip` espera o Keystone no VIP (`VIP_WAIT`, padrão 90 s) |
| [`scripts/lab/ovs.sh`](../scripts/lab/ovs.sh) | `larcerto.sh` | `fix-ovs`, `test-ovs`, leitura das portas da `br-ex` (`warn` ou `fail` quando a placa de gerência está nela) e `rede_vms_ok` (checagem da etapa `infra`: agente OVS e portas do `br-int` na VLAN 4095) |
| [`scripts/lab/ciclo.sh`](../scripts/lab/ciclo.sh) | `larcerto.sh` | `prep`, `status`, `start`, `stop`, `fix-horizon`; o `start` corrige o grupo do `/dev/kvm` (regra udev do Kolla com `GROUP=42427`) e reinicia o `nova_libvirt` se ele estava preso ao `virtlogd` do host |
| [`scripts/lab/install.sh`](../scripts/lab/install.sh) | `larcerto.sh` | `install` (7 etapas), `up` (13), `install-app`, `start-app`, `recreate-app` e `clear-all`; cada etapa roda numa subshell e, se falhar, imprime o bloco de falha: `Dica:` (o que houve), `Para ver:` (comandos para investigar) e `Para continuar:` (o que rodar antes de retomar com `--from`) |
| [`scripts/lab/cert.sh`](../scripts/lab/cert.sh) | `larcerto.sh` | `cert status` (só lê; sai 1 se falta arquivo, 2 se a cadeia não confere, venceu ou o `web` serve outro), `renew` (`--new-ca` faz cópia de `files/pki/` antes), `trust` (importa a CA nos bancos NSS do usuário e cria o `~/.pki/nssdb` dos Chromium nativos) e `cloud` (emite na VM `ca` o certificado do Horizon e entrega ao HAProxy do Kolla como `haproxy.pem`) |
| [`scripts/lab/clean.sh`](../scripts/lab/clean.sh) | `larcerto.sh` (`clean-kolla` e etapa do `install`) | tira do caminho restos de um Kolla quebrado que travam o `prechecks`: containers do Kolla cuja imagem sumiu, processos de container que o Docker esqueceu (num `docker-<id>.scope`, segurando portas do VIP) e sockets órfãos do libvirt em `/run/libvirt`; nunca apaga volumes |
| [`scripts/lab/imagem.sh`](../scripts/lab/imagem.sh) | `cloud/project.sh` | imagem do Ubuntu conferida pela assinatura do `SHA256SUMS` e pelo hash (ver [Segurança do lab](nuvem-larcerto.md#segurança-do-lab)) |
| [`scripts/lab/vms.sh`](../scripts/lab/vms.sh) | `larcerto.sh` | `vms`: lista as VMs do projeto `larcerto` pela API (o floating IP muda a cada `apply`), só leitura |
| [`scripts/kolla/kolla.sh`](../scripts/kolla/kolla.sh) | `larcerto.sh` | `venv` (cria o venv do Kolla e o `passwords.yml` só se faltar), `bootstrap-servers`, `prechecks`, `pull`, `deploy`, `post-deploy`, `stop-kolla`; confere o hostname e devolve ao usuário os `openrc`/`clouds.yaml` que o `post-deploy` grava como root |
| [`scripts/kolla/zorin_facts.py`](../scripts/kolla/zorin_facts.py) | `scripts/kolla/kolla.sh` | ajusta os facts do Ansible coletados no Zorin para o Kolla tratar como Ubuntu Noble; sem o fact `service_mgr`, assume `systemd` |
| [`cloud/project.sh`](../cloud/project.sh) | etapa `project` do `up` | como admin (idempotente): rede externa `public`, flavor `ds1G`, imagem `ubuntu-22.04`, projeto `larcerto`, grupo `devops` + usuário `devops1` e quotas; gera `cloud/secrets/clouds.yaml` (fora do git) para o Terraform |
| [`tests/cloud-checks.sh`](../tests/cloud-checks.sh) | etapa `checks` do `up` e o aluno | provas só de leitura com a nuvem montada (`bash tests/cloud-checks.sh [check ...]`) |
| [`tests/app-checks.sh`](../tests/app-checks.sh) | só o aluno | provas da app local (Compose em `app/`); apaga os dados do Compose local. Desfazer: `docker compose -f app/compose.yml down -v --rmi local` (e `docker image rm mariadb:12.3 php:8.4-apache php:8.4-cli`) |

Os arquivos de `scripts/` só definem funções e variáveis: nada roda ao carregá-los.

## Variáveis e paths

| Variável | Valor | Uso |
|----------|-------|-----|
| `SCRIPT_DIR` | raiz do repo | Base dos scripts |
| `GLOBALS_YML` | `kolla-config/globals.yml` | Lê `network_interface`, `neutron_external_interface` e `kolla_internal_vip_address` (definido em `scripts/common.sh`) |
| `DOCKER` | array (`docker` ou `sudo docker`) | Preenchido por `init_docker` |

## Helpers internos

### Em `scripts/common.sh` (compartilhados)

- `step <texto>` — imprime o cabeçalho de etapa `==> <texto>`.
- `read_globals <key> <default>` — lê linha ativa `key: value` em `globals.yml` (ignora comentários); imprime o default se ausente.
- `stop_host_libvirt` — se alguma unidade do libvirt do host (`libvirtd.socket`, `libvirtd`, `virtlogd.socket`, `virtlogd`) está ativa, roda `systemctl stop` nas quatro com `run_as_root` (root) e imprime `libvirt do host parado (conflita com o nova_libvirt)`. Só `stop`, nunca `disable`: o libvirt do host volta no próximo boot. Com `AUTO_STOP_HOST_LIBVIRT=false` não mexe e avisa `AVISO: libvirt do host ativo; as VMs podem nascer em ERROR`. Se o `stop` não pegar (sem root), avisa `AVISO: o libvirt do host continua ativo (o stop precisa de root)...` e o `start` não reinicia os containers. Usada pelo `start` e pelas etapas do Kolla. Para devolver o libvirt ao host: `sudo systemctl start libvirtd.socket virtlogd.socket` (enquanto ele estiver ativo, VMs novas do OpenStack nascem em `ERROR`; o próximo `larcerto.sh start` para de novo).

  Por quê: o `nova_libvirt` compartilha o `/run` do host. Com o `virtlogd` do host ativo (ele sobe no boot), é ele quem atende o libvirt do Kolla, não acha `/var/lib/nova/instances/<id>/console.log` (que só existe no volume do container) e as VMs nascem em `ERROR` ("Exceeded maximum number of retries").

### `run_as_root` (`scripts/common.sh`)

Executa um comando como root, nesta ordem:

1. Já é root (`EUID == 0`)
2. `sudo -n` (NOPASSWD)
3. Docker privilegiado + `nsenter -- <cmd>` no PID 1 (grupo `docker`)
4. `sudo` interativo (pede senha)

### `init_docker` / `docker_cmd` (`scripts/common.sh`)

- `init_docker` — define `DOCKER=(docker)` ou `DOCKER=(sudo docker)`; falha se nenhum tiver acesso.
- `docker_cmd` — chama `init_docker` e executa `"${DOCKER[@]}" "$@"`.

### `list_kolla_unit_files`

Lista unidades systemd `kolla-*.service` via `systemctl list-unit-files` (visível mesmo depois de disable/reboot). Usado por `stop` e `start`.

### `network_iface` / `external_iface` / `vip_address`

Leem `globals.yml` via `read_globals`:

- `network_iface` — `network_interface` (default `dummy1`).
- `is_virtual_iface` — interface sem placa por trás (sem `/sys/class/net/<if>/device`; `SYS_CLASS_NET` troca a pasta nos testes).
- `host_net_cidr` — IP do host na rede do VIP: `<3 primeiros octetos do VIP>.1/24` (`10.99.0.1/24`).
- `kolla_check_hostname` (`scripts/kolla/kolla.sh`) — antes do `prechecks` e do `deploy`, só leitura: o hostname (nome curto) tem de resolver (`getent ahostsv4`) só para o primeiro IPv4 do `network_interface`, como exige o precheck do rabbitmq. Senão: `Erro: o hostname ... resolve para ...` + `Rode ./larcerto.sh bootstrap-servers` e sai 1, sem chamar o kolla-ansible. Sem IP na interface, não checa.
- `host_net_up` — sempre: se `IP_NONLOCAL_BIND_FILE` (padrão `/proc/sys/net/ipv4/ip_nonlocal_bind`) não é `1`, roda `sysctl -w net.ipv4.ip_nonlocal_bind=1` como root (sem ele o haproxy não abre o VIP e o keepalived não põe o VIP sem o haproxy; o Kolla grava isso no `/etc/sysctl.conf`, que nem toda distro lê no boot; não persiste). Com `network_interface` `dummy*`: cria a interface, põe `host_net_cidr` (sem duplicar), liga o `multicast` (o VRRP do keepalived precisa; sem ele o keepalived desliga o VIP, e se o keepalived já estiver no ar é reiniciado) e sobe; placa física: nada. Chamado pelo `dummy0`, `prep` e `start`, e antes do kolla-ansible no `bootstrap-servers`, `prechecks` e `deploy` (máquina nova sem `prep`).
- `uplink_iface` — placa da rota padrão (`ip route get 1.1.1.1`): saída do NAT das VMs.
- `external_iface` — `neutron_external_interface` (default `dummy0`).
- `vip_address` — `kolla_internal_vip_address` (default `10.99.0.250`).

### `ovs_db_running` / `br_ex_ports` / `mgmt_on_br_ex`

- `ovs_db_running` — true se o container `openvswitch_db` estiver Up.
- `br_ex_ports` — lista portas do bridge `br-ex` via `ovs-vsctl` no container.
- `mgmt_on_br_ex` — true se a NIC de gestão (`network_iface`) estiver em `br-ex`.
- `print_br_ex_ports` — imprime as portas de `br-ex` indentadas, ou `(vazio)`.

### `warn_or_fail_mgmt_on_br_ex`

Modo `warn` ou `fail`. Lista portas de `br-ex`; se a NIC de gestão estiver lá, avisa (e falha no modo `fail`). Sugere `./larcerto.sh fix-wired`.

### `usage`

Imprime help CLI (`help` / `-h` / `--help`).

### `cmd_kolla`

Chama `kolla_run <ação>` de [`scripts/kolla/kolla.sh`](../scripts/kolla/kolla.sh). Se o Kolla falhar, o `larcerto.sh` sai com o mesmo código. Se a ação for `deploy` ou `post-deploy` e o Kolla terminar com sucesso, roda `cmd_fix_wired` automaticamente (NIC de gestão fora do `br-ex`); se o `fix-wired` falhar, imprime `AVISO` no stderr e sai com 0, porque o deploy deu certo.

---

## Comandos públicos

| CLI | Função | O que faz |
|-----|--------|-----------|
| `venv` | `cmd_venv` (`scripts/kolla/kolla.sh`) | Cria o venv do Kolla em `VENV_PATH` com os comandos do quickstart (`python3 -m venv`, `pip install -U pip`, kolla-ansible `@master`, `python-openstackclient` com constraints `master`, `docker`, `dbus-python`, `kolla-ansible install-deps`) e gera `kolla-config/passwords.yml` com `kolla-genpwd` se faltar (modo `600`; existente não é tocado). Só refaz o que falta; a marca `${VENV_PATH}/.larcerto-venv` diz que terminou (`venv OK: ... (ja estava)`). Antes, confere `ensurepip` (`python3-venv`), `Python.h` (`python3-dev`), `git` e `gcc`: se falta, imprime `Falta no sistema:` e a linha do `sudo apt install` e sai 1, sem criar nada e sem rodar `sudo`. Python fora de 3.12/3.13: `AVISO:` e segue |
| `prep` | `cmd_prep` | `dummy0` + `fix-ovs`; imprime próximo fluxo |
| `dummy0` | `cmd_dummy0` | Cria/ativa a interface externa (`dummy0` ou valor de `globals.yml`) |
| `fix-ovs` | `cmd_fix_ovs` | Para OVS do host, limpa `/run/openvswitch`, remove containers OVS Kolla |
| `fix-wired` | `cmd_fix_wired` | Tira `network_interface` de `br-ex` e, se ela for placa física, reativa a conexão no NetworkManager; virtual (`dummy1`, padrão): `pulado:` |
| `test-ovs` | `cmd_test_ovs` | Healthcheck rápido OVS (host, containers, `ovs-vsctl`, alerta cabo em `br-ex`) |
| `fix-horizon` | `cmd_fix_horizon` | Remove container `horizon` (resolve 409 Conflict no recreate) |
| `status` | `cmd_status` | Estado: interfaces, OVS, Horizon, HTTP no VIP |
| `stop` | `cmd_stop` | Para `kolla-*`, desabilita autostart no boot e para containers |
| `start` | `cmd_start` | Sobe o lab já deployado: `dummy0` e `dummy1` + `kolla-*` + `ext-net` + `fix-wired` |
| `ext-net` | `cmd_ext_net` | IP `172.24.4.1/24` na `br-ex` + NAT/FORWARD pela placa da rota padrão (`ip route get 1.1.1.1`, cabo ou Wi-Fi): floating IPs alcançáveis do host e VMs com internet. Rodar de novo depois de trocar de rede tira as regras da placa antiga. Sem rota padrão: `Erro: sem rota padrao`, sai 1. `--down` desfaz |
| `dns-host` | `cmd_dns_host` | Split DNS do host: só `~larcerto.com.br` na `br-ex` vai para a VM `dns` (`--down` desfaz) |
| `install-app` | `install_app` (`scripts/lab/install.sh`) | Confere os pré-requisitos (instala o Terraform se faltar; cria a chave SSH do lab `~/.ssh/larcerto_ed25519` e o `secrets.yml` com senha aleatória se faltarem, sem sobrescrever o que existe) e sobe nuvem + app em 8 etapas (`--from <etapa>` continua de uma etapa); para na que falhar e mostra como continuar |
| `start-app` | `start_app` (`scripts/lab/install.sh`) | Religa uma instalação existente: `start`, VMs `SHUTOFF`, `dns-host` e `checks`; sem `project`, Terraform ou Ansible |
| `recreate-app` | `recreate_app` (`scripts/lab/install.sh`) | `./larcerto.sh recreate-app [--yes]`: pede para digitar `larcerto` (o `--yes` pula), depois `prereqs` → `start` → `destroy` (`terraform destroy -auto-approve` como `devops1`) → `terraform` → `infra` → `app` → `dns-host` → `checks`; termina com `Recriado em <M>min<S>s` (do `destroy` ao `checks`). Falhou: mostra a etapa e `install-app --from <etapa>` (ou `recreate-app`, se foi o `destroy`). Usa root no `start` (libvirt, `dummy0`, `ext-net`) e no `dns-host` (`resolvectl`), pelo `run_as_root`: sem sudo NOPASSWD e sem grupo `docker`, o `sudo` pede a senha |
| `cert` | `cert_main` (`scripts/lab/cert.sh`) | Certificado da LarCerto. `status` (padrão): CN, SAN, validade, `openssl verify` e se o `web` serve o mesmo (exit 0; 1 se falta arquivo; 2 se a cadeia não confere, expirou ou o `web` serve outro). `renew`: `site.yml --limit ca,web -e cert_renew=true` (mesma CA). `renew --new-ca [--yes]`: pede `nova-ca`, copia `files/pki/` para `backup-<data>/` e roda com `ca_new=true`. `trust`: `certutil -A` em cada banco NSS do usuário (sem `sudo`; sai 1 se um banco falha). `cloud` (`./larcerto.sh cert cloud`): se `files/pki/cloud.crt` falta ou não confere com a CA, `site.yml --limit ca -e cert_cloud=true` (SAN `cloud` e `horizon`); depois grava `/etc/kolla/haproxy/haproxy.pem` (cert + CA + chave, root 600, pelo `run_as_root`), e, se o frontend 443 já existe, roda `docker restart haproxy`; senão pede o `deploy` que cria o frontend 443 de `https://cloud.larcerto.com.br`; o `status` ganha o bloco `Horizon (cloud)` |
| `vms` | `cmd_vms` (`scripts/lab/vms.sh`) | VMs do projeto `larcerto` pela API, como `devops1`: nome, status, IP privado, floating IP (o IP em `172.24.4.0/24`) e uma linha de `ssh` por VM `ACTIVE` com floating IP. Só `server list`. Sai 1 se falta `cloud/secrets/clouds.yaml`, o cliente `openstack` do venv ou a API não responde |
| `bootstrap-servers` | `cmd_kolla bootstrap` | → `kolla_run bootstrap` (`kolla-ansible bootstrap-servers`), sem condição |
| `bootstrap` | `cmd_kolla bootstrap` | nome antigo do `bootstrap-servers`: imprime `AVISO: bootstrap agora e bootstrap-servers` e roda o mesmo |
| `clean-kolla` | `cmd_clean_kolla` (`scripts/lab/clean.sh`) | Kolla quebrado: (1) containers com o label `kolla_version` cuja imagem não existe (`docker image inspect` falha): para o `docker-<id>.scope` se ativo e faz `docker rm -f` (`apagado: <nome> (imagem ausente)`); (2) `docker-<id>.scope` ativo com `<id>` fora do `docker ps -aq --no-trunc` e `kolla_start` no `systemd-cgls`: `systemctl stop` como root (`encerrado: <scope> (processo orfao do Kolla)`). Nunca apaga volumes nem toca em container com imagem ou scope de outro programa. Nada: `clean-kolla: nada a limpar` (3) sockets em `LIBVIRT_RUN_DIR` (padrão `/run/libvirt`) que o `nova_libvirt` deixou ao morrer (ele divide o `/run` com o host): apaga como root só se o `nova_libvirt` não roda, nenhum libvirt do host está ativo (serviço ou processo) e ninguém escuta neles (`ss -xl`); o `prechecks` acusava `Checking that host libvirt is not running`. Se o `prechecks` falha no `install`, a dica continua do `clean-kolla` |
| `limpa-kolla` | `larcerto.sh` | apelido do nome antigo do `clean-kolla`: imprime `AVISO: limpa-kolla agora e clean-kolla; rodando o mesmo` (stderr) e roda o mesmo |
| `prechecks` | `cmd_kolla` | → `kolla_check_hostname` + `kolla_run prechecks` |
| `deploy` | `cmd_kolla` | → `kolla_check_hostname` + `kolla_run deploy` + `fix-wired` + `ext-net` |
| `post-deploy` | `cmd_kolla` | → `kolla_run post-deploy` + `fix-wired` + `ext-net` |
| `install` | `run_install` (`scripts/lab/install.sh`) | `./larcerto.sh install [--from <etapa>]`: instala e configura, baixa as imagens e confere o host, sem subir a nuvem. 7 etapas (`venv prereqs prep bootstrap-servers clean-kolla prechecks pull`): `venv` (`cmd_venv`, pronto: `(ja estava)`), `prereqs` (Terraform, cliente `openstack`, chave do lab e `secrets.yml`; aqui **não** exige containers do Kolla, que só existem depois do `deploy`), `prep`, `bootstrap-servers` (só se `kolla_host_preparado` falha; senão `pulado: host ja preparado para o Kolla`), `clean-kolla`, `prechecks` e `pull` (`kolla-ansible pull` como root, pelo `kolla_run_step`, com `-i`, `--configdir`, `--passwords` e `PYTHONDONTWRITEBYTECODE=1`: só baixa, nenhum container muda; ~11 GB na primeira vez). Nunca roda `deploy`, `post-deploy`, `destroy` nem `terraform`. Fim: `Instalado. Para subir a nuvem e a app: ./larcerto.sh up`. Falhou: mostra a etapa e `install --from <etapa>`. Repetir é seguro |
| `up` | `run_up` (`scripts/lab/install.sh`) | `./larcerto.sh up [--from <etapa>]`: sobe a nuvem e a app. 13 etapas (`ready deploy post-deploy start project terraform infra app dns-host checks cert-cloud deploy-https https-cloud`). `ready` (`step_ready`) só lê: confere a marca `.larcerto-venv` do venv, o Terraform, `~/.ssh/larcerto_ed25519`, `secrets.yml` e `passwords.yml` (só a existência, nunca o conteúdo) e `kolla_host_preparado`; se faltar algo, imprime `Falta: <o que> -> rode ./larcerto.sh install`, sai com código diferente de 0 e nenhuma etapa do Kolla roda. Nada é instalado nem criado. `infra` (`step_infra`) confere antes do Ansible a rede das VMs (`rede_vms_ok`, `scripts/lab/ovs.sh`, só leitura): `neutron_openvswitch_agent` `healthy` e nenhuma porta do `br-int` com `tag 4095`, até 12 tentativas a cada 5 s (`REDE_VMS_TENTATIVAS`); ok imprime `Rede das VMs ok (agente OVS healthy, nenhuma porta na VLAN 4095)`, senão `Rede das VMs quebrada: <motivo>` no stderr, sem rodar o Ansible, e a dica traz `docker restart neutron_openvswitch_agent` (a mesma checagem vale no `install-app` e no `recreate-app`). Fim (igual no `start-app`, `install-app` e `recreate-app`): `Pronto. Abra https://larcerto.com.br` , `Painel: http://<VIP>` (abre sem o `cert trust`) e `Painel com HTTPS: https://cloud.larcerto.com.br (depois de ./larcerto.sh cert trust)`. Falhou: `up --from <etapa>` |
| `all` (removido) | `case` do `larcerto.sh` | nota de histórico (spec `lab-sem-all`): o `all` não sobe mais nada; imprime no stderr `O all foi removido: rode ./larcerto.sh install e depois ./larcerto.sh up` e sai 1, com ou sem `--from`. As 20 etapas que ele rodava são o `install` (7) seguido do `up` (13), sem apagar dados. Em ordem: `venv` → `prereqs` → `prep` → `bootstrap-servers` → `clean-kolla` → `prechecks` → `pull` → `ready` → `deploy` → `post-deploy` → `start` → `project` → `terraform` → `infra` → `app` → `dns-host` → `checks` → `cert-cloud` → `deploy-https` → `https-cloud`. `venv` chama o `cmd_venv` (pronto: `(ja estava)`). `bootstrap-servers` (`step_bootstrap_servers`) só roda o `kolla-ansible bootstrap-servers` se `kolla_host_preparado` falha: `DOCKER_DAEMON_JSON` (padrão `/etc/docker/daemon.json`) sem `"bridge": "none"` ou `kolla_check_hostname` falhando; senão `pulado: host ja preparado para o Kolla`. `clean-kolla` chama o `cmd_clean_kolla`. `project` roda o `cloud/project.sh` (nomes antigos `projeto` e `bootstrap`, apelido: `--from projeto` e `--from bootstrap` ainda são aceitos, com `AVISO`, como `--from project`; `--from nuvem` vale `infra` e `--from limpa-kolla` vale `clean-kolla`, também com `AVISO`). Cada fase aceita só as etapas dela no `--from`. Falhou: mostra a etapa e `install --from <etapa>` ou `up --from <etapa>`, conforme a fase. Repetir o `up` com a nuvem no ar corta a rede das VMs até o `deploy` recriar o OVS |
| `clear-all` | `clear_all` (`scripts/lab/install.sh`) | `./larcerto.sh clear-all [--yes] [--keep-images]`: **apaga** o projeto inteiro e deixa a máquina como nova, sem subir nada de volta (não é um reinício; para subir de novo, `./larcerto.sh install` e depois `./larcerto.sh up`). Sem `--yes`, mostra o que sai e o que fica e pede para digitar yes (qualquer outra resposta cancela); um argumento desconhecido sai 1 com o uso. Etapas, nesta ordem: `start` (só com containers do Kolla e `terraform/terraform.tfstate`: a API precisa responder) → `destroy-app` (`terraform destroy -auto-approve` como `devops1`) → `dns-host` (`resolvectl revert br-ex`) → `ext-net` (`ext-net --down`, se a `br-ex` existe) → `kolla` (`kolla-ansible destroy --yes-i-really-really-mean-it`, sem `--include-images`: containers, volumes e `/etc/kolla/<serviço>`; pula se já não há container, venv nem `passwords.yml`) → `images` (`docker image rm` de cada `quay.io/openstack.kolla/*`, ~11 GB; `alpine` e outras imagens ficam) → `app-local` (containers do projeto Compose `larcerto`, volumes `larcerto_db_data` e `larcerto_uploads`, imagens `larcerto-web` e `larcerto-tests`) → `files` (`terraform/terraform.tfstate` e `terraform/terraform.tfstate.backup`, `ansible/inventory/hosts.ini`, `cloud/secrets/clouds.yaml`, `cloud/secrets/devops1.password`, `kolla-config/clouds.yaml`, `kolla-config/*-openrc*.sh` e tudo em `ansible/files/pki/` menos o `.gitkeep`: a CA morre) → `config` (`kolla-config/passwords.yml`, `ansible/group_vars/all/secrets.yml`, `app/.env`, `~/.ssh/larcerto_ed25519` e `.pub`; só roda depois de `kolla` e `destroy-app` terem passado) → `trust` (`certutil -D` da `CA LarCerto` em cada banco NSS) → `network` (`ip link del` da `network_interface` e da `neutron_external_interface` do `globals.yml`, só se forem do tipo `dummy`) → `tools` (o venv, só se tiver `pyvenv.cfg`, as 8 coleções do `kolla-ansible install-deps` em `~/.ansible/collections`, `~/.local/bin/terraform` e `terraform/.terraform/`) → `wired` (`fix-wired`; pula se a `network_interface` era uma `dummy` já removida). Com `--keep-images`, `images` e `tools` imprimem `pulado: --keep-images` e não apagam nada (a flag vale com ou sem `--yes`; o nome antigo `--manter-imagens` é apelido: avisa `AVISO: --manter-imagens agora e --keep-images; seguindo igual` e segue igual). Ficam só os arquivos do repositório (`globals.yml` e os `*.example` inclusive), os pacotes do sistema e a sua chave SSH pessoal (`~/.ssh/id_ed25519`, nunca tocada). As etapas pulam (`pulado:`) o que já não existe, então um segundo `clear-all --yes` sai 0 e, se uma etapa falhar, `./larcerto.sh clear-all --yes` continua. O `cleanup-host` do Kolla apaga **todos** os network namespaces e as interfaces `tap*`, `brq*` e `vxlan*` do host Se a nuvem não sobe no `start` (Kolla quebrado, API sem resposta), o `start` só avisa (`AVISO: a nuvem nao subiu`), grava a marca `CLEAR_SEM_API` (arquivo temporário, apagado no fim) e o `destroy-app` pula (`pulado: a nuvem nao subiu ...`); o `kolla` apaga as VMs com os containers e volumes |
| `stop-kolla` | `cmd_kolla` | → `kolla_run stop` |
| `help` | `usage` | Ajuda |

### Detalhe por comando

#### `cmd_prep` (`prep`)

1. Chama `cmd_dummy0`
2. Chama `cmd_fix_ovs`
3. Indica o fluxo: bootstrap-servers → prechecks → deploy → post-deploy (ou tudo: `install` e depois `up`)

Usar antes do 1.º deploy ou após conflito com OVS do host.

#### `cmd_dummy0` (`dummy0`)

- Se a interface externa não existir: `ip link add … type dummy`
- Garante que está UP (`ip link set … up`)
- Usa `run_as_root` só quando necessário

#### `cmd_fix_ovs` (`fix-ovs`)

1. `systemctl stop/disable openvswitch-switch` no host
2. Limpa pidfiles/sockets em `/run/openvswitch`
3. `docker rm -f openvswitch_db openvswitch_vswitchd` (recriados no próximo deploy)

#### `cmd_fix_wired` (`fix-wired`)

1. Valida que `network_interface` ≠ `neutron_external_interface`
2. Se `openvswitch_db` estiver Up e a NIC de gestão estiver em `br-ex`: `ovs-vsctl del-port br-ex <nic>`
3. `network_interface` virtual (padrão `dummy1`): imprime `pulado: network_interface virtual (<if>)` e sai 0, sem `nmcli`
4. Placa física: ativa a conexão do NetworkManager (`nmcli connection up` ou `nmcli device connect`)
5. Falha (exit 1) se a NIC física ficar sem IPv4, se as duas interfaces forem iguais ou se não houver `nmcli`

Também roda automaticamente no fim de `deploy` / `up` / `post-deploy` / `start`.

#### `cmd_test_ovs` (`test-ovs`)

Verifica:

- OVS do host **inactive**
- Containers `openvswitch_db` e `openvswitch_vswitchd` Up
- `ovs-vsctl --no-wait show` (mesmo check do Kolla)
- Conteúdo de `/run/openvswitch`
- NIC de gestão **não** em `br-ex` (modo fail)

Exit 1 se algum check falhar.

#### `cmd_fix_horizon` (`fix-horizon`)

`docker rm -f horizon` para desbloquear recreate com erro 409. Depois: `./larcerto.sh deploy`.

#### `cmd_status` (`status`)

Imprime:

- Interfaces lidas de `globals.yml`
- Estado de `dummy0` / cabo
- `openvswitch-switch` no host
- Containers OVS e Horizon
- Aviso se gestão estiver em `br-ex`
- HTTP no VIP Horizon (`http://<kolla_internal_vip_address>/auth/login/`, default `10.99.0.250`)

#### `cmd_stop` (`stop`)

Para o lab de forma que **não volte no boot**. Opções:

| Opção | Efeito |
|-------|--------|
| `--remove` | Após parar, remove todos os containers (`docker rm`); o próximo passo é `deploy` |
| `--disable-kolla-services` | Aceite por compatibilidade; já é o comportamento padrão |

Fluxo: `systemctl stop` + `disable` das unidades `kolla-*` → `docker stop` → `docker update --restart=no` (salvo `--remove`).

Reboot **sem** `stop` continua a subir o lab (unidades Kolla ainda enabled).

#### `cmd_ext_net` (`ext-net`)

Equivalente automatizado do que o professor refaz à mão no DevStack após reboot (M06/M07):

1. Espera a `br-ex` existir (até `EXT_NET_WAIT`, padrão 30 s)
2. `ip addr add 172.24.4.1/24 dev br-ex` (se ainda não tiver) e `ip link set br-ex up`
3. `net.ipv4.ip_forward=1` (se estiver 0)
4. Regras com comentário `lab-ext-net`: `MASQUERADE` de `172.24.4.0/24` saindo pela placa da rota padrão (`ip route get 1.1.1.1`: cabo ou Wi-Fi; nunca a `dummy1`), e `ACCEPT` de/para a `br-ex` na posição 1 da chain `DOCKER-USER` (se o Docker gerir o iptables) ou do `FORWARD`. Neste host o Docker roda com `"iptables": false` e é o **UFW** que deixa o `FORWARD` em `DROP`; depois de um `ufw reload`, se as regras sumirem rode `ext-net`; se ficarem atrás das do UFW rode `ext-net --down` e `ext-net` (o `-C` acha a regra existente e não a recoloca na posição 1)
5. Idempotente: cada regra só é inserida se `iptables -C` não a encontrar; antes, tira as regras `lab-ext-net` que citam outra placa (a rota padrão mudou, cabo ↔ Wi-Fi)
6. Sem rota padrão: `Erro: sem rota padrao`, sai 1, antes de mexer na `br-ex`

`ext-net --down` remove pelo comentário todas as regras `lab-ext-net` (mesmo se a interface mudou) e o IP. Não desfaz `ip_forward`, de que o Docker também depende. Nada disso persiste no reboot; o `start` reaplica. Uma falha em qualquer comando faz o `ext-net` retornar 1 e o `start`/`deploy` mostrar `AVISO`.

#### `cmd_dns_host` (`dns-host`)

`resolvectl dns br-ex <ip>` + `resolvectl domain br-ex ~larcerto.com.br`: só o domínio do lab passa a ser resolvido pela VM `dns`; o resto continua no DNS atual. Sem argumento, lê o IP da VM `dns` de `ansible/inventory/hosts.ini` (gerado pelo Terraform). `--down` faz `resolvectl revert br-ex`. Não persiste no reboot.

#### `cmd_start` (`start`)

Sobe um lab **já deployado**, sem `kolla-ansible deploy`:

1. Falha se não houver containers com label `kolla_version` (ex.: após `stop --remove`)
2. Recria/ativa `dummy0` e `dummy1` (somem no reboot) e liga `net.ipv4.ip_nonlocal_bind` (`host_net_up`)
3. `systemctl reset-failed` e depois `systemctl enable --now` nas unidades `kolla-*` (o `reset-failed` libera uma unidade que o systemd largou com `Start request repeated too quickly`)
4. `stop_host_libvirt` (root): para o libvirt do host, que volta a cada boot; se o `nova_libvirt` já estava Up, reinicia `nova_libvirt` e depois `nova_compute`
5. `docker start` nos containers Kolla ainda parados
6. `cmd_ext_net` (falha vira AVISO)
7. `cmd_fix_wired` (cabo fora do `br-ex`)
8. `wait_vip`: espera o Keystone responder em `http://<VIP>:5000/` (até `VIP_WAIT`, padrão 90 s). Reativar o cabo tira o VIP por alguns segundos (o `keepalived` devolve depois); sem essa espera, o Terraform logo em seguida falha com `no route to host`. Sem resposta no prazo: `AVISO: a API em <VIP>:5000 nao respondeu...` e o `start` sai ≠ 0
9. Mostra `Painel: http://<VIP>` (pelo IP: abre sem DNS e sem certificado) e avisa que o site pede o `start-app` (o `start` não liga as VMs)

---

## Kolla (`scripts/kolla/kolla.sh`)

Os comandos `bootstrap-servers` (ou `bootstrap`), `prechecks`, `deploy`, `post-deploy` e `stop-kolla` rodam `kolla-ansible` com inventário, `kolla-config` e facts do Zorin. Variáveis de ambiente (padrões entre parênteses):

| Variável | Padrão | Uso |
|----------|--------|-----|
| `VENV_PATH` | `$HOME/venvs/kolla` | Venv com `kolla-ansible`, `ansible` e os módulos `docker` e `dbus` (criado por `venv`) |
| `VENV_PYTHON` | `python3` | Python usado pelo `venv` para criar o venv (ex.: `python3.12`) |
| `KOLLA_BIN` | `${VENV_PATH}/bin/kolla-ansible` | Executável do kolla-ansible |
| `INVENTORY` | `all-in-one` | Inventário Ansible |
| `CONFIG_DIR` | `kolla-config` | Pasta com `globals.yml` e demais configs |
| `PASSWORDS_FILE` | `${CONFIG_DIR}/passwords.yml` | Senhas (nunca copiar valores para docs) |
| `EXTRA_VARS` | vazio | Passado com `-e` ao kolla-ansible |
| `FORCE_UBUNTU_FACTS` | `true` | Em Zorin OS, gera facts completos e ajusta distro/família |
| `USE_TEST_IMAGES` | `true` | Adiciona `--use-test-images` no `prechecks` |
| `AUTO_STOP_HOST_LIBVIRT` | `true` | Para o libvirt do host (`stop_host_libvirt`) antes de cada etapa do Kolla e no `start` (conflita com o `nova_libvirt`) |
| `OS_RELEASE` | `/etc/os-release` | Arquivo lido para detectar Zorin |

Ordem das etapas: `bootstrap-servers` (e o apelido `bootstrap`) = `bootstrap-servers` do Kolla; os demais rodam a própria ação. Os arquivos temporários de facts são removidos ao sair do `larcerto.sh`, mesmo se o kolla-ansible falhar.

## Testes

`bash tests/test-scripts.sh [teste ...]` testa `larcerto.sh` e os módulos de `scripts/` com comandos falsos no `PATH` (nada toca o host; não rodar como root).

## Exemplos

```bash
chmod +x larcerto.sh
./larcerto.sh prep
./larcerto.sh bootstrap-servers && ./larcerto.sh prechecks && ./larcerto.sh deploy
./larcerto.sh post-deploy
./larcerto.sh test-ovs
./larcerto.sh fix-wired
./larcerto.sh status
./larcerto.sh stop
./larcerto.sh start
```
