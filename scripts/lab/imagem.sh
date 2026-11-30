#!/usr/bin/env bash
# Imagem do Ubuntu conferida (assinatura do SHA256SUMS e hash). Ver docs/nuvem-larcerto.md, "Seguranca do lab".

IMAGEM_CHAVEIRO="${IMAGEM_CHAVEIRO:-/usr/share/keyrings/ubuntu-cloudimage-keyring.gpg}"

imagem_hash() {
  sha256sum "$1" | cut -d' ' -f1
}

imagem_sums() {
  local base="$1" cache="$2"
  if ! curl -fsSL --retry 3 -o "${cache}/SHA256SUMS" "${base}/SHA256SUMS"; then
    echo "nao consegui baixar ${base}/SHA256SUMS" >&2
    return 1
  fi
  if [[ ! -f "${IMAGEM_CHAVEIRO}" ]] || ! command -v gpgv >/dev/null 2>&1; then
    echo "sem o chaveiro do Ubuntu: conferindo so o SHA256 (falta ${IMAGEM_CHAVEIRO} ou o gpgv)" >&2
    return 0
  fi
  if ! curl -fsSL --retry 3 -o "${cache}/SHA256SUMS.gpg" "${base}/SHA256SUMS.gpg"; then
    echo "nao consegui baixar ${base}/SHA256SUMS.gpg" >&2
    return 1
  fi
  if ! gpgv --keyring "${IMAGEM_CHAVEIRO}" "${cache}/SHA256SUMS.gpg" "${cache}/SHA256SUMS" >/dev/null 2>&1; then
    echo "assinatura do SHA256SUMS nao confere com ${IMAGEM_CHAVEIRO}: imagem nao usada" >&2
    return 1
  fi
}

imagem_esperada() {
  awk -v nome="$2" '$2 == "*" nome || $2 == nome { print $1; exit }' "$1/SHA256SUMS"
}

imagem_local() {
  local url="$1" cache="${IMAGE_CACHE:-$HOME/.cache/larcerto}" nome img esperado
  nome="$(basename "${url}")"
  img="${cache}/${nome}"
  mkdir -p "${cache}"

  if [[ -s "${img}" && -s "${img}.sha256" && "$(imagem_hash "${img}")" == "$(cat "${img}.sha256")" ]]; then
    printf '%s\n' "${img}"
    return 0
  fi

  imagem_sums "${url%/*}" "${cache}" || return 1
  esperado="$(imagem_esperada "${cache}" "${nome}")"
  if [[ -z "${esperado}" ]]; then
    echo "o SHA256SUMS nao tem a linha de ${nome}" >&2
    return 1
  fi

  if [[ -s "${img}" && "$(imagem_hash "${img}")" == "${esperado}" ]]; then
    printf '%s\n' "${esperado}" >"${img}.sha256"
    printf '%s\n' "${img}"
    return 0
  fi
  if [[ -s "${img}" ]]; then
    echo "imagem do cache nao confere com o SHA256SUMS atual: baixando de novo" >&2
  fi
  rm -f "${img}" "${img}.sha256"

  if ! curl -fL --retry 3 -o "${img}.part" "${url}" >&2; then
    rm -f "${img}.part"
    echo "nao consegui baixar ${url}" >&2
    return 1
  fi
  if [[ "$(imagem_hash "${img}.part")" != "${esperado}" ]]; then
    rm -f "${img}.part"
    echo "SHA256 da imagem baixada nao confere com o SHA256SUMS: imagem apagada" >&2
    return 1
  fi
  mv "${img}.part" "${img}"
  printf '%s\n' "${esperado}" >"${img}.sha256"
  printf '%s\n' "${img}"
}
