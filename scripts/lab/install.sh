# install, up, install-app, start-app e recreate-app: sequencias de etapas, com retorno em caso de erro.
# Carregado pelo larcerto.sh (SCRIPT_DIR = raiz do repo). Cada etapa roda numa subshell, para o
# exit dela nao derrubar o larcerto.sh e o codigo volta para quem chamou.
# shellcheck shell=bash

# install (instala e configura, sem subir nada) e up (sobe a nuvem e a app). O all foi removido.
LAB_INSTALL_STEPS=(venv prereqs prep bootstrap-servers clean-kolla prechecks pull)
UP_STEPS=(ready deploy post-deploy start project terraform infra app dns-host checks cert-cloud deploy-https https-cloud)
INSTALL_STEPS=(prereqs start project terraform infra app dns-host checks)
START_APP_STEPS=(prereqs start vms dns-host checks)
RECREATE_STEPS=(prereqs start destroy terraform infra app dns-host checks)
CLEAR_STEPS=(start destroy-app dns-host ext-net kolla images app-local files config trust network tools wired)

CLOUDS_YAML="${SCRIPT_DIR}/cloud/secrets/clouds.yaml"
HOSTS_INI="${SCRIPT_DIR}/ansible/inventory/hosts.ini"
TFSTATE="${SCRIPT_DIR}/terraform/terraform.tfstate"
SECRETS_YML="${SCRIPT_DIR}/ansible/group_vars/all/secrets.yml"
VENV_DIR="${VENV_PATH:-$HOME/venvs/kolla}"
OPENSTACK_BIN="${VENV_DIR}/bin/openstack"
ANSIBLE_PLAYBOOK_BIN="${VENV_DIR}/bin/ansible-playbook"
LOCAL_BIN="${HOME}/.local/bin"
# Chave propria do lab: a pessoal (a do GitHub, em ~/.ssh) nunca e usada nem apagada.
SSH_KEY="${HOME}/.ssh/larcerto_ed25519"
SSH_PUB="${SSH_KEY}.pub"
TF_CHECKPOINT_URL="https://checkpoint-api.hashicorp.com/v1/check/terraform"
START_APP_WAIT="${START_APP_WAIT:-120}"
DOMAIN_URL="https://larcerto.com.br"
CA_CERT="ansible/files/pki/ca.crt"

# Falta de pre-requisito: uma linha por item, com o comando que resolve.
falta() {
  echo "Falta: $1 -> $2" >&2
  FALTAM=$((FALTAM + 1))
}

# Terraform: o do PATH, ou o instalado em ~/.local/bin (o PATH pode nao ter ~/.local/bin).
terraform_bin() {
  command -v terraform 2>/dev/null || printf '%s\n' "${LOCAL_BIN}/terraform"
}

# Cliente openstack do venv, com a nuvem do devops1 (start-app e etapas da nuvem).
os_cli() {
  OS_CLIENT_CONFIG_FILE="${CLOUDS_YAML}" OS_CLOUD=larcerto-devops1 "${OPENSTACK_BIN}" "$@"
}

