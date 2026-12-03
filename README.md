# LarCerto Cloud — nuvem privada OpenStack (TSI36C-EAD)

Trabalho 1 de Computação em Nuvem (UTFPR, TSI36C): nuvem privada OpenStack com Kolla-Ansible, Terraform e Ansible hospedando o CRUD LarCerto em PHP.

## Primeira vez numa máquina

Antes, confira os [Requisitos](#requisitos) (memória, disco e usuário no grupo `docker`). Depois, dentro desta pasta:

```bash
sudo apt install python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
./larcerto.sh install
./larcerto.sh up
```

O `install` instala e configura (venv, host, imagens do Kolla; baixa ~11 GB) e o `up` sobe tudo: OpenStack, VMs, DNS, CA, app e HTTPS (demora). Rode os dois, nessa ordem, como na seção [Em duas partes](#em-duas-partes-install-e-depois-up). O `sudo apt install` é
o único passo com `sudo` que fica com você (uma vez): o `larcerto.sh` não instala pacotes do sistema. Se o
`install` ou o `up` parar, ele mostra o motivo e como continuar (`./larcerto.sh install --from <etapa>` ou `./larcerto.sh up --from <etapa>`). Para o navegador
confiar no HTTPS, rode `./larcerto.sh cert trust` no fim e feche e abra o navegador (fica de fora do `up`
porque mexe no perfil do navegador). Os comandos avulsos (status, VMs, certificado, parar, apagar) estão em
[Passo a passo (demonstração)](#passo-a-passo-demonstração). Erros prováveis, com a mensagem e o que fazer:
[`docs/erros.md`](docs/erros.md).

## Em duas partes: install e depois up

São duas fases, `install` e depois `up`. Dá para deixar tudo instalado com calma antes
(inclusive o download das imagens) e, no dia da apresentação, só subir. O antigo `./larcerto.sh all` foi removido: ele só diz para rodar estes dois.

```bash
./larcerto.sh install   # instala e configura (7 etapas), baixa as imagens do Kolla e confere o host; não sobe nada
./larcerto.sh up        # sobe a nuvem e a app (13 etapas), numa máquina em que o install já foi feito
```

- `install`: `venv prereqs prep bootstrap-servers clean-kolla prechecks pull`. Termina com
  `Instalado. Para subir a nuvem e a app: ./larcerto.sh up`. Pode ser repetido: o que já está pronto é pulado.
- `up`: `ready deploy post-deploy start project terraform infra app dns-host checks cert-cloud deploy-https https-cloud`.
  A primeira etapa, `ready`, só confere o `install` (venv, Terraform, chave do lab, `secrets.yml`,
  `passwords.yml` e o host preparado): se faltar algo, ela para antes do `deploy` com `Falta: ...` e
  `rode ./larcerto.sh install`. Termina com `Pronto. Abra https://larcerto.com.br`.
- Se uma etapa falhar, a dica "Para continuar" mostra o comando da fase em que você está
  (`./larcerto.sh install --from <etapa>` ou `./larcerto.sh up --from <etapa>`).
- Os nomes das etapas, do comando `clean-kolla` e da opção `--keep-images` são em inglês. Os nomes
  antigos (`limpa-kolla`, `projeto`, `nuvem`, `--manter-imagens`) ainda funcionam como apelido, com um `AVISO`.

## Pacotes do sistema: instalar e remover

O lab usa estes pacotes do sistema (`apt`). O `./larcerto.sh clear-all` **não** os remove: eles ficam
para o próximo `install`, e remover pacote pede `sudo` e pode quebrar outros programas.

```bash
sudo apt install python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
sudo apt remove python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
```

Antes de remover, confira: `git` e `gcc` costumam ser usados por outros programas (o `git` é o que
você usa nos seus repositórios); remova só o que tem certeza de que não precisa. O Docker, o bloco do
`/etc/hosts` e o `/etc/docker/daemon.json` que o `bootstrap-servers` mexeu também ficam no sistema: veja
[O que o lab muda no seu PC](#o-que-o-lab-muda-no-seu-pc-e-como-desfazer) para desfazer à mão.

## Trabalho 1 — LarCerto

Passo a passo da nuvem do trabalho (rede externa, projeto, VMs, DNS, CA, HTTPS): [`docs/nuvem-larcerto.md`](docs/nuvem-larcerto.md). O CRUD (PHP 8.4 + MariaDB 12.3, MVC, CSS e JavaScript próprios, fotos dos imóveis) roda também sem a nuvem, num Docker Compose local (`bash app/run.sh setup`; o mesmo script serve na VM `web`): [`app/README.md`](app/README.md).

### Endereços (nuvem e app no ar)

| O quê | Endereço | Login |
|-------|----------|-------|
| App LarCerto | https://larcerto.com.br (http redireciona para https) | — |
| Painel OpenStack (Horizon) | https://cloud.larcerto.com.br | `devops1` (projeto `larcerto`); senha em `cloud/secrets/devops1.password` |
| Horizon como admin | https://cloud.larcerto.com.br | `admin`; senha `keystone_admin_password` em `kolla-config/passwords.yml` |

Os nomes resolvem pela VM `dns` (`./larcerto.sh dns-host`, feito pelo `up` e pelo `start-app`) e o cadeado
depende da CA LarCerto no navegador (`./larcerto.sh cert trust`). O IP do VIP, `http://10.99.0.250`, só
serve antes disso: logo depois do `deploy`, quando ainda não existem as VMs `dns` e `ca`.

Senhas, CLI do OpenStack (admin e `devops1`), estado do lab e SSH nas VMs:
[Comandos úteis](docs/nuvem-larcerto.md#comandos-úteis).

## Fontes

1. **Videoaulas 06–10** da disciplina (Computação em Nuvem); o mapa aula → passo está em [`docs/topologia-aio.md`](docs/topologia-aio.md)
2. **Enunciado** — [`docs/enunciado-trabalho-1.md`](docs/enunciado-trabalho-1.md) (REQ01–REQ24; substitutivo + REQ25)
3. **OpenStack com containers** — [`docs/kolla-ansible-quickstart.md`](docs/kolla-ansible-quickstart.md)
4. **Portas dos containers** — [`docs/ports.md`](docs/ports.md)
5. **Topologia AIO** — [`docs/topologia-aio.md`](docs/topologia-aio.md)

Não inventar passos além das aulas e do enunciado. Se faltar transcrição, avisar.

## Estrutura e para que serve cada ficheiro

```
larcerto-cloud/
  README.md
  larcerto.sh
  all-in-one                 # inventário Ansible (usado pelo scripts/kolla/kolla.sh)
  scripts/                   # módulos do lab: common.sh, lab/ (rede, ovs, ciclo, install, cert, vms), kolla/ (kolla.sh, zorin_facts.py)
  tests/                     # test-scripts.sh (sem tocar no host), app-checks.sh (Compose local) e cloud-checks.sh (nuvem montada)
  cloud/project.sh           # admin: rede public, flavor, imagem, projeto larcerto, devops1
  terraform/                 # infra do projeto larcerto (4 VMs, redes, SGs, floating IPs)
  ansible/                   # configuração das VMs: dns, ca, db, web
  app/                       # CRUD LarCerto em MVC: backend/, frontend/, public/, sql/ + compose.yml (ambiente local)
  docs/                      # toda a documentação de apoio
    README.md                # índice
    enunciado-trabalho-1.md
    nuvem-larcerto.md        # passo a passo do Trabalho 1
    topologia-aio.md         # topologia (REQ09) e mapa aula → passo
    kolla-ansible-quickstart.md
    ports.md
    larcerto.sh.md · kolla-config-scripts.md · horizon-theme-lux.md
  kolla-config/
    globals.yml
    passwords.yml            # fora do git: kolla-genpwd (ver abaixo)
    clouds.yaml              # gerado no post-deploy
    admin-openrc.sh          # gerado no post-deploy
    admin-openrc-system.sh   # gerado no post-deploy
    public-openrc.sh         # gerado no post-deploy
    public-openrc-system.sh  # gerado no post-deploy
```

| Ficheiro | Para que serve |
|----------|----------------|
| [`README.md`](README.md) | Guia do lab: como subir a nuvem, rede AIO, troubleshooting |
| [`docs/`](docs/README.md) | Documentação dos scripts: funções de `larcerto.sh` e dos módulos de `scripts/`, openrc/`clouds.yaml` |
| [`larcerto.sh`](larcerto.sh) | Entrypoint único (lista completa: `./larcerto.sh help`): `venv`, `install`, `up`, `prep`, `bootstrap-servers`/`prechecks`/`deploy`/`post-deploy`, `clean-kolla`, `status`, `stop`, `start`, `ext-net`, `dns-host`, `install-app`, `start-app`, `recreate-app`, `clear-all`, `vms`, `cert`, `dummy0`, `fix-ovs`, `fix-wired`, `fix-horizon`, `test-ovs` |
| [`scripts/`](scripts/) | Módulos do lab, carregados pelo `larcerto.sh`. Os comandos Kolla estão em `scripts/kolla/kolla.sh` (inventário + `kolla-config`); tenta root via Docker se não houver sudo NOPASSWD |
| [`all-in-one`](all-in-one) | Inventário Ansible AIO: todos os papéis (control, network, compute…) em `localhost` |
| [`docs/enunciado-trabalho-1.md`](docs/enunciado-trabalho-1.md) | Requisitos do Trabalho 1 (REQ01–REQ24 + substitutivo REQ25) |
| [`docs/kolla-ansible-quickstart.md`](docs/kolla-ansible-quickstart.md) | Notas/referência do quickstart Kolla (contexto OpenStack em containers) |
| [`docs/nuvem-larcerto.md`](docs/nuvem-larcerto.md) | Passo a passo do Trabalho 1: do lab ligado até `https://larcerto.com.br` |
| [`docs/ports.md`](docs/ports.md) | Mapa de portas VIP, containers Kolla e da app do trabalho |
| [`docs/topologia-aio.md`](docs/topologia-aio.md) | Topologia do lab (host, Kolla, projeto `larcerto` e as 4 VMs; REQ09) e mapa aula → passo |
| [`kolla-config/globals.yml`](kolla-config/globals.yml) | Config Kolla: distro, interfaces, VIP, serviços enable/disable |
| `kolla-config/passwords.yml` | Senhas dos serviços (incl. `keystone_admin_password` para Horizon) |
| `kolla-config/clouds.yaml` | Credenciais da CLI OpenStack (`OS_CLOUD=kolla-admin`); gerado no `post-deploy` |
| `kolla-config/admin-openrc.sh` | `source` para exportar env vars do admin (API pública); gerado no `post-deploy` |
| `kolla-config/admin-openrc-system.sh` | Igual, com *system scope* (admin de sistema) |
| `kolla-config/public-openrc.sh` | OpenRC com endpoint público |
| `kolla-config/public-openrc-system.sh` | OpenRC público + system scope |

`passwords.yml`, `*-openrc.sh` e `clouds.yaml` contêm **senhas** e ficam fora do git (`.gitignore`). Numa máquina nova, gere o
`passwords.yml` antes do `bootstrap-servers` (o `./larcerto.sh venv` já gera se faltar); os openrc e o `clouds.yaml`
saem do `./larcerto.sh post-deploy`. À mão:

```bash
cp ~/venvs/kolla/share/kolla-ansible/etc_examples/kolla/passwords.yml kolla-config/
~/venvs/kolla/bin/kolla-genpwd -p kolla-config/passwords.yml
```

## Rede deste lab (não fica sem internet)

O lab não usa nenhuma placa de rede real: o OpenStack fala só por interfaces virtuais do próprio host.
O cabo e o Wi-Fi ficam como estão (IP do DHCP, DNS, conexão do NetworkManager); servem só de saída
para a internet das VMs, pela rota padrão do host, como no NAT do VirtualBox.

| Variável | Valor | Papel |
|----------|-------|--------|
| `network_interface` | `dummy1` | Rede só do host `10.99.0.0/24` (host `10.99.0.1`); o VIP fica nela. Criada pelo `prep`/`start` (e pelo `bootstrap-servers`/`deploy`, se faltar) |
| `neutron_external_interface` | `dummy0` | Externa do Neutron (falsa; não toma placa nenhuma) |
| `kolla_internal_vip_address` | `10.99.0.250` | Horizon/APIs, alcançáveis do host e das VMs (não da LAN) |

O NAT das VMs (`./larcerto.sh ext-net`) sai pela placa da rota padrão (`ip route get 1.1.1.1`): cabo ou
Wi-Fi, o que tiver internet. Trocou de rede? Rode `./larcerto.sh ext-net` de novo.

Detalhes: [`docs/topologia-aio.md`](docs/topologia-aio.md).

## Requisitos

### Máquina

O lab roda tudo num computador só (Kolla-Ansible *all-in-one*): o OpenStack em containers e, em cima dele,
as 4 VMs da app (`dns`, `ca`, `web`, `db`, flavor `ds1G`: 1 vCPU, 1 GB de RAM e 10 GB de disco cada).

| Item | Mínimo | Recomendado | Por quê |
|------|--------|-------------|---------|
| Sistema | Linux da [support matrix](https://docs.openstack.org/kolla-ansible/latest/user/support-matrix.html) do Kolla: Ubuntu 24.04, Debian 13 ou Rocky 10 | Ubuntu 24.04 LTS | o Kolla só testa nesses; o lab também já rodou no Zorin OS (base Ubuntu). Outra versão pode funcionar, mas sem garantia |
| Python | 3.12 ou 3.13 (o padrão desses sistemas) | 3.12 | o `./larcerto.sh venv` avisa se for outro; `VENV_PYTHON=python3.12` escolhe outro Python |
| RAM | 12 GB | 16 GB ou mais | ~8 GB para o OpenStack (quickstart do Kolla) + 4 GB das 4 VMs |
| CPU | 4 núcleos, com virtualização (VT-x/AMD-V) ligada na BIOS | 8 núcleos ou mais | 4 VMs de 1 vCPU mais os containers do Kolla; sem virtualização, as VMs não sobem em velocidade usável |
| Disco livre | 60 GB | 80 GB ou mais (SSD) | imagens do Kolla (~11 GB), 4 discos de 10 GB, imagem do Ubuntu, venv e Docker |
| Rede | 1 placa com internet: cabo **ou** Wi-Fi | cabo (mais estável para baixar as imagens) | o lab não põe IP em placa real: usa `dummy0` e `dummy1`, criadas pelo `./larcerto.sh prep`; a placa só leva a internet das VMs |
| Faixa `10.99.0.0/24` | sem uso no host (antes do 1º `prep`, `ip route \| grep '10\.99\.0\.'` vazio; depois só a `dummy1`) | — | é a rede só do host com o VIP; colide se a rede da faculdade ou uma VPN usar a mesma faixa |
| Acesso | `sudo` e Docker | usuário no grupo `docker` | com o grupo `docker`, `bootstrap-servers`/`deploy` não pedem senha |

RAM, CPU e disco são estimativas a partir do que o lab cria (quickstart do Kolla + flavor das VMs), não
medições. Para conferir na sua máquina com tudo no ar (depois do `./larcerto.sh up`): `free -h` e `df -h /`.

Em outra máquina não há nada a ajustar no [`kolla-config/globals.yml`](kolla-config/globals.yml): a rede do
OpenStack é virtual (`dummy1`, `10.99.0.0/24`) e não depende do nome da placa nem da LAN. Só se a faixa
`10.99.0.0/24` já estiver em uso (VPN, rede da faculdade), troque `kolla_internal_vip_address` no `globals.yml`
e `cloud_vip` em `ansible/group_vars/all/main.yml` pelo mesmo IP de outra faixa `/24`, antes do primeiro `deploy`.

### Software

Para o `./larcerto.sh install-app` (ou o passo a passo de [`docs/nuvem-larcerto.md`](docs/nuvem-larcerto.md)):

- **Terraform `>= 1.5`**: binário em `~/.local/bin/terraform`. Se faltar, o `install-app` instala a versão
  atual (download de `releases.hashicorp.com`, SHA-256 conferido, sem `sudo`). À mão, troque `1.9.8` pela
  versão desejada:

  ```bash
  V=1.9.8
  mkdir -p ~/.local/bin && cd "$(mktemp -d)" && \
    curl -fsSLO "https://releases.hashicorp.com/terraform/${V}/terraform_${V}_linux_amd64.zip" && \
    curl -fsSLO "https://releases.hashicorp.com/terraform/${V}/terraform_${V}_SHA256SUMS" && \
    sha256sum -c --ignore-missing terraform_${V}_SHA256SUMS && \
    python3 -m zipfile -e "terraform_${V}_linux_amd64.zip" . && \
    install -m 0755 terraform ~/.local/bin/terraform && ~/.local/bin/terraform version
  ```
- **Cliente `openstack`** no venv: já vem do `./larcerto.sh venv` (à mão: `~/venvs/kolla/bin/pip install python-openstackclient`).
- **Chave SSH do lab**: `~/.ssh/larcerto_ed25519` (e `.pub`). O `install` e o `install-app` criam o par
  sozinhos se faltar (`ssh-keygen -t ed25519 -N '' -C larcerto-lab`) e nunca sobrescrevem uma chave que
  já existe. A sua chave pessoal (`~/.ssh/id_ed25519`, a do GitHub) não é usada nem apagada. Se você
  já tem VMs criadas com a `id_ed25519`, rode `clear-all` antes do próximo `install` e `up`: sem isso o
  `terraform apply` troca o keypair.
- **Senha do banco**: `ansible/group_vars/all/secrets.yml` (fora do git). Se a app local já foi criada
  (`app/.env` com `DB_PASSWORD`), o `install-app` cria o `secrets.yml` com a mesma senha; sem `app/.env`
  nem `secrets.yml` (máquina nova, ou depois do `clear-all`), ele cria o arquivo com uma senha aleatória
  (modo `600`, nunca impressa). Um `secrets.yml` já editado não é mexido.
- **Kolla deployado**: `./larcerto.sh deploy` uma vez, antes da primeira instalação.
- **`certutil`** (opcional, só para `./larcerto.sh cert trust` confiar na CA no navegador sem abrir
  as configurações): `sudo apt install libnss3-tools`. Detalhes em
  [`docs/nuvem-larcerto.md`](docs/nuvem-larcerto.md#confiar-na-ca-no-navegador-sem-abrir-as-configurações).

Para os testes de navegador do `tests/test-scripts.sh` (CSS, galeria, slider): Python com Playwright em
`.venv/` na raiz do repo (fora do git):

```bash
python3 -m venv .venv && .venv/bin/pip install playwright && .venv/bin/playwright install chromium
```

Outro Python já com Playwright: `PW_PYTHON=/caminho/bin/python bash tests/test-scripts.sh`.

## Passo a passo (demonstração)

Depois do `./larcerto.sh up`, estes comandos avulsos servem para mostrar cada parte. O detalhe de cada
etapa está em [Como rodar](#como-rodar-manual--aluno).

```bash
./larcerto.sh status       # estado da nuvem
./larcerto.sh vms          # as 4 VMs do projeto
./larcerto.sh cert         # estado da CA e do HTTPS
./larcerto.sh cert trust   # o navegador passa a confiar no HTTPS (feche e abra o navegador)
./larcerto.sh clear-all    # apaga tudo (veja "Apagar tudo" em Como rodar)
```

## Como rodar (manual — aluno)

Na raiz do repo (`larcerto-cloud`).

### 0) Permissão

```bash
chmod +x larcerto.sh
```

`chmod` só evita “Permission denied” ao executar o ficheiro. Pedidos de **senha** vinham do **sudo**. O `larcerto.sh` tenta root via **Docker** (grupo `docker`) quando não há sudo NOPASSWD — bootstrap-servers/deploy/post-deploy não devem pedir senha se o Docker funcionar.

### 1) Venv

Uma vez por máquina: os pacotes do sistema (pedem `sudo`, por isso ficam com você) e o venv do Kolla.

```bash
sudo apt install python3-venv python3-dev git gcc libffi-dev libssl-dev libdbus-glib-1-dev libnss3-tools
./larcerto.sh venv
```

O `venv` faz o passo "Install dependencies" do
[quickstart oficial](https://docs.openstack.org/kolla-ansible/latest/user/quickstart.html), com os mesmos
comandos: `python3 -m venv ~/venvs/kolla`, `pip install -U pip`,
`pip install git+https://opendev.org/openstack/kolla-ansible@master`, o cliente `openstack`
(`python-openstackclient`, constraints `master`), os módulos `docker` e `dbus-python` e
`kolla-ansible install-deps`. Se `kolla-config/passwords.yml` não existe, ele o gera com `kolla-genpwd`
(um `passwords.yml` existente nunca é tocado). Rodar de novo não reinstala nada (`venv OK: ... (ja estava)`);
se parou no meio, ele retoma do que falta. Faltando pacote do sistema, ele só mostra a linha do `apt` e sai.

- Outro caminho: `VENV_PATH=/outro/venv ./larcerto.sh venv` (e o mesmo `VENV_PATH` nos outros comandos).
- Outro Python: `VENV_PYTHON=python3.12 ./larcerto.sh venv`. O Kolla suporta o Python padrão dos sistemas
  da [support matrix](https://docs.openstack.org/kolla-ansible/latest/user/support-matrix.html)
  (3.12 e 3.13); com outra versão o `venv` avisa e segue.
- Refazer do zero: `rm -rf ~/venvs/kolla && ./larcerto.sh venv`.

O `larcerto.sh` não precisa do venv ativo. Para usar `openstack` ou `kolla-ansible` à mão no terminal:

```bash
source ~/venvs/kolla/bin/activate
```

### 2) Subir tudo

```bash
ip route | grep '10\.99\.0\.'   # antes do 1º install: vazio = faixa do VIP livre (depois aparece a dummy1)
./larcerto.sh install
./larcerto.sh up
```

O `install` (7 etapas) e o `up` (13) sobem o projeto inteiro (OpenStack, nuvem, app e HTTPS do Horizon) numa máquina nova ou já
instalada, sem apagar dados, em 20 etapas:
`venv` → `prereqs` → `prep` → `bootstrap-servers` → `clean-kolla` → `prechecks` → `pull` → `ready` → `deploy` → `post-deploy` → `start` → `project` → `terraform` → `infra` → `app` → `dns-host` → `checks` → `cert-cloud` → `deploy-https` → `https-cloud`
(nomes para o `--from`: `install` aceita `venv prereqs prep bootstrap-servers clean-kolla prechecks pull`; `up` aceita `ready deploy post-deploy start project terraform infra app dns-host checks cert-cloud deploy-https https-cloud`).
Detalhes das duas fases: [Em duas partes](#em-duas-partes-install-e-depois-up).

- `venv` e `bootstrap-servers` só fazem algo quando falta. O `bootstrap-servers` (`kolla-ansible
  bootstrap-servers`) reescreve o `daemon.json` do Docker e o `/etc/hosts` e **reinicia o Docker**; por
  isso ele só roda se o `/etc/docker/daemon.json` não tem `"bridge": "none"` ou se o hostname não
  resolve só para o IP da `dummy1`. Senão imprime `pulado: host ja preparado para o Kolla`.
- `prereqs` confere o Terraform (instala se faltar), o cliente `openstack`, a chave do lab e o `secrets.yml`.
  No `install` ele não exige containers do Kolla (eles só existem depois do `deploy`); no
  `install-app` continua exigindo.
- `pull` baixa as imagens do Kolla (`kolla-ansible pull`, ~11 GB na primeira vez) sem criar nem mudar
  containers. Se a rede cair, repita: ele continua do que já baixou. O `deploy` baixa o que faltar,
  então pular o `pull` não quebra nada.
- `ready` (primeira do `up`) só lê: confere que o `install` foi feito e, se faltar algo, para antes do `deploy`.
- `clean-kolla` tira do caminho um Kolla quebrado (como depois de as imagens sumirem do Docker):
  apaga containers do Kolla cuja imagem não existe e encerra processos órfãos do Kolla
  (`docker-<id>.scope` que o Docker já não conhece), que seguram as portas `3306` e `5672`. Volumes
  ficam; o `deploy` recria os containers e baixa as imagens que faltam. Sem nada quebrado:
  `clean-kolla: nada a limpar`.
- Se uma etapa falhar (pacote do sistema faltando, rede), ele mostra o motivo e
  `./larcerto.sh install --from <etapa>` ou `./larcerto.sh up --from <etapa>`, conforme a fase.
- Repetir o `up` com a nuvem no ar corta a rede das VMs até o `deploy` recriar o OVS. Para só religar
  uma instalação: `./larcerto.sh start-app`.

Só o OpenStack, em etapas (o `install` e o `up` fazem isto e seguem com a app):

```bash
./larcerto.sh prep               # dummy0 + OVS do host fora do caminho
./larcerto.sh bootstrap-servers  # so numa maquina nova (o nome antigo bootstrap ainda funciona)
./larcerto.sh prechecks
./larcerto.sh deploy             # demora; no fim aplica fix-wired e ext-net
./larcerto.sh post-deploy        # tambem aplica fix-wired e ext-net
```

Nesse caminho, a app (VMs, DNS, CA e certificados) vem depois, com `./larcerto.sh install-app`
([`docs/nuvem-larcerto.md`](docs/nuvem-larcerto.md)).

**Por último, com a app no ar: confiar no certificado.** Só depois que o `up` (ou o
`install-app`) termina, porque a CA LarCerto (`ansible/files/pki/ca.crt`) nasce na etapa `infra`.
Antes disso, o `cert trust` para com `Falta: .../ca.crt`. Para o HTTPS de `https://larcerto.com.br`
e `https://cloud.larcerto.com.br` funcionar no navegador (cadeado, sem aviso), rode:

```bash
./larcerto.sh cert trust   # importa a CA LarCerto no Firefox, Brave e Chromium, sem sudo
```

Ele precisa do `certutil` (`libnss3-tools`, instalado no passo 1).

e depois **fechar e abrir o navegador de novo** (ele só lê CAs novas ao reiniciar). O `up` cria a
CA LarCerto, mas não a instala no navegador. Por isso o `cert trust` é necessário na primeira vez e
sempre que o projeto subir do zero, porque aí a CA é nova. Rodar de novo com a CA já instalada é
seguro: ele responde `ja estava`. Sem esse passo, o Firefox mostra *Warning: Security Risk* e, por
causa do HSTS da app, nem oferece a opção de continuar. Para ver a CA e os certificados servidos:
`./larcerto.sh cert`.

### 3) Testar

1. Browser: **https://larcerto.com.br** (app) e **https://cloud.larcerto.com.br** (Horizon); logins na seção [Endereços](#endereços-nuvem-e-app-no-ar). Só com o Kolla no ar (sem as VMs `dns` e `ca`): `http://10.99.0.250`
2. Estado rápido: `./larcerto.sh status` (Kolla); VMs da nuvem: `./larcerto.sh vms`; apagar e recriar a infra da app (REQ25): `./larcerto.sh recreate-app`
3. OVS só: `./larcerto.sh test-ovs`
4. Portas: [`docs/ports.md`](docs/ports.md)

### 4) Parar e voltar a subir

`stop` desabilita as unidades systemd `kolla-*` e o restart automático do Docker: os containers **não voltam no boot**. Reboot **sem** `stop` continua a subir o lab (padrão Kolla).

```bash
./larcerto.sh stop
# ou: ./larcerto.sh stop --remove   # apaga containers; depois precisa de deploy

# Depois do reboot (ou para voltar a trabalhar, sem redeploy):
./larcerto.sh start
```

### 5) Apagar tudo (sem subir de volta)

`./larcerto.sh clear-all [--yes] [--keep-images]` **só apaga** e deixa a máquina como nova, com o repo clonado:
as VMs da app, o OpenStack (containers e volumes do Kolla), as imagens do Kolla (~11 GB), a app local
(containers, volumes e imagens), o `terraform.tfstate`, o inventário, as credenciais geradas, a CA
com todos os certificados e a CA nos navegadores, a configuração gerada (`kolla-config/passwords.yml`,
`ansible/group_vars/all/secrets.yml`, `app/.env` e a chave `~/.ssh/larcerto_ed25519`), as interfaces
`dummy0` e `dummy1`, o venv `~/venvs/kolla`, as coleções do Ansible do Kolla (`~/.ansible/collections`),
o Terraform (`~/.local/bin/terraform`) e `terraform/.terraform/`. Não é um reinício: nada sobe de volta.

```bash
./larcerto.sh clear-all          # mostra o que sai e o que fica e pede para digitar yes (outra resposta cancela)
./larcerto.sh clear-all --yes    # sem a pergunta

# Para subir de novo, do zero (CA nova: depois, ./larcerto.sh cert trust):
./larcerto.sh install
./larcerto.sh up
```

Ficam só os arquivos do repositório (inclusive `kolla-config/globals.yml` e os `*.example`), os pacotes
do sistema ([instalar e remover](#pacotes-do-sistema-instalar-e-remover)) e a sua chave SSH pessoal
(`~/.ssh/id_ed25519`). O `./larcerto.sh install` e o `up` seguintes recriam tudo sozinho (e baixa as imagens de novo).
Com `--keep-images`, as etapas `images` e `tools` são puladas (`pulado: --keep-images`; o nome antigo `--manter-imagens` ainda vale como apelido, com `AVISO`): as
imagens do Kolla, o venv, as coleções e o Terraform ficam, para quem vai repetir o ciclo sem baixar
tudo outra vez. Atenção: o Terraform que você pôs à mão em `~/.local/bin` também sai, e as coleções
saem só as 8 do Kolla (as de outros projetos ficam). Se uma etapa falhar, `./larcerto.sh clear-all --yes` continua: `start`, `destroy-app`, `dns-host`,
`ext-net`, `trust` e as etapas novas pulam (`pulado:`) o que já foi apagado, e as outras não falham quando o que
apagam já não existe. Com o Kolla quebrado (a nuvem não sobe no `start`: sem VIP, a API não responde), o
`clear-all` não para: avisa `AVISO: a nuvem nao subiu`, pula o `destroy-app` (o `terraform destroy` precisa da
API) e segue; a etapa `kolla` apaga as VMs junto com os containers e os volumes. Atenção: o `kolla-ansible destroy` apaga **todos** os network namespaces e as
interfaces `tap*`, `brq*` e `vxlan*` do host, não só as do Kolla.

## O que o lab muda no seu PC (e como desfazer)

Para **usar** o projeto, você não configura nada no PC à mão: os comandos do `larcerto.sh` fazem e refazem
estas mudanças sozinhos. A tabela serve para quem quer entender o que acontece, mudar o lab ou
devolver o PC ao estado de antes.

| Mudança | Quem faz | Depois do reboot | Desfazer à mão |
|---------|----------|------------------|----------------|
| Interface `dummy0` (rede externa falsa do Neutron, para não tomar o cabo) | `prep`, `start` | some; o `start` e o `up` recriam | `sudo ip link delete dummy0` |
| Interface `dummy1` com `10.99.0.1/24` (rede só do host, onde fica o VIP) | `prep`, `start` | some; o `start` e o `up` recriam | `sudo ip link delete dummy1` |
| `openvswitch-switch` do Ubuntu parado e desabilitado (brigaria com o OVS do Kolla) | `prep` (`fix-ovs`) | continua desabilitado | `sudo systemctl enable --now openvswitch-switch` |
| libvirt do Ubuntu parado (brigaria com o `nova_libvirt`; as VMs nasceriam em `ERROR`) | `start`, `deploy`, `up`, `recreate-app` | volta sozinho; o `larcerto.sh` para de novo | nada: ele já volta no reboot |
| VIP `10.99.0.250` na `dummy1`, containers e volumes do Kolla, unidades `kolla-*`, `/etc/kolla/<serviço>` | `deploy` | voltam (padrão do Kolla), salvo depois de `stop` | `./larcerto.sh clear-all` |
| IP `172.24.4.1/24` na `br-ex`, regras `lab-ext-net` no iptables, `net.ipv4.ip_forward=1` | `ext-net` (no fim do `deploy` e do `start`) | IP e regras somem; o `start` refaz | `./larcerto.sh ext-net --down` (o `ip_forward` fica: o Docker usa) |
| DNS do host: `*.larcerto.com.br` vai para a VM `dns` (`resolvectl` na `br-ex`) | `dns-host` | some | `./larcerto.sh dns-host --down` |
| CA LarCerto nos navegadores (Firefox, Brave, Chromium) | `cert trust` | fica | `./larcerto.sh clear-all`, ou remova a "CA LarCerto" nas configurações do navegador |
| Docker (repositório oficial), bloco `# BEGIN ANSIBLE GENERATED HOSTS` no `/etc/hosts`, firewall do sistema desativado, perfil AppArmor do `libvirtd` desativado, `/etc/systemd/system/kolla.target` | `bootstrap-servers` (`kolla-ansible bootstrap-servers`) | fica | ver abaixo |
| Perfil AppArmor do `dnsmasq` desativado (só se você aplicou a correção) | à mão | fica | rollback em [docs/kolla-ansible-quickstart.md](docs/kolla-ansible-quickstart.md#vms-sem-ip-apparmor-bloqueando-o-dnsmasq-do-neutron) |
| Imagens do Kolla (~11 GB), venv `~/venvs/kolla`, coleções do Ansible, Terraform em `~/.local/bin` | `deploy`, passo 1, `install-app` | ficam | `./larcerto.sh clear-all` (sem `--keep-images`) |
| Chave SSH do lab `~/.ssh/larcerto_ed25519`, `secrets.yml` e `passwords.yml` | `install` (`prereqs`), `install-app`, `venv` | ficam | `./larcerto.sh clear-all` |
| Imagem do Ubuntu em `~/.cache/larcerto` | etapa `project` | fica | ver abaixo |

Devolver o PC ao normal, nesta ordem (só o que você quiser; nada disso é preciso para usar o lab):

```bash
./larcerto.sh clear-all --yes                     # VMs, OpenStack, imagens, venv, Terraform, dummy0/dummy1, CA e arquivos gerados

sudo systemctl enable --now openvswitch-switch   # só se você usa o OVS do Ubuntu para outra coisa
sudo rm -f /etc/systemd/system/kolla.target && sudo systemctl daemon-reload
sudo rm -rf /etc/kolla

# Cache da imagem do Ubuntu, com o SHA256SUMS e o .sha256 conferidos (o resto, imagens do Kolla, venv e Terraform, o clear-all já apagou)
rm -rf ~/.cache/larcerto

# Do bootstrap-servers: confira antes de mexer, porque podem servir a outras coisas no seu PC
sudo nano /etc/hosts                          # apague o bloco BEGIN/END ANSIBLE GENERATED HOSTS
sudo rm /etc/apparmor.d/disable/usr.sbin.libvirtd && sudo apparmor_parser -r /etc/apparmor.d/usr.sbin.libvirtd
sudo ufw enable                               # se você usava o firewall do Ubuntu
# Docker: só remova se não usa para mais nada (sudo apt remove docker-ce docker-ce-cli containerd.io)
```

## Troubleshooting (via larcerto.sh)

Erros vistos ao subir o lab, com a mensagem exata, a causa e a saída: [`docs/erros.md`](docs/erros.md).

| Sintoma | Comando |
|---------|---------|
| `openvswitch_db` / `pidfile check failed` | `./larcerto.sh fix-ovs` → `./larcerto.sh deploy` |
| Confirmar OVS sem redeploy longo | `./larcerto.sh test-ovs` |
| Cabo sem IP / “getting IP configuration” | Só acontece com `network_interface` numa placa física (fora do padrão); já corre no fim de `deploy`/`up`/`post-deploy`; se voltar: `./larcerto.sh fix-wired` |
| `snapshot ... does not exist`, `container ... not found` ou o prechecks `Timeout when waiting for 10.99.0.1:3306 to stop` | Kolla quebrado (containers sem imagem ou processos órfãos segurando portas): `./larcerto.sh install --from clean-kolla` (ou `./larcerto.sh clean-kolla` e depois `install --from prechecks`). Volumes ficam |
| `Erro: o hostname ... resolve para '127.0.1.1'` (ou o precheck do rabbitmq `Hostname has to resolve uniquely to the IP address of api_interface`) | O `bootstrap-servers` ainda não rodou nesta máquina: `./larcerto.sh install` roda sozinho (ou `./larcerto.sh bootstrap-servers`; troca a linha `127.0.1.1` do hostname pelo IP da `dummy1` no `/etc/hosts`) → `./larcerto.sh install --from prechecks` |
| Deploy para esperando o VIP; `docker logs keepalived` mostra `interface dummy1 does not support multicast` | `./larcerto.sh dummy0` (liga o multicast da `dummy1` e reinicia o keepalived) → `./larcerto.sh up --from deploy` |
| VMs sem internet depois de trocar de rede (cabo ↔ Wi-Fi) | `./larcerto.sh ext-net` (o NAT segue a nova rota padrão) |
| Deploy falha em horizon `409 Conflict` (nome já em uso) | `./larcerto.sh fix-horizon` → `./larcerto.sh deploy` |
| Horizon já abre no browser | Ignora o 409; usa o login |
| Navegador não confia no HTTPS da LarCerto (Firefox: *Warning: Security Risk* / HSTS em `larcerto.com.br`), ou o certificado venceu / o `web` serve outro | `./larcerto.sh cert` (ver); `./larcerto.sh cert trust` (confiar na CA); `./larcerto.sh cert renew` (emitir de novo) |
| Horizon só em HTTP; quero `https://cloud.larcerto.com.br` | `./larcerto.sh cert cloud` e, uma vez, `./larcerto.sh deploy` ([guia](docs/nuvem-larcerto.md#https-do-horizon-httpscloudlarcertocombr)) |
| `Rede das VMs quebrada` na etapa `infra` (ou `No route to host` no `Esperar SSH`) depois de um reboot | agente OVS travado: `docker restart neutron_openvswitch_agent` → `./larcerto.sh up --from infra` ([docs/erros.md](docs/erros.md#depois-de-um-reboot-agente-ovs-travado-no-route-to-host)) |
| VMs sem IP, Ansible com `No route to host` no `Esperar SSH` | AppArmor do `dnsmasq`: correção e rollback em [docs/kolla-ansible-quickstart.md](docs/kolla-ansible-quickstart.md#vms-sem-ip-apparmor-bloqueando-o-dnsmasq-do-neutron) |

Ajuda: `./larcerto.sh help`

## Uso de IA

Este projeto teve apoio de um assistente de IA (Claude, da Anthropic) na escrita de scripts,
configurações, testes e documentação. A execução e a validação no meu ambiente (OpenStack,
VMs, DNS, CA e app) e a apresentação em vídeo foram feitas por mim.
