#!/usr/bin/env bash
# Entrypoint único do lab AIO (dummy0, OVS host, testes, stop, fixes).
# Uso: ./larcerto.sh <comando> [opções]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Módulos: só definem funções e variáveis (nada roda ao carregar).
# shellcheck source=scripts/common.sh
source "${SCRIPT_DIR}/scripts/common.sh"
# shellcheck source=scripts/lab/rede.sh
source "${SCRIPT_DIR}/scripts/lab/rede.sh"
# shellcheck source=scripts/lab/ovs.sh
source "${SCRIPT_DIR}/scripts/lab/ovs.sh"
# shellcheck source=scripts/lab/ciclo.sh
source "${SCRIPT_DIR}/scripts/lab/ciclo.sh"
# shellcheck source=scripts/kolla/kolla.sh
source "${SCRIPT_DIR}/scripts/kolla/kolla.sh"
# shellcheck source=scripts/lab/install.sh
source "${SCRIPT_DIR}/scripts/lab/install.sh"
# shellcheck source=scripts/lab/cert.sh
source "${SCRIPT_DIR}/scripts/lab/cert.sh"
# shellcheck source=scripts/lab/vms.sh
source "${SCRIPT_DIR}/scripts/lab/vms.sh"
# shellcheck source=scripts/lab/clean.sh
source "${SCRIPT_DIR}/scripts/lab/clean.sh"