# Baixa, confere o SHA-256 e so entao grava ~/.local/bin/terraform.
install_terraform() {
  local version="${TERRAFORM_VERSION:-}" zip base dir
  if [[ -z "${version}" ]]; then
    version="$(curl -fsSL "${TF_CHECKPOINT_URL}" 2>/dev/null \
      | grep -oE '"current_version":"[^"]+"' | cut -d'"' -f4)"
  fi
  if [[ -z "${version}" ]]; then
    echo "Terraform: nao consegui descobrir a versao (defina TERRAFORM_VERSION)" >&2
    return 1
  fi
  echo "Terraform nao encontrado: instalando ${version} em ~/.local/bin"
  zip="terraform_${version}_linux_amd64.zip"
  base="https://releases.hashicorp.com/terraform/${version}"
  dir="$(mktemp -d)"
  if ! curl -fsSL -o "${dir}/${zip}" "${base}/${zip}" \
    || ! curl -fsSL -o "${dir}/SHA256SUMS" "${base}/terraform_${version}_SHA256SUMS"; then
    rm -rf "${dir}"
    echo "Download do Terraform falhou: nada foi gravado em ~/.local/bin" >&2
    return 1
  fi
  if ! (cd "${dir}" && grep -F "${zip}" SHA256SUMS | sha256sum -c --status -); then
    rm -rf "${dir}"
    echo "SHA-256 do Terraform nao confere: nada foi gravado em ~/.local/bin" >&2
    return 1
  fi
  if ! python3 -I -m zipfile -e "${dir}/${zip}" "${dir}" \
    || ! mkdir -p "${LOCAL_BIN}" \
    || ! install -m 0755 "${dir}/terraform" "${LOCAL_BIN}/terraform"; then
    rm -rf "${dir}"
    echo "Nao consegui extrair o Terraform em ~/.local/bin" >&2
    return 1
  fi
  rm -rf "${dir}"
  "${LOCAL_BIN}/terraform" version | head -1
}

# App local ja criada: reaproveita o DB_PASSWORD de app/.env no secrets.yml.
# Nunca imprime a senha.
secrets_from_app_env() {
  local env_file="${SCRIPT_DIR}/app/.env" val
  [[ -f "${env_file}" ]] || return 1
  val="$(grep -E '^DB_PASSWORD=' "${env_file}" | tail -1)"
  val="${val#DB_PASSWORD=}"
  val="${val%$'\r'}"
  if [[ "${val}" == \"*\" || "${val}" == \'*\' ]]; then
    val="${val:1:${#val}-2}"
  fi
  [[ -n "${val}" ]] || return 1
  # O role db poe a senha entre aspas simples no SQL (roles/db/tasks/main.yml).
  if [[ "${val}" == *"'"* ]]; then
    echo "DB_PASSWORD de app/.env tem aspas simples, que o role db nao aceita: preencha o secrets.yml a mao" >&2
    return 1
  fi
  (umask 077 && printf -- "---\n# Gerado pelo larcerto.sh install-app a partir de app/.env (DB_PASSWORD).\ndb_password: '%s'\n" \
    "${val}" >"${SECRETS_YML}") || return 1
  chmod 600 "${SECRETS_YML}"
  echo "secrets.yml criado a partir de app/.env (mesma senha do banco da app local)"
}

# Sem app/.env para copiar: senha aleatoria (so letras e numeros, o role db usa aspas simples no SQL).
# Nunca imprime a senha.
secrets_random() {
  local val
  val="$(python3 -I -c 'import secrets; print(secrets.token_hex(16))')" || return 1
  [[ -n "${val}" ]] || return 1
  (umask 077 && printf -- "---\n# Gerado pelo larcerto.sh (prereqs): senha aleatoria do banco.\ndb_password: '%s'\n" \
    "${val}" >"${SECRETS_YML}") || return 1
  chmod 600 "${SECRETS_YML}"
  echo "secrets.yml criado com senha aleatoria"
}

# Chave SSH do lab: cria o par se faltar; nunca sobrescreve uma chave que ja existe.
ssh_key_lab() {
  if [[ -f "${SSH_KEY}" && -f "${SSH_PUB}" ]]; then
    return 0
  fi
  if [[ -f "${SSH_KEY}" ]]; then
    falta "chave SSH ${SSH_PUB} (so a privada existe)" "ssh-keygen -y -f ~/.ssh/larcerto_ed25519 > ~/.ssh/larcerto_ed25519.pub"
    return 0
  fi
  if [[ -f "${SSH_PUB}" ]]; then
    falta "chave SSH ${SSH_KEY} (so o .pub existe)" "rm ~/.ssh/larcerto_ed25519.pub e rode de novo (o par e criado)"
    return 0
  fi
  mkdir -p "${HOME}/.ssh"
  chmod 700 "${HOME}/.ssh"
  if ssh-keygen -q -t ed25519 -N '' -C larcerto-lab -f "${SSH_KEY}" >/dev/null; then
    echo "chave SSH do lab criada: ~/.ssh/larcerto_ed25519"
  else
    falta "chave SSH ${SSH_KEY}" "ssh-keygen -t ed25519 -N '' -C larcerto-lab -f ~/.ssh/larcerto_ed25519"
  fi
}

# Pre-requisitos do install-app ou do start-app.
step_prereqs() {
  FALTAM=0
  if [[ "${MODE}" == install || "${MODE}" == recreate ]]; then
    if ! command -v terraform >/dev/null 2>&1; then
      if [[ ! -x "${LOCAL_BIN}/terraform" ]] && ! install_terraform; then
        falta "Terraform (>= 1.5)" "instale a mao: ver README.md, secao Requisitos"
      fi
      # Confere o PATH de novo: depois da instalacao o binario pode estar em ~/.local/bin, que ja esta no PATH.
      if [[ -x "${LOCAL_BIN}/terraform" ]] && ! command -v terraform >/dev/null 2>&1; then
        echo "AVISO: ${LOCAL_BIN} nao esta no PATH: usando ${LOCAL_BIN}/terraform nesta execucao; acrescente ao PATH"
      fi
    fi
  fi
  if [[ ! -x "${OPENSTACK_BIN}" ]]; then
    falta "cliente openstack em ${OPENSTACK_BIN}" "${VENV_DIR}/bin/pip install python-openstackclient"
  fi
  if [[ "${MODE}" == install || "${MODE}" == recreate ]]; then
    ssh_key_lab
  fi
  if [[ "${MODE}" == install || "${MODE}" == recreate ]]; then
    if [[ ! -f "${SECRETS_YML}" && ! -f "${SCRIPT_DIR}/app/.env" ]]; then
      # maquina nova (ou depois do clear-all): nada para copiar, entao sorteia a senha
      secrets_random || falta "senha do banco em ansible/group_vars/all/secrets.yml" \
        "cp ansible/group_vars/all/secrets.yml.example ansible/group_vars/all/secrets.yml (e troque a senha)"
    elif [[ ! -f "${SECRETS_YML}" ]] || grep -q 'troque-esta-senha' "${SECRETS_YML}"; then
      secrets_from_app_env || falta "senha do banco em ansible/group_vars/all/secrets.yml" \
        "cp ansible/group_vars/all/secrets.yml.example ansible/group_vars/all/secrets.yml (e troque a senha), ou crie a app local antes (./app/run.sh setup)"
    fi
  fi
  if [[ "${MODE}" == recreate && ! -f "${CLOUDS_YAML}" ]]; then
    falta "cloud/secrets/clouds.yaml do devops1 (o projeto ainda nao foi criado)" "./larcerto.sh install-app"
  fi
  if [[ "${MODE}" == start && ( ! -f "${CLOUDS_YAML}" || ! -f "${HOSTS_INI}" ) ]]; then
    echo "Nao encontrei uma instalacao anterior (falta cloud/secrets/clouds.yaml ou ansible/inventory/hosts.ini)." >&2
    echo "Rode antes: ./larcerto.sh install-app" >&2
    return 1
  fi
  # No install os containers do Kolla so existem depois do deploy: so os outros comandos exigem.
  if [[ "${PREREQS_NEED_KOLLA:-1}" == 1 ]] && ! grep -q . <<<"$(docker_cmd ps -aq --filter label=kolla_version 2>/dev/null)"; then
    falta "containers do Kolla (o deploy ainda nao rodou)" "./larcerto.sh deploy"
  fi
  if [[ "${FALTAM}" -gt 0 ]]; then
    echo "Pre-requisitos faltando: ${FALTAM}. Corrija e rode de novo." >&2
    return 1
  fi
}

step_start() {
  cmd_start
}

step_project() {
  # clouds.yaml de root (post-deploy de uma versao antiga, ou up --from project): o project.sh nao le
  kolla_own_config
  bash "${SCRIPT_DIR}/cloud/project.sh"
}

step_venv() {
  cmd_venv
}

# So quando o host ainda nao foi preparado: o bootstrap-servers reinicia o Docker, e reiniciar com a
# nuvem no ar foi o provavel gatilho do Kolla quebrado de 27/11/2026.
step_bootstrap_servers() {
  if kolla_host_preparado; then
    echo "pulado: host ja preparado para o Kolla (Docker configurado e hostname no IP da $(network_iface))"
    return 0
  fi
  cmd_kolla bootstrap
}

step_clean_kolla() {
  cmd_clean_kolla
}

# --from com um nome antigo de etapa (apelido): bootstrap ate 28/11/2026; projeto, nuvem e limpa-kolla ate 29/11/2026.
from_alias() {
  case "$1" in
    bootstrap|projeto)
      echo "AVISO: a etapa $1 agora se chama project; seguindo de project" >&2
      echo project
      ;;
    nuvem)
      echo "AVISO: a etapa nuvem agora se chama infra; seguindo de infra" >&2
      echo infra
      ;;
    limpa-kolla) # apelido
      echo "AVISO: a etapa limpa-kolla agora se chama clean-kolla; seguindo de clean-kolla" >&2
      echo clean-kolla
      ;;
    *) printf '%s\n' "$1" ;;
  esac
}

