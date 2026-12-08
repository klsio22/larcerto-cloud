# Rede do lab: dummy0 (Neutron), dummy1 (so host, VIP), br-ex (fix-wired), NAT do ext-net e split DNS do host.
# shellcheck shell=bash

network_iface() {
  read_globals network_interface dummy1
}

external_iface() {
  read_globals neutron_external_interface dummy0
}

vip_address() {
  read_globals kolla_internal_vip_address 10.99.0.250
}

SYS_CLASS_NET="${SYS_CLASS_NET:-/sys/class/net}"
is_virtual_iface() {
  [[ -e "${SYS_CLASS_NET}/$1" && ! -e "${SYS_CLASS_NET}/$1/device" ]]
}

host_net_cidr() {
  local vip
  vip="$(vip_address)"
  echo "${vip%.*}.1/24"
}

uplink_iface() {
  # Sem rota o ip sai com erro: com pipefail isso pararia o larcerto.sh antes da mensagem de erro.
  { ip route get 1.1.1.1 2>/dev/null || true; } | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
}

IP_NONLOCAL_BIND_FILE="${IP_NONLOCAL_BIND_FILE:-/proc/sys/net/ipv4/ip_nonlocal_bind}"

host_net_up() {
  local nif cidr
  # O haproxy so sobe se abrir o VIP, e o keepalived so poe o VIP com o haproxy vivo; o Kolla grava
  # isto no /etc/sysctl.conf, que nem toda distro le no boot.
  if [[ "$(cat "${IP_NONLOCAL_BIND_FILE}" 2>/dev/null)" != "1" ]]; then
    run_as_root sysctl -w net.ipv4.ip_nonlocal_bind=1 >/dev/null
    echo "net.ipv4.ip_nonlocal_bind=1 (o haproxy abre o VIP antes do keepalived)."
  fi
  nif="$(network_iface)"
  [[ "${nif}" == dummy* ]] || return 0
  cidr="$(host_net_cidr)"
  if ! ip link show "${nif}" >/dev/null 2>&1; then
    run_as_root ip link add "${nif}" type dummy
    echo "${nif} criada (rede so do host)."
  fi
  if ! grep -q "inet ${cidr} " <<<"$(ip -4 -o addr show "${nif}" 2>/dev/null)"; then
    run_as_root ip addr add "${cidr}" dev "${nif}"
  fi
  # Uma dummy nasce sem MULTICAST: o keepalived precisa dele no VRRP, senao desativa a instancia
  # e o VIP nunca aparece.
  if ! grep -qE '[<,]MULTICAST[,>]' <<<"$(ip -br link show "${nif}" 2>/dev/null)"; then
    run_as_root ip link set "${nif}" multicast on
    # Um keepalived rodando so rele a interface quando reinicia.
    if grep -qx keepalived <<<"$(docker_cmd ps --format '{{.Names}}' 2>/dev/null)"; then
      docker_cmd restart keepalived >/dev/null
      echo "keepalived reiniciado (${nif} agora com multicast)."
    fi
  fi
  if ! grep -q 'UP' <<<"$(ip -br link show "${nif}" 2>/dev/null)"; then
    run_as_root ip link set "${nif}" up
  fi
  echo "${nif} ativa: ${cidr} (VIP $(vip_address))"
}

# O keepalived traz o VIP de volta alguns segundos depois dos containers: sem esperar, o Terraform
# falha com "no route to host".
wait_vip() {
  local vip t0="${SECONDS}"
  vip="$(vip_address)"
  step "Esperar a API da nuvem em ${vip}:5000"
  until curl -s -o /dev/null --noproxy '*' --max-time 3 "http://${vip}:5000/"; do
    if [[ $((SECONDS - t0)) -ge "${VIP_WAIT:-90}" ]]; then
      echo "AVISO: a API em ${vip}:5000 nao respondeu em ${VIP_WAIT:-90}s (o VIP saiu da interface?); veja ./larcerto.sh status" >&2
      return 1
    fi
    sleep 2
  done
  echo "API respondendo em ${vip}:5000."
}

cmd_dummy0() {
  local ext
  ext="$(external_iface)"
  if ! command -v ip >/dev/null 2>&1; then
    echo "Erro: comando 'ip' nao encontrado." >&2
    exit 1
  fi
  if ip link show "${ext}" >/dev/null 2>&1; then
    echo "${ext} ja existe."
  else
    run_as_root ip link add "${ext}" type dummy
    echo "${ext} criada."
  fi
  if ! grep -q 'UP' <<<"$(ip -br link show "${ext}" 2>/dev/null)"; then
    run_as_root ip link set "${ext}" up
  fi
  echo "${ext} esta ativa."
  host_net_up
}