usage() {
  cat <<'EOF'
Uso: ./larcerto.sh <comando> [opções]

Comandos:
  help           Mostra esta ajuda (-h, --help)
  venv           Cria o venv do Kolla (~/venvs/kolla) e o kolla-config/passwords.yml, se faltarem
                 (antes, uma vez: sudo apt install python3-venv python3-dev git gcc libffi-dev
                  libssl-dev libdbus-glib-1-dev libnss3-tools; o comando so mostra a linha, nao roda sudo)
  prep           dummy0 + desativa OVS do host (antes do 1º deploy / após conflito OVS)
  dummy0         Cria/ativa interface dummy0 (neutron_external_interface)
  fix-ovs        Para OVS do host, limpa /run/openvswitch, remove containers OVS Kolla
  fix-wired      Tira network_interface de br-ex e reativa a cabo no NetworkManager
  test-ovs       Teste rápido (segundos) do openvswitch_db / vswitchd
  fix-horizon    Remove container horizon em conflito 409 (depois: larcerto.sh deploy)
  status         Estado rápido: dummy0, OVS, br-ex, Horizon, VIP
  stop           Para o lab e impede autostart no boot [--remove]
  start          Sobe o lab já deployado (dummy0 + kolla-* + ext-net + fix-wired)
  ext-net        IP 172.24.4.1/24 na br-ex + NAT: floating IPs alcançáveis do host [--down]
  dns-host       Split DNS do host: larcerto.com.br -> VM dns [<ip>|--down]
  install        Instala e configura tudo e baixa as imagens do Kolla (~11 GB), sem subir a nuvem [--from <etapa>]
                 (etapas: venv prereqs prep bootstrap-servers clean-kolla prechecks pull)
                 venv e bootstrap-servers pulam o que ja esta pronto; clean-kolla tira um Kolla quebrado;
                 pode ser repetido: o que ja esta pronto e pulado. Depois: ./larcerto.sh up
                 Antes, uma vez por maquina: a linha sudo apt install do venv (acima)
  up             Sobe a nuvem e a app numa maquina ja instalada (precisa do install) [--from <etapa>]
                 (etapas: ready deploy post-deploy start project terraform infra app dns-host checks
                  cert-cloud deploy-https https-cloud)
                 ready so confere o install: se faltar algo, para antes do deploy e diz para rodar o install
  all            O install seguido do up: sobe o projeto inteiro, sem apagar dados [--from <etapa>]
                 (etapas: venv prereqs prep bootstrap-servers clean-kolla prechecks pull ready deploy
                  post-deploy start project terraform infra app dns-host checks cert-cloud deploy-https
                  https-cloud)
                 Continuar de uma etapa: ./larcerto.sh all --from <etapa>
  install-app    Confere pre-requisitos e sobe nuvem + app em sequencia [--from <etapa>]
                 (etapas: prereqs start project terraform infra app dns-host checks)
  start-app      Religa uma instalacao existente (VMs SHUTOFF, dns-host, checks)
  recreate-app   Apaga e recria as VMs da app e roda os checks; mostra o tempo [--yes]
                 (etapas: prereqs start destroy terraform infra app dns-host checks)
  clear-all [--yes] [--keep-images]
                 APAGA o projeto inteiro e nao sobe nada de volta; sem --yes, pede para digitar yes
                 (etapas: start destroy-app dns-host ext-net kolla images app-local files config trust
                  network tools wired)
                 apaga: VMs, OpenStack (containers e volumes), imagens do Kolla (~11 GB), app local,
                        tfstate, inventario, credenciais geradas, a CA e os certificados, a CA nos navegadores,
                        passwords.yml, secrets.yml, app/.env, a chave SSH do lab (~/.ssh/larcerto_ed25519),
                        dummy0 e dummy1, o venv, as colecoes do Ansible do Kolla, o Terraform e os providers
                 --keep-images: pula as etapas images e tools (imagens, venv, colecoes, Terraform ficam)
                 ficam: os arquivos do repositorio, os pacotes do sistema (apt) e a sua chave SSH pessoal
                 Para subir de novo: ./larcerto.sh all (ou install e depois up)
  vms            VMs do projeto larcerto: status, IP privado, floating IP e linha de ssh (so leitura)
  cert           Certificado da LarCerto: status (padrão) | renew [--new-ca [--yes]] | trust | cloud
                 status: validade e se o web (e o Horizon) serve o mesmo certificado
                 renew: emite de novo na VM ca (mesma CA); --new-ca troca a CA com confirmação e cópia
                 trust: importa a CA nos bancos NSS do navegador (sem sudo)
                 cloud: certificado do Horizon (https://cloud.larcerto.com.br), emitido na VM ca e
                        servido pelo HAProxy do Kolla na 443 (root; depois, uma vez: deploy)
  clean-kolla    Apaga containers do Kolla sem imagem, encerra processos orfaos do Kolla e apaga
                 sockets orfaos do libvirt em /run/libvirt (volumes ficam; depois: ./larcerto.sh install --from prechecks)
  deploy | bootstrap-servers | prechecks | post-deploy | stop-kolla
                 Comandos Kolla (scripts/kolla/kolla.sh); bootstrap e o nome antigo do bootstrap-servers:
                 (deploy / post-deploy: depois corre fix-wired e ext-net automaticamente)

Exemplos:
  chmod +x larcerto.sh
  ./larcerto.sh venv
  ./larcerto.sh prep
  ./larcerto.sh install
  ./larcerto.sh up
  ./larcerto.sh bootstrap-servers && ./larcerto.sh prechecks && ./larcerto.sh deploy
  ./larcerto.sh post-deploy
  ./larcerto.sh test-ovs
  ./larcerto.sh fix-wired
  ./larcerto.sh status
  ./larcerto.sh stop
  ./larcerto.sh start
EOF
}

ACTION="${1:-help}"
shift || true

case "${ACTION}" in
  help|-h|--help) usage ;;
  venv) cmd_venv "$@" ;;
  prep) cmd_prep ;;
  dummy0) cmd_dummy0 ;;
  fix-ovs) cmd_fix_ovs ;;
  fix-wired) cmd_fix_wired ;;
  test-ovs) cmd_test_ovs ;;
  fix-horizon) cmd_fix_horizon ;;
  status) cmd_status ;;
  stop) cmd_stop "$@" ;;
  start) cmd_start ;;
  ext-net) cmd_ext_net "$@" ;;
  dns-host) cmd_dns_host "$@" ;;
  install) run_install "$@" ;;
  up) run_up "$@" ;;
  all) run_all "$@" ;;
  install-app) install_app "$@" ;;
  start-app) start_app "$@" ;;
  recreate-app) recreate_app "$@" ;;
  clear-all) clear_all "$@" ;;
  cert) cert_main "$@" ;;
  vms) cmd_vms "$@" ;;
  bootstrap-servers) cmd_kolla bootstrap "$@" ;;
  bootstrap)
    echo "AVISO: bootstrap agora e bootstrap-servers (o nome do Kolla); rodando o mesmo" >&2
    cmd_kolla bootstrap "$@"
    ;;
  clean-kolla) cmd_clean_kolla "$@" ;;
  limpa-kolla) # apelido do nome antigo
    echo "AVISO: limpa-kolla agora e clean-kolla; rodando o mesmo" >&2
    cmd_clean_kolla "$@"
    ;;
  deploy|prechecks|post-deploy) cmd_kolla "${ACTION}" "$@" ;;
  stop-kolla) cmd_kolla stop "$@" ;;
  *)
    echo "Comando desconhecido: ${ACTION}" >&2
    usage >&2
    # "install app" em vez de "install-app": a dica sai depois da ajuda, para ficar visivel.
    case "${ACTION}-${1:-}" in
      install-app|start-app|recreate-app|clear-all)
        echo "Voce quis dizer: ./larcerto.sh ${ACTION}-$1 (com hifen)" >&2
        ;;
    esac
    exit 1
    ;;
esac