tf_estado_privado() {
  local f
  for f in terraform.tfstate terraform.tfstate.backup; do
    if [[ -f "${f}" ]]; then
      chmod 600 "${f}"
    fi
  done
}

step_destroy() {
  local rc=0
  cd "${SCRIPT_DIR}/terraform" || return 1
  export OS_CLIENT_CONFIG_FILE="${CLOUDS_YAML}" OS_CLOUD=larcerto-devops1
  "$(terraform_bin)" init
  (umask 077 && "$(terraform_bin)" destroy -auto-approve) || rc=$?
  tf_estado_privado
  return "${rc}"
}

step_terraform() {
  local rc=0
  cd "${SCRIPT_DIR}/terraform" || return 1
  export OS_CLIENT_CONFIG_FILE="${CLOUDS_YAML}" OS_CLOUD=larcerto-devops1
  "$(terraform_bin)" init
  (umask 077 && "$(terraform_bin)" apply -auto-approve) || rc=$?
  tf_estado_privado
  return "${rc}"
}

step_infra() {
  cd "${SCRIPT_DIR}/ansible" || return 1
  "${ANSIBLE_PLAYBOOK_BIN}" site.yml --limit dns,ca
}

step_app() {
  cd "${SCRIPT_DIR}/ansible" || return 1
  "${ANSIBLE_PLAYBOOK_BIN}" site.yml --limit db,web
}

step_dns_host() {
  cmd_dns_host
}

step_checks() {
  bash "${SCRIPT_DIR}/tests/cloud-checks.sh"
}

step_prep() {
  cmd_prep
}

step_prechecks() {
  cmd_kolla prechecks
}

# Baixa as imagens do Kolla (~11 GB na primeira vez) sem criar nem mudar container.
step_pull() {
  cmd_kolla pull
}

# So leitura: confere que o install foi feito, antes de o deploy gastar uma hora. Nao instala nem
# cria nada, e nao le o conteudo do secrets.yml nem do passwords.yml.
step_ready() {
  FALTAM=0
  local todo="rode ./larcerto.sh install"
  [[ -f "${VENV_DIR}/.larcerto-venv" && -x "${VENV_DIR}/bin/kolla-ansible" ]] \
    || falta "venv do Kolla pronto em ${VENV_DIR}" "${todo}"
  command -v terraform >/dev/null 2>&1 || [[ -x "${LOCAL_BIN}/terraform" ]] \
    || falta "Terraform" "${todo}"
  [[ -f "${SSH_KEY}" && -f "${SSH_PUB}" ]] || falta "chave SSH do lab ${SSH_KEY}" "${todo}"
  [[ -f "${SECRETS_YML}" ]] || falta "ansible/group_vars/all/secrets.yml" "${todo}"
  [[ -f "${PASSWORDS_FILE}" ]] || falta "kolla-config/passwords.yml" "${todo}"
  kolla_host_preparado || falta "host preparado para o Kolla (Docker e hostname)" "${todo}"
  if [[ "${FALTAM}" -gt 0 ]]; then
    echo "O install nao foi feito (faltam ${FALTAM} itens): rode ./larcerto.sh install e depois ./larcerto.sh up." >&2
    return 1
  fi
  echo "install conferido: venv, Terraform, chave do lab, secrets.yml, passwords.yml e host preparado"
}

step_deploy() {
  cmd_kolla deploy
}

step_post_deploy() {
  cmd_kolla post-deploy
}

step_cert_cloud() {
  cert_main cloud
}

step_deploy_https() {
  cmd_kolla deploy
}

step_https_cloud() {
  wait_vip
  bash "${SCRIPT_DIR}/tests/cloud-checks.sh" https_cloud
}

