# Funcoes comuns dos modulos de scripts/ (carregadas pelo larcerto.sh).
# shellcheck shell=bash

GLOBALS_YML="${SCRIPT_DIR}/kolla-config/globals.yml"

step() {
  echo "==> $*"
}

run_as_root() {
  if [[ "${EUID}" -eq 0 ]]; then
    "$@"
    return 0
  fi
  if sudo -n true 2>/dev/null; then
    sudo "$@"
    return $?
  fi
  if docker info >/dev/null 2>&1; then
    docker run --rm --privileged --pid=host alpine:3.20 \
      nsenter -t 1 -m -u -i -n -- "$@"
    return $?
  fi
  echo "Precisa de root: configure sudo NOPASSWD, entre no grupo docker, ou digite a senha." >&2
  sudo "$@"
}

DOCKER=()
# O libvirt do host divide o /run com o nova_libvirt do Kolla e o virtlogd dele pega as VMs (ERROR,
# sem console.log): parar sem disable, para ele voltar no boot.
HOST_LIBVIRT_UNITS=(libvirtd.socket libvirtd virtlogd.socket virtlogd)

host_libvirt_active() {
  local unit
  for unit in "${HOST_LIBVIRT_UNITS[@]}"; do
    [[ "$(systemctl is-active "${unit}" 2>/dev/null || true)" == active ]] && return 0
  done
  return 1
}

stop_host_libvirt() {
  host_libvirt_active || return 1
  if [[ "${AUTO_STOP_HOST_LIBVIRT:-true}" != "true" ]]; then
    echo "AVISO: libvirt do host ativo; as VMs podem nascer em ERROR" >&2
    return 1
  fi
  run_as_root systemctl stop "${HOST_LIBVIRT_UNITS[@]}" >/dev/null 2>&1 || true
  if host_libvirt_active; then
    echo "AVISO: o libvirt do host continua ativo (o stop precisa de root); as VMs podem nascer em ERROR" >&2
    return 1
  fi
  echo "libvirt do host parado (conflita com o nova_libvirt)"
  return 0
}

init_docker() {
  if [[ "${#DOCKER[@]}" -gt 0 ]]; then
    return 0
  fi
  if docker info >/dev/null 2>&1; then
    DOCKER=(docker)
  elif sudo docker info >/dev/null 2>&1; then
    DOCKER=(sudo docker)
  else
    echo "Erro: sem permissao para acessar o Docker." >&2
    exit 1
  fi
}

docker_cmd() {
  init_docker
  "${DOCKER[@]}" "$@"
}

read_globals() {
  local key="$1"
  local default="$2"
  local val=""
  if [[ -f "${GLOBALS_YML}" ]]; then
    val="$(grep -E "^${key}:" "${GLOBALS_YML}" 2>/dev/null | head -1 \
      | sed -E 's/^[^:]+:[[:space:]]*"?([^"#]+)"?.*/\1/' \
      | tr -d '[:space:]')"
  fi
  printf '%s\n' "${val:-${default}}"
}