cmd_fix_wired() {
  local nif ext
  nif="$(network_iface)"
  ext="$(external_iface)"
  step "Rede: network_interface=${nif} neutron_external=${ext}"

  if [[ "${nif}" == "${ext}" ]]; then
    echo "Erro: network_interface e neutron_external_interface sao iguais (${nif}). Corrige globals.yml." >&2
    return 1
  fi

  if ovs_db_running; then
    step "Portas br-ex antes"
    print_br_ex_ports
    if mgmt_on_br_ex; then
      step "Removendo ${nif} de br-ex (nao remove ${ext})"
      docker_cmd exec openvswitch_db ovs-vsctl --if-exists del-port br-ex "${nif}"
    else
      echo "    ${nif} nao esta em br-ex"
    fi
    step "Portas br-ex depois"
    print_br_ex_ports
  else
    step "openvswitch_db nao esta Up — so a restaurar NetworkManager"
  fi

  if [[ "${nif}" == dummy* ]] && ! ip link show "${nif}" >/dev/null 2>&1; then
    echo "Erro: ${nif} nao existe (reboot?). Recrie com ./larcerto.sh start (ou ./larcerto.sh dummy0)" >&2
    return 1
  fi
  if is_virtual_iface "${nif}"; then
    echo "pulado: network_interface virtual (${nif}); nenhuma placa real a reconectar"
    return 0
  fi

  if ! command -v nmcli >/dev/null 2>&1; then
    echo "Erro: nmcli nao encontrado." >&2
    return 1
  fi

  step "NetworkManager: ativar cabo em ${nif}"
  local conn
  conn="$(nmcli -t -f NAME,DEVICE connection show 2>/dev/null | awk -F: -v d="${nif}" '$2 == d { print $1; exit }')"
  if [[ -n "${conn}" ]]; then
    echo "    ligacao: ${conn}"
    nmcli connection up "${conn}"
  else
    nmcli device connect "${nif}"
  fi

  sleep 2
  step "Enderecos em ${nif}"
  ip -br addr show "${nif}" | sed 's/^/    /'
  if ! grep -q 'inet ' <<<"$(ip -4 -o addr show "${nif}" 2>/dev/null)"; then
    echo "FALHA: ${nif} sem IPv4. Verifica cabo/DHCP." >&2
    return 1
  fi
  echo "Cabo OK"
}

EXT_NET_CIDR="172.24.4.0/24"
EXT_NET_GW="172.24.4.1/24"
EXT_NET_TAG="lab-ext-net"
EXT_NET_WAIT="${EXT_NET_WAIT:-30}"
IP_FORWARD_FILE="${IP_FORWARD_FILE:-/proc/sys/net/ipv4/ip_forward}"

# DOCKER-USER quando o Docker gerencia o iptables, senao FORWARD (UFW ou Docker podem deixar em DROP); regras na posicao 1.
forward_chain() {
  if run_as_root iptables -t filter -nL DOCKER-USER >/dev/null 2>&1; then
    echo DOCKER-USER
  else
    echo FORWARD
  fi
}

ext_net_rules() {
  local nif="$1" chain="$2"
  local tag=(-m comment --comment "${EXT_NET_TAG}")
  printf '%s\n' \
    "nat POSTROUTING -s ${EXT_NET_CIDR} ! -d ${EXT_NET_CIDR} -o ${nif} ${tag[*]} -j MASQUERADE" \
    "filter ${chain} -i br-ex -o ${nif} ${tag[*]} -j ACCEPT" \
    "filter ${chain} -i ${nif} -o br-ex -m conntrack --ctstate RELATED,ESTABLISHED ${tag[*]} -j ACCEPT"
}