# Religa so as VMs SHUTOFF e espera as 4 ACTIVE.
step_vms() {
  local vms=(dns ca db web) vm status pending
  for vm in "${vms[@]}"; do
    status="$(os_cli server show -f value -c status "${vm}" 2>/dev/null || true)"
    if [[ -z "${status}" ]]; then
      echo "VM ${vm}: status ausente (a VM nao existe ou o openstack nao conseguiu ler o status)" >&2
      return 1
    fi
    if [[ "${status}" == SHUTOFF ]]; then
      echo "Ligando ${vm} (estava SHUTOFF)"
      os_cli server start "${vm}" >/dev/null || return 1
    fi
  done
  SECONDS=0
  while true; do
    pending=""
    for vm in "${vms[@]}"; do
      status="$(os_cli server show -f value -c status "${vm}" 2>/dev/null || true)"
      [[ "${status}" == ACTIVE ]] || pending="${pending} ${vm}:${status:-ausente}"
    done
    [[ -z "${pending}" ]] && return 0
    [[ "${SECONDS}" -ge "${START_APP_WAIT}" ]] && break
    sleep 2
  done
  echo "VM nao ficou ACTIVE em ${START_APP_WAIT}s:${pending}" >&2
  return 1
}

# Dica por etapa, mostrada no bloco de falha. Uma linha por item:
#   D <texto>          o que houve (linha "Dica:")
#   V <cmd>|<motivo>   para investigar (bloco "Para ver:")
#   A <cmd>|<motivo>   rodar antes de continuar (bloco "Para continuar:", antes do comando de retomar)
step_hint() {
  case "$1" in
    prep) echo "D veja o erro acima"
      echo "V ./larcerto.sh status|mostra a dummy0 e o OVS" ;;
    venv) echo "D veja o erro do venv acima; se faltam pacotes do sistema, rode a linha sudo apt install que ele mostrou" ;;
    bootstrap-servers) echo "D veja a tarefa do kolla-ansible bootstrap-servers que falhou acima" ;;
    clean-kolla) echo "D um container ou processo do Kolla nao saiu (veja o erro acima)"
      echo "V docker ps -a|containers que sobraram"
      echo "V systemctl list-units 'docker-*.scope'|processos de containers" ;;
    pull) echo "D veja o erro do kolla-ansible pull acima (rede?); repetir continua do que ja baixou" ;;
    ready) echo "D o install nao foi feito ou ficou incompleto (veja as linhas Falta acima)"
      echo "V ./larcerto.sh status|estado do Kolla"
      echo "A ./larcerto.sh install|instala e configura o que falta" ;;
    prechecks) echo "D veja qual checagem do Kolla falhou acima"
      echo "V ./larcerto.sh clean-kolla|porta ocupada, container sem imagem ou socket orfao do libvirt: limpa o Kolla quebrado"
      echo "V ./larcerto.sh bootstrap-servers|forca o preparo do host (o install so roda quando falta; reinicia o Docker)" ;;
    deploy) echo "D veja a tarefa do Kolla que falhou acima"
      echo "V ./larcerto.sh status|estado dos containers" ;;
    post-deploy) echo "D veja o erro do kolla-ansible post-deploy acima; ele gera o clouds.yaml do admin" ;;
    prereqs) echo "D corrija o que esta nas linhas Falta acima" ;;
    cert-cloud) echo "D veja o erro do cert cloud acima"
      echo "V ./larcerto.sh cert|estado dos certificados" ;;
    deploy-https) echo "D veja a tarefa do Kolla que falhou acima"
      echo "V ./larcerto.sh status|estado do haproxy e do Horizon" ;;
    https-cloud) echo "D o Horizon nao respondeu em https://cloud.larcerto.com.br"
      echo "V ./larcerto.sh cert|compara o certificado servido" ;;
    start) echo "D veja a saida do start acima; se a API nao respondeu no VIP, espere uns segundos e continue"
      echo "V ./larcerto.sh status|estado do Kolla"
      echo "A ./larcerto.sh clean-kolla|so se o erro for snapshot/container not found (Kolla quebrado; depois, ./larcerto.sh install --from prechecks)" ;;
    project) echo "D veja o erro do cloud/project.sh acima; ele pula o que ja existe, entao repetir e seguro"
      echo "V ./larcerto.sh status|estado do Kolla" ;;
    destroy) echo "D veja o erro do terraform destroy acima; repetir e seguro: ele so apaga o que ainda existe" ;;
    terraform) echo "D veja o erro do terraform acima; repetir o apply e seguro: ele so cria o que falta"
      echo "V ./larcerto.sh vms|VM em ERROR? mostra o status de cada uma"
      echo "A ./larcerto.sh start|so depois de um reboot (o libvirt do host faz as VMs nascerem em ERROR)" ;;
    infra) echo "D veja o erro do ansible acima para as VMs dns e ca; o playbook pode ser rodado de novo" ;;
    app) echo "D veja o erro do ansible acima para as VMs db e web; o playbook pode ser rodado de novo" ;;
    dns-host) echo "D o dns-host precisa do ip da VM dns no inventario (ansible/inventory/hosts.ini)" ;;
    checks) echo "D uma checagem da nuvem falhou (a saida do cloud-checks.sh mostra qual); a nuvem subiu mas nao esta provada" ;;
    vms) echo "D uma VM falta ou nao ligou"
      echo "A ./larcerto.sh install-app --from terraform|cria o que falta (o apply so cria o que nao existe)" ;;
  esac
}

# fail_cmd <cmd>|<motivo>: uma linha de comando do bloco de falha, com o motivo alinhado.
fail_cmd() {
  local cmd="${1%%|*}" why=""
  [[ "$1" == *"|"* ]] && why="${1#*|}"
  if [[ -n "${why}" ]]; then
    printf '  %-38s # %s\n' "${cmd}" "${why}"
  else
    printf '  %s\n' "${cmd}"
  fi
}

