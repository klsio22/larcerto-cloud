# clean-kolla: tira do caminho um Kolla quebrado antes do prechecks/deploy.
# Carregado pelo larcerto.sh; so define funcoes.
#
# Dois restos que travam o prechecks (visto em 27/11/2026, depois que as imagens sumiram do Docker):
#   1. container do Kolla cuja imagem nao existe mais: nao religa ("snapshot ... does not exist");
#   2. processo de container que o Docker ja esqueceu, ainda vivo num docker-<id>.scope do systemd,
#      segurando portas do VIP (3306 do MariaDB, 5672 do RabbitMQ);
#   3. sockets do libvirt que o nova_libvirt deixou em /run/libvirt ao morrer (ele divide o /run com o
#      host): o prechecks ve o libvirt-sock e acusa "host libvirt is running" (visto em 29/11/2026).
# Volumes nunca sao apagados: o deploy recria os containers em cima dos mesmos dados.
# shellcheck shell=bash

# 0 = o scope roda o kolla_start (todo container do Kolla comeca por ele).
limpa_scope_e_kolla() {
  grep -q 'kolla_start' <<<"$(systemd-cgls --no-pager -u "$1" 2>/dev/null)"
}

# 0 = a imagem nao existe (o Docker respondeu "No such image"); 1 = existe; 2 = o Docker nao respondeu.
# So "nao existe" conta: uma falha passageira do Docker nao pode apagar um container saudavel.
limpa_imagem_ausente() {
  local err
  if err="$(docker_cmd image inspect "$1" 2>&1 >/dev/null)"; then
    return 1
  fi
  grep -qi 'no such image' <<<"${err}" && return 0
  echo "Erro: o Docker nao respondeu sobre a imagem $1: ${err}" >&2
  return 2
}

# Para o scope de um container (pelo id completo), se ainda estiver ativo.
# Vale para container com o label kolla_version: o processo dele e do Kolla, e o rm -f o mataria de todo jeito.
limpa_para_scope() {
  local scope="docker-$1.scope"
  if systemctl is-active --quiet "${scope}" 2>/dev/null; then
    run_as_root systemctl stop "${scope}"
  fi
}

LIBVIRT_RUN_DIR="${LIBVIRT_RUN_DIR:-/run/libvirt}"
# Servicos do libvirt do host que, ativos, fazem o socket ser de verdade (fora o HOST_LIBVIRT_UNITS do common.sh).
LIBVIRT_HOST_UNITS_EXTRA=(libvirtd-ro.socket libvirtd-admin.socket virtqemud.socket virtqemud)

# Apaga os sockets de /run/libvirt so quando ninguem os usa: o nova_libvirt nao esta rodando, nenhum libvirt
# do host esta ativo (servico ou processo) e nenhum processo escuta neles. Saida: o numero de apagados.
limpa_sockets_libvirt() {
  local f u
  local -a socks=()
  for f in "${LIBVIRT_RUN_DIR}"/*; do
    [[ -S "${f}" ]] && socks+=("${f}")
  done
  [[ "${#socks[@]}" -gt 0 ]] || { echo 0; return 0; }
  # Docker sem resposta: nao da para saber se o nova_libvirt roda; nao apaga.
  if ! u="$(docker_cmd ps -q --filter 'name=^nova_libvirt$' --filter status=running)"; then
    echo "Erro: o Docker nao respondeu sobre o nova_libvirt; sockets do libvirt ficam" >&2
    echo 0
    return 0
  fi
  [[ -z "${u}" ]] || { echo 0; return 0; }
  for u in "${HOST_LIBVIRT_UNITS[@]}" "${LIBVIRT_HOST_UNITS_EXTRA[@]}"; do
    systemctl is-active --quiet "${u}" 2>/dev/null && { echo 0; return 0; }
  done
  pgrep -x 'libvirtd|virtqemud|virtlogd' >/dev/null 2>&1 && { echo 0; return 0; }
  grep -qF "${LIBVIRT_RUN_DIR}/" <<<"$(ss -xlH 2>/dev/null)" && { echo 0; return 0; }
  run_as_root rm -f -- "${socks[@]}" >&2 || { echo 0; return 1; }
  echo "${#socks[@]}"
}

cmd_clean_kolla() {
  if [[ $# -gt 0 ]]; then
    echo "Uso: ./larcerto.sh clean-kolla" >&2
    return 1
  fi
  local n=0 id img nome scope conhecidos lista rc

  # Sem resposta do Docker, a lista de conhecidos sairia vazia e todo scope do Kolla pareceria orfao.
  if ! lista="$(docker_cmd ps -a --no-trunc --filter label=kolla_version --format '{{.ID}} {{.Image}} {{.Names}}')" \
    || ! conhecidos="$(docker_cmd ps -aq --no-trunc)"; then
    echo "Erro: o Docker nao respondeu; nada foi limpo" >&2
    return 1
  fi

  # 1. containers do Kolla sem a imagem: para o processo que sobrou e apaga o container.
  while read -r id img nome; do
    [[ -n "${id}" ]] || continue
    rc=0
    limpa_imagem_ausente "${img}" || rc=$?
    [[ "${rc}" -eq 1 ]] && continue
    [[ "${rc}" -eq 2 ]] && return 1
    limpa_para_scope "${id}" || return 1
    if ! docker_cmd rm -f "${id}" >/dev/null; then
      echo "Erro: nao consegui apagar o container ${nome} (${id:0:12})" >&2
      return 1
    fi
    echo "apagado: ${nome} (imagem ausente)"
    n=$((n + 1))
  done <<<"${lista}"

  # 2. scopes de containers que o Docker nao conhece mais, e so os do Kolla.
  conhecidos="$(docker_cmd ps -aq --no-trunc)" || return 1
  while read -r scope; do
    [[ "${scope}" == docker-*.scope ]] || continue
    id="${scope#docker-}"
    id="${id%.scope}"
    grep -qxF "${id}" <<<"${conhecidos}" && continue
    limpa_scope_e_kolla "${scope}" || continue
    run_as_root systemctl stop "${scope}" || return 1
    echo "encerrado: ${scope} (processo orfao do Kolla)"
    n=$((n + 1))
  done < <(systemctl list-units 'docker-*.scope' --plain --no-legend 2>/dev/null | awk '{ print $1 }')

  # 3. sockets orfaos do libvirt (o nova_libvirt morreu e deixou em /run/libvirt).
  local socks
  socks="$(limpa_sockets_libvirt)" || return 1
  if [[ "${socks}" -gt 0 ]]; then
    echo "apagados: ${socks} socket(s) orfao(s) do libvirt em ${LIBVIRT_RUN_DIR} (o nova_libvirt parou e deixou)"
    n=$((n + socks))
  fi

  if [[ "${n}" -eq 0 ]]; then
    echo "clean-kolla: nada a limpar"
  else
    echo "clean-kolla: ${n} item(ns) limpo(s); o deploy recria os containers"
  fi
}