cmd_ext_net() {
  local mode="up"
  case "${1:-}" in
    "") ;;
    --down) mode="down" ;;
    *) echo "Uso: larcerto.sh ext-net [--down]" >&2; return 1 ;;
  esac

  local nif chain i
  for ((i = 0; i < EXT_NET_WAIT; i++)); do
    ip link show br-ex >/dev/null 2>&1 && break
    sleep 1
  done
  if ! ip link show br-ex >/dev/null 2>&1; then
    echo "Erro: br-ex nao existe (lab parado? ./larcerto.sh start)" >&2
    return 1
  fi
  chain="$(forward_chain)"

  # Todo comando como root termina em "|| return 1": chamada dentro de "if !", a funcao roda sem set -e.
  local table ch rule line
  if [[ "${mode}" == "down" ]]; then
    step "ext-net --down: removendo ${EXT_NET_GW} da br-ex e regras ${EXT_NET_TAG}"
    local current
    for table in nat filter; do
      current="$(run_as_root iptables -t "${table}" -S)" || return 1
      while read -r line; do
        [[ -n "${line}" ]] || continue
        # shellcheck disable=SC2086
        run_as_root iptables -t "${table}" ${line/#-A /-D } || return 1
      done < <(grep -- "--comment ${EXT_NET_TAG}" <<<"${current}")
    done
    if grep -q "inet ${EXT_NET_GW} " <<<"$(ip -4 -o addr show br-ex 2>/dev/null)"; then
      run_as_root ip addr del "${EXT_NET_GW}" dev br-ex || return 1
    fi
    echo "ext-net removido. (net.ipv4.ip_forward fica como esta: o Docker tambem depende dele)"
    return 0
  fi

  nif="$(uplink_iface)"
  if [[ -z "${nif}" ]]; then
    echo "Erro: sem rota padrao (host sem internet?); as VMs nao teriam saida. Conecte o cabo ou o Wi-Fi e rode ./larcerto.sh ext-net" >&2
    return 1
  fi
  step "ext-net: br-ex com ${EXT_NET_GW} e NAT de ${EXT_NET_CIDR} via ${nif} (rota padrao)"
  if ! grep -q "inet ${EXT_NET_GW} " <<<"$(ip -4 -o addr show br-ex 2>/dev/null)"; then
    run_as_root ip addr add "${EXT_NET_GW}" dev br-ex || return 1
  fi
  run_as_root ip link set br-ex up || return 1
  if [[ "$(cat "${IP_FORWARD_FILE}" 2>/dev/null)" != "1" ]]; then
    run_as_root sysctl -w net.ipv4.ip_forward=1 >/dev/null || return 1
  fi
  local current
  for table in nat filter; do
    current="$(run_as_root iptables -t "${table}" -S)" || return 1
    while read -r line; do
      [[ -n "${line}" && " ${line} " != *" ${nif} "* ]] || continue
      # shellcheck disable=SC2086
      run_as_root iptables -t "${table}" ${line/#-A /-D } || return 1
    done < <(grep -- "--comment ${EXT_NET_TAG}" <<<"${current}")
  done
  while read -r table ch rule; do
    # shellcheck disable=SC2086
    if ! run_as_root iptables -t "${table}" -C "${ch}" ${rule} 2>/dev/null; then
      run_as_root iptables -t "${table}" -I "${ch}" 1 ${rule} || return 1
    fi
  done < <(ext_net_rules "${nif}" "${chain}")
  ip -4 -br addr show br-ex | sed 's/^/    /'
  echo "ext-net OK (desfazer: ./larcerto.sh ext-net --down)"
}

DNS_DOMAIN="larcerto.com.br"
INVENTORY_INI="${SCRIPT_DIR}/ansible/inventory/hosts.ini"

cmd_dns_host() {
  if [[ "${1:-}" == "--down" ]]; then
    step "dns-host --down: removendo DNS de ${DNS_DOMAIN} da br-ex"
    run_as_root resolvectl revert br-ex
    return 0
  fi
  local ip="${1:-}"
  if [[ -z "${ip}" && -f "${INVENTORY_INI}" ]]; then
    ip="$(grep -A1 '^\[dns\]' "${INVENTORY_INI}" | grep -oE 'ansible_host=[0-9.]+' | cut -d= -f2)"
  fi
  if [[ -z "${ip}" ]]; then
    echo "Uso: larcerto.sh dns-host [<ip da VM dns>|--down] (sem ip: le ${INVENTORY_INI})" >&2
    return 1
  fi
  step "dns-host: ~${DNS_DOMAIN} -> ${ip} (via br-ex)"
  run_as_root resolvectl dns br-ex "${ip}"
  run_as_root resolvectl domain br-ex "~${DNS_DOMAIN}"
  echo "Teste: resolvectl query www.${DNS_DOMAIN}   (desfazer: ./larcerto.sh dns-host --down)"
}