# fail_block <n> <total> <etapa> <codigo> <funcao de dica> <comando de retomar>
fail_block() {
  local n="$1" total="$2" step="$3" rc="$4" hint="$5" cont="$6" line dica="" e
  local -a ver=() antes=()
  while IFS= read -r line; do
    case "${line}" in
      "D "*) dica="${line#D }" ;;
      "V "*) ver+=("${line#V }") ;;
      "A "*) antes+=("${line#A }") ;;
    esac
  done < <("${hint}" "${step}")
  {
    echo
    echo "FALHOU na etapa ${n}/${total} (${step}), codigo ${rc}"
    echo "Dica: ${dica:-veja o erro acima}"
    if [[ "${#ver[@]}" -gt 0 ]]; then
      echo "Para ver:"
      for e in "${ver[@]}"; do fail_cmd "${e}"; done
    fi
    echo "Para continuar:"
    for e in "${antes[@]}"; do fail_cmd "${e}"; done
    fail_cmd "${cont}"
  } >&2
}

# Roda a lista de etapas. Argumentos: modo (install|start), etapa inicial (--from), etapas...
run_steps() {
  local mode="$1" from="$2"
  shift 2
  local steps=("$@") total="${#steps[@]}" n=0 started=0 step rc
  local cont prefix=step_ hint=step_hint
  if [[ "${mode}" == clear ]]; then
    prefix=clear_
    hint=clear_hint
  fi
  for step in "${steps[@]}"; do
    n=$((n + 1))
    [[ "${step}" == "${from}" ]] && started=1
    # install-app, start-app e recreate-app conferem os pre-requisitos mesmo com --from. No install
    # e up, o --from comeca exatamente na etapa: o prereqs e do install, e o up tem o ready.
    if [[ "${started}" -eq 0 ]] && ! [[ "${step}" == prereqs && "${mode}" =~ ^(install|start|recreate)$ ]]; then
      continue
    fi
    [[ "${step}" == "${TIMER_FROM:-}" ]] && TIMER_T0="${SECONDS}"
    echo "==> [${n}/${total}] ${step}"
    # set -e dentro da subshell: um comando que falha no meio da etapa para a etapa.
    # Nao pode ficar num "||" (o bash desliga o set -e la dentro).
    set +e
    ( set -e; "${prefix}${step//-/_}" )
    rc=$?
    set -e
    if [[ "${rc}" -eq 0 ]]; then
      continue
    fi
    if [[ "${step}" == prereqs && "${mode}" != setup ]]; then
      return 1
    fi
    if [[ "${mode}" == setup ]]; then
      cont="./larcerto.sh install --from ${step}"
    elif [[ "${mode}" == up ]]; then
      cont="./larcerto.sh up --from ${step}"
    elif [[ "${mode}" == clear ]]; then
      cont="./larcerto.sh clear-all --yes"
      [[ "${CLEAR_KEEP_IMAGES:-0}" == 1 ]] && cont+=" --keep-images"
    elif [[ "${mode}" == recreate && "${step}" == destroy ]]; then
      cont="./larcerto.sh recreate-app"
    elif [[ "${mode}" == install || "${mode}" == recreate ]]; then
      cont="./larcerto.sh install-app --from ${step}"
    else
      cont="./larcerto.sh start-app"
    fi
    # prechecks falhou: quase sempre e um resto do Kolla quebrado; continuar do clean-kolla limpa antes
    [[ "${step}" == prechecks && "${mode}" == setup ]] && cont="${cont% prechecks} clean-kolla"
    fail_block "${n}" "${total}" "${step}" "${rc}" "${hint}" "${cont}"
    return "${rc}"
  done
  return 0
}

# Ultima linha de sucesso: a URL e como fazer o navegador confiar na CA.
resumo_sucesso() {
  echo "Pronto. Abra ${DOMAIN_URL}"
  echo "Para o navegador confiar no HTTPS: ./larcerto.sh cert trust (ou importe ${CA_CERT} a mao)."
}

install_app() {
  local from="prereqs"
  if [[ "${1:-}" == --from ]]; then
    from="$(from_alias "${2:-}")"
    if [[ -z "${from}" ]] || ! [[ " ${INSTALL_STEPS[*]} " == *" ${from} "* ]]; then
      echo "Etapa desconhecida: '${from}'. Etapas validas: ${INSTALL_STEPS[*]}" >&2
      return 1
    fi
  elif [[ -n "${1:-}" ]]; then
    echo "Uso: ./larcerto.sh install-app [--from <etapa>]" >&2
    return 1
  fi
  MODE=install
  run_steps install "${from}" "${INSTALL_STEPS[@]}"
  resumo_sucesso
}

# phase_run <comando> <modo> <nome da lista de etapas> [--from <etapa>]: install e up.
# Cada um valida o --from contra a propria lista (o nome antigo vira o novo pelo from_alias).
phase_run() {
  local cmd="$1" mode="$2" list="$3"
  shift 3
  local -n phase_steps="${list}"
  local from="${phase_steps[0]}"
  if [[ "${1:-}" == --from && $# -le 2 ]]; then
    from="$(from_alias "${2:-}")"
    if [[ -z "${from}" ]] || ! [[ " ${phase_steps[*]} " == *" ${from} "* ]]; then
      echo "Etapa desconhecida: '${from}'. Etapas validas: ${phase_steps[*]}" >&2
      return 1
    fi
  elif [[ $# -gt 0 ]]; then
    echo "Uso: ./larcerto.sh ${cmd} [--from <etapa>]" >&2
    return 1
  fi
  MODE=install
  # os containers do Kolla so existem depois do deploy: o prereqs do install nao os exige
  PREREQS_NEED_KOLLA=0
  run_steps "${mode}" "${from}" "${phase_steps[@]}"
}

# Sem "|| return": o bash desligaria o set -e das etapas (ver run_steps); o set -e do larcerto.sh
# encerra com o codigo da etapa que falhou.
# install: instala e configura, baixa as imagens e confere o host; nao sobe nada.
run_install() {
  phase_run install setup LAB_INSTALL_STEPS "$@"
  echo "Instalado. Para subir a nuvem e a app: ./larcerto.sh up"
}

run_up() {
  phase_run up up UP_STEPS "$@"
  resumo_sucesso
  echo "Painel: https://${CERT_CLOUD_FQDN}"
}

start_app() {
  if [[ -n "${1:-}" ]]; then
    echo "Uso: ./larcerto.sh start-app" >&2
    return 1
  fi
  MODE=start
  run_steps start prereqs "${START_APP_STEPS[@]}"
  resumo_sucesso
}

# Apaga a infra da app (Terraform) e recria tudo; o projeto, o devops1 e a CA ficam.
recreate_app() {
  local yes=0 resposta="" s
  case "${1:-}" in
    "") ;;
    --yes) yes=1 ;;
    *) echo "Uso: ./larcerto.sh recreate-app [--yes]" >&2; return 1 ;;
  esac
  if [[ -n "${2:-}" ]]; then
    echo "Uso: ./larcerto.sh recreate-app [--yes]" >&2
    return 1
  fi
  if [[ "${yes}" -eq 0 ]]; then
    echo "Isto apaga as 4 VMs do projeto larcerto (dns, ca, db, web), a rede, o roteador e os floating IPs."
    echo "Anuncios e fotos criados na nuvem se perdem (a semente volta). O projeto, o devops1 e a CA ficam."
    printf 'Apagar e recriar as VMs do projeto larcerto? Digite larcerto para confirmar: '
    read -r resposta || true
    if [[ "${resposta}" != larcerto ]]; then
      echo "Cancelado."
      return 1
    fi
  fi
  MODE=recreate
  TIMER_FROM=destroy
  TIMER_T0="${SECONDS}"
  run_steps recreate prereqs "${RECREATE_STEPS[@]}"
  s=$((SECONDS - TIMER_T0))
  printf 'Recriado em %dmin%02ds\n' $((s / 60)) $((s % 60))
  resumo_sucesso
}


# clear-all: apaga o projeto inteiro e nao sobe nada de volta. Cada etapa pula o que ja nao existe,
# entao repetir o comando e o jeito de continuar depois de uma falha.
clear_tem_kolla() {
  grep -q . <<<"$(docker_cmd ps -aq --filter label=kolla_version 2>/dev/null)"
}

# 0 = ha VMs do Terraform para apagar com a nuvem no ar; senao diz por que pula.
clear_ha_app() {
  if ! clear_tem_kolla; then
    echo "pulado: nenhum container do Kolla (a nuvem ja foi apagada)"
    return 1
  fi
  if [[ ! -f "${TFSTATE}" ]]; then
    echo "pulado: sem terraform/terraform.tfstate (nenhuma VM do Terraform para apagar)"
    return 1
  fi
}

# A nuvem so sobe aqui para o terraform destroy (destroy-app) poder apagar as VMs pela API. Se ela nao sobe
# (Kolla quebrado: keepalived/haproxy mortos, sem VIP), o clear-all segue: a etapa kolla apaga containers e
# volumes, e as VMs com eles; a etapa files apaga o tfstate. A marca CLEAR_SEM_API diz ao destroy-app para pular.
clear_start() {
  clear_ha_app || return 0
  local rc
  set +e
  ( set -e; cmd_start )
  rc=$?
  set -e
  [[ "${rc}" -eq 0 ]] && return 0
  : >"${CLEAR_SEM_API}"
  echo "AVISO: a nuvem nao subiu (codigo ${rc}); o clear-all segue sem o destroy-app: a etapa kolla apaga as VMs junto com os containers e os volumes" >&2
}

clear_destroy_app() {
  clear_ha_app || return 0
  if [[ -f "${CLEAR_SEM_API}" ]]; then
    echo "pulado: a nuvem nao subiu na etapa start (sem a API, o terraform destroy nao roda); as VMs saem na etapa kolla"
    return 0
  fi
  step_destroy
}

clear_dns_host() {
  step "dns-host --down: removendo DNS de ${DNS_DOMAIN} da br-ex"
  if ! run_as_root resolvectl revert br-ex 2>/dev/null; then
    echo "pulado: resolvectl revert br-ex falhou (br-ex ja nao existe?)"
  fi
}

clear_ext_net() {
  if ! ip link show br-ex >/dev/null 2>&1; then
    echo "pulado: br-ex nao existe"
    return 0
  fi
  cmd_ext_net --down
}

# Sem venv/passwords.yml e sem container: um clear anterior ja apagou tudo, entao nao ha o que destruir
# (o kolla-ansible nem existe mais). Com container vivo, segue e falha com a mensagem de sempre.
clear_kolla() {
  if { [[ ! -x "${KOLLA_BIN}" ]] || [[ ! -f "${PASSWORDS_FILE}" ]]; } && ! clear_tem_kolla; then
    echo "pulado: nenhum container do Kolla e sem kolla-ansible ou passwords.yml (ja foi apagado)"
    return 0
  fi
  cmd_kolla destroy
}

# Imagens quay.io/openstack.kolla/*: so elas (a alpine do run_as_root e outras ficam).
clear_images() {
  local ref n=0 refs
  if [[ "${CLEAR_KEEP_IMAGES:-0}" == 1 ]]; then
    echo "pulado: --keep-images"
    return 0
  fi
  step "Imagens do Kolla (quay.io/openstack.kolla/*)"
  refs="$(docker_cmd image ls --format '{{.Repository}}:{{.Tag}}' | grep '^quay\.io/openstack\.kolla/' | sort -u || true)"
  while IFS= read -r ref; do
    [[ -n "${ref}" ]] || continue
    docker_cmd image rm "${ref}" >/dev/null
    n=$((n + 1))
  done <<<"${refs}"
  if [[ "${n}" -eq 0 ]]; then
    echo "pulado: nenhuma imagem do Kolla"
  else
    echo "${n} imagens do Kolla apagadas."
  fi
}

clear_app_local() {
  local ids
  step "App local (Docker Compose larcerto): containers, volumes e imagens"
  ids="$(docker_cmd ps -aq --filter label=com.docker.compose.project=larcerto)"
  if [[ -n "${ids}" ]]; then
    # shellcheck disable=SC2086
    docker_cmd rm -f ${ids} >/dev/null
  fi
  docker_cmd volume rm larcerto_db_data larcerto_uploads >/dev/null 2>&1 || true
  docker_cmd image rm larcerto-web larcerto-tests >/dev/null 2>&1 || true
  echo "App local apagada."
}

clear_files() {
  step "Arquivos gerados: state do Terraform, inventario, credenciais, CA e certificados"
  rm -f "${TFSTATE}" "${TFSTATE}.backup" "${HOSTS_INI}" "${CLOUDS_YAML}" \
    "${SCRIPT_DIR}/cloud/secrets/devops1.password" "${SCRIPT_DIR}/kolla-config/clouds.yaml" \
    "${SCRIPT_DIR}"/kolla-config/*-openrc*.sh
  if [[ -d "${CERT_PKI_DIR}" ]]; then
    find "${CERT_PKI_DIR}" -mindepth 1 -maxdepth 1 ! -name .gitkeep -exec rm -rf {} +
  fi
  echo "Arquivos gerados apagados."
}

# Configuracao gerada: so depois de kolla e destroy-app (o run_steps para na primeira falha), senao as
# senhas se perderiam com volumes ainda vivos. A chave SSH pessoal nunca e tocada.
clear_config() {
  local f fez=0
  step "Configuracao gerada: passwords.yml, secrets.yml, app/.env e a chave SSH do lab"
  for f in "${PASSWORDS_FILE}" "${SECRETS_YML}" "${SCRIPT_DIR}/app/.env" "${SSH_KEY}" "${SSH_PUB}"; do
    [[ -e "${f}" ]] && fez=1
    rm -f "${f}"
  done
  if [[ "${fez}" -eq 1 ]]; then
    echo "Configuracao gerada apagada."
  else
    echo "pulado: nenhum arquivo de configuracao gerado"
  fi
}

clear_trust() {
  local db
  if ! command -v certutil >/dev/null 2>&1; then
    echo "pulado: certutil ausente"
    return 0
  fi
  cert_bancos_nss
  if [[ "${#CERT_BANCOS[@]}" -eq 0 ]]; then
    echo "pulado: nenhum banco NSS do usuario"
    return 0
  fi
  for db in "${CERT_BANCOS[@]}"; do
    if ! certutil -L -d "${db}" -n "${CERT_NOME_NSS}" >/dev/null 2>&1; then
      echo "${db}: nao estava"
    elif certutil -D -d "${db}" -n "${CERT_NOME_NSS}" >/dev/null 2>&1; then
      echo "${db}: removido"
    else
      echo "${db}: falhou (remova a CA LarCerto pelas configuracoes do navegador)"
    fi
  done
}

# dummy0 e dummy1 (nomes do globals.yml): so apaga se for do tipo dummy, nunca uma placa.
clear_network() {
  local ifc vistas=" "
  for ifc in "$(network_iface)" "$(external_iface)"; do
    [[ "${vistas}" == *" ${ifc} "* ]] && continue
    vistas+="${ifc} "
    if ! ip link show "${ifc}" >/dev/null 2>&1; then
      echo "pulado: ${ifc} nao existe"
    elif grep -qw dummy <<<"$(ip -d link show "${ifc}" 2>/dev/null)"; then
      run_as_root ip link del "${ifc}"
      echo "${ifc} removida."
    else
      echo "pulado: ${ifc} nao e do tipo dummy"
    fi
  done
}

# Colecoes do kolla-ansible install-deps (requirements-core.yml + requirements.yml). Outras coleções
# de ~/.ansible/collections podem ser de outros projetos e ficam.
CLEAR_COLECOES=(ansible.netcommon ansible.posix ansible.utils community.crypto community.general
  community.docker containers.podman openstack.kolla)

# Venv, colecoes do Ansible, Terraform e providers: o que o install baixa e constroi. Vem depois da etapa
# kolla, que precisa do venv.
# Apaga um caminho do lab. O kolla-ansible roda como root com as colecoes da home do usuario, e o
# Python deixava __pycache__ de root la dentro: se o rm comum falhar, repete como root no mesmo caminho.
clear_rm() {
  rm -rf -- "$1" 2>/dev/null && return 0
  echo "sem permissao em ${1}: apagando como root (arquivos criados pelo kolla-ansible)"
  run_as_root rm -rf -- "$1"
}

clear_tools() {
  local col dir="${HOME}/.ansible/collections/ansible_collections" fez=0 alvo
  if [[ "${CLEAR_KEEP_IMAGES:-0}" == 1 ]]; then
    echo "pulado: --keep-images"
    return 0
  fi
  step "Ferramentas: venv, colecoes do Ansible, Terraform e providers"
  # VENV_DIR vem de VENV_PATH ou de ~/venvs/kolla; nunca apaga "", "/" ou o proprio HOME
  if [[ -n "${VENV_DIR}" && "${VENV_DIR}" != / && "${VENV_DIR}" != "${HOME}" && -e "${VENV_DIR}" \
    && ! -f "${VENV_DIR}/pyvenv.cfg" ]]; then
    echo "pulado: ${VENV_DIR} nao parece um venv (sem pyvenv.cfg)"
  elif [[ -n "${VENV_DIR}" && -f "${VENV_DIR}/pyvenv.cfg" && "${VENV_DIR}" != / && "${VENV_DIR}" != "${HOME}" ]]; then
    clear_rm "${VENV_DIR}"
    echo "venv apagado: ${VENV_DIR}"
    fez=1
  fi
  for col in "${CLEAR_COLECOES[@]}"; do
    for alvo in "${dir}/${col%%.*}/${col#*.}" "${dir}/${col}"-*.info; do
      if [[ -e "${alvo}" ]]; then
        clear_rm "${alvo}"
        fez=1
      fi
    done
  done
  for alvo in "${LOCAL_BIN}/terraform" "${SCRIPT_DIR}/terraform/.terraform"; do
    if [[ -e "${alvo}" ]]; then
      clear_rm "${alvo}"
      echo "apagado: ${alvo}"
      fez=1
    fi
  done
  if [[ "${fez}" -eq 1 ]]; then
    echo "Ferramentas apagadas (venv, colecoes do Ansible do Kolla, Terraform, providers)."
  else
    echo "pulado: nenhuma ferramenta instalada pelo lab"
  fi
}

clear_wired() {
  local nif
  nif="$(network_iface)"
  # a etapa network apagou a dummy: nao ha cabo a reconectar, e o fix-wired reclamaria que ela sumiu
  if [[ "${nif}" == dummy* ]] && ! ip link show "${nif}" >/dev/null 2>&1; then
    echo "pulado: network_interface ${nif} e virtual e ja foi removida (nenhuma placa real a reconectar)"
    return 0
  fi
  cmd_fix_wired
}

clear_hint() {
  case "$1" in
    start) echo "D veja o erro acima; repetir o clear-all e seguro"
      echo "V ./larcerto.sh status|estado do Kolla" ;;
    destroy-app) echo "D veja o erro do terraform destroy acima; repetir e seguro: ele so apaga o que ainda existe" ;;
    ext-net) echo "D veja o erro do iptables acima; o ext-net --down pode ser repetido" ;;
    kolla) echo "D veja o erro do kolla-ansible destroy acima; se ele reclamou de processos qemu, sobrou VM fora do Terraform: apague-as"
      echo "V openstack server list --all-projects|com o kolla-config/clouds.yaml do admin" ;;
    images) echo "D o docker image rm falhou: alguma imagem ainda tem container; repetir o clear-all e seguro" ;;
    network) echo "D o ip link del falhou; veja o erro acima e repita o clear-all" ;;
    wired) echo "D o cabo ficou sem IPv4: confira o cabo e o DHCP"
      echo "A ./larcerto.sh fix-wired|pede o IP do cabo de novo" ;;
    *) echo "D veja o erro acima; repetir o clear-all e seguro" ;;
  esac
}

clear_all() {
  local yes=0 resposta="" s arg rc
  local uso="Uso: ./larcerto.sh clear-all [--yes] [--keep-images]"
  CLEAR_KEEP_IMAGES=0
  for arg in "$@"; do
    case "${arg}" in
      --yes) yes=1 ;;
      --keep-images) CLEAR_KEEP_IMAGES=1 ;;
      --manter-imagens) # apelido do nome antigo
        echo "AVISO: --manter-imagens agora e --keep-images; seguindo igual" >&2
        CLEAR_KEEP_IMAGES=1
        ;;
      *) echo "${uso}" >&2; return 1 ;;
    esac
  done
  if [[ "${yes}" -eq 0 ]]; then
    echo "Isto APAGA o projeto inteiro e nao sobe nada de volta:"
    echo "  - as VMs da app (terraform destroy) e o OpenStack (kolla-ansible destroy: containers e volumes)"
    echo "  - a app local: containers, volumes larcerto_db_data e larcerto_uploads, imagens"
    echo "  - terraform.tfstate, ansible/inventory/hosts.ini, cloud/secrets/, kolla-config/clouds.yaml e openrc"
    echo "  - a CA e todos os certificados (ansible/files/pki) e a CA LarCerto nos navegadores"
    echo "  - kolla-config/passwords.yml, ansible/group_vars/all/secrets.yml, app/.env e a chave SSH do lab (~/.ssh/larcerto_ed25519)"
    echo "  - as interfaces dummy0 e dummy1 (so se forem do tipo dummy)"
    if [[ "${CLEAR_KEEP_IMAGES}" -eq 1 ]]; then
      echo "  (com --keep-images: as imagens do Kolla, o venv, as colecoes do Ansible e o Terraform ficam)"
    else
      echo "  - as imagens do Kolla (~11 GB), o venv (~/venvs/kolla), as colecoes do Ansible do Kolla,"
      echo "    o Terraform (~/.local/bin/terraform) e terraform/.terraform/"
    fi
    echo "Ficam: os arquivos do repositorio, os pacotes do sistema e a sua chave SSH pessoal."
    printf 'Digite yes para apagar tudo, ou qualquer outra coisa para cancelar: '
    read -r resposta || true
    if [[ "${resposta}" != yes ]]; then
      echo "Cancelado."
      echo "Nada foi apagado."
      return 1
    fi
  fi
  MODE=clear
  TIMER_T0="${SECONDS}"
  # marca entre etapas (cada etapa roda numa subshell): a nuvem nao subiu no start
  CLEAR_SEM_API="${TMPDIR:-/tmp}/larcerto-clear-sem-api.$$"
  rm -f "${CLEAR_SEM_API}"
  set +e
  run_steps clear start "${CLEAR_STEPS[@]}"
  rc=$?
  set -e
  rm -f "${CLEAR_SEM_API}"
  [[ "${rc}" -eq 0 ]] || return "${rc}"
  s=$((SECONDS - TIMER_T0))
  printf 'Tudo apagado em %dmin%02ds\n' $((s / 60)) $((s % 60))
  echo "Para subir de novo: ./larcerto.sh install e depois ./larcerto.sh up"
}
