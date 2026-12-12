#!/usr/bin/env bash
# lab.sh: infraestrutura do ad-lab no libvirt do sistema (sem sudo: basta estar no
# grupo libvirt). Por enquanto, só a fundação (etapa 0); VMs entram na etapa 1.
#
#   lab.sh rede     cria a rede isolada "ad-lab" a partir de vm/rede.xml (ADR 0004)
#   lab.sh pool     cria o pool "ad-lab" (discos e bases do lab)
#   lab.sh estado   mostra rede, pool e confere que a rede continua isolada
#   lab.sh isolamento
#                   prova o isolamento: VM Debian descartável na rede tenta sair (LAN,
#                   internet, serviço do host, até com rota forçada) e é apagada no fim.
#                   Rodar de novo depois de mexer no firewall do host ou na rede.
#
# Ajustes por variável: DEBIAN_BASE=<qcow2 da cloud image Debian 13> (padrão: a do
#                       pool do offsec-env)
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
export LIBVIRT_DEFAULT_URI=qemu:///system
REDE=ad-lab
POOL=ad-lab
POOL_DIR=/var/lib/libvirt/images/ad-lab
DEBIAN_BASE="${DEBIAN_BASE:-/var/lib/libvirt/images/offsec-env/debian-13-20261208-2686.qcow2}"

erro() { echo "erro: $*" >&2; exit 1; }
info() { echo ">> $*"; }

# A rede só é aceita sem <forward>: com ele, o libvirt roteia (route/nat) ou faz
# bridge pra LAN, e o lab vulnerável vaza.
confere_isolada() {
  local xml
  xml="$(virsh net-dumpxml "$REDE")"
  grep -q '<forward' <<<"$xml" && erro "rede $REDE tem <forward>: NÃO está isolada"
  info "rede $REDE isolada (sem <forward>), bridge $(sed -n "s/.*<bridge name='\([^']*\)'.*/\1/p" <<<"$xml")"
}

cmd_rede() {
  if virsh net-info "$REDE" &>/dev/null; then
    info "rede $REDE já existe"
  else
    perl -0pe 's/<!--.*?-->//gs' "$RAIZ/vm/rede.xml" | grep -q '<forward' \
      && erro "vm/rede.xml tem <forward>: recusado (ADR 0004)"
    virsh net-define "$RAIZ/vm/rede.xml"
    virsh net-autostart "$REDE"
  fi
  virsh net-info "$REDE" | grep -q '^Active:.*yes' || virsh net-start "$REDE"
  confere_isolada
}

cmd_pool() {
  if virsh pool-info "$POOL" &>/dev/null; then info "pool $POOL já existe"; return; fi
  virsh pool-define-as "$POOL" dir --target "$POOL_DIR"
  virsh pool-build "$POOL"
  virsh pool-start "$POOL"
  virsh pool-autostart "$POOL"
  info "pool $POOL em $POOL_DIR"
}

cmd_isolamento() {
  confere_isolada
  virsh vol-info "$DEBIAN_BASE" &>/dev/null \
    || erro "imagem Debian não encontrada: $DEBIAN_BASE (DEBIAN_BASE=<caminho do qcow2>)"
  # globais (não local): o trap EXIT roda depois que a função retorna
  vm=isoltest porta=8099 tmp=""
  [[ -z "$(ss -tlnH "sport = :$porta")" ]] || erro "porta $porta ocupada no host (ouvinte do teste)"
  virsh dominfo "$vm" &>/dev/null && erro "já existe uma VM $vm (sobra de outro teste?)"
  tmp="$(mktemp -d)"
  # set -e vale dentro do trap: cada passo com || true, senão o 1º que falha (destroy
  # de VM que já desligou) aborta a limpeza e a VM fica.
  ouvinte=""
  limpa_teste() {
    virsh destroy "$vm" &>/dev/null || true
    virsh undefine "$vm" --nvram &>/dev/null || true
    virsh vol-delete --pool "$POOL" "$vm.qcow2" &>/dev/null || true
    [[ -n "$ouvinte" ]] && { kill "$ouvinte" 2>/dev/null || true; }
    rm -rf "$tmp"
  }
  trap limpa_teste EXIT

  sed "s/__OUVINTE__/$porta/g" "$RAIZ/vm/teste/isolamento-user-data" > "$tmp/user-data"
  printf 'instance-id: %s-%s\nlocal-hostname: %s\n' "$vm" "$(date +%s)" "$vm" > "$tmp/meta-data"

  # Ouvinte em todas as interfaces do host: se a VM conectar, o input do host vaza.
  python3 -I -u -c "
import socket; s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('0.0.0.0', $porta)); s.listen(); print('PRONTO')
while True: c, a = s.accept(); print('OUVINTE: conexao de', a[0]); c.close()" > "$tmp/ouvinte" 2>&1 &
  ouvinte=$!
  local i
  for i in $(seq 10); do grep -q PRONTO "$tmp/ouvinte" && break; sleep 0.5; done
  grep -q PRONTO "$tmp/ouvinte" || { cat "$tmp/ouvinte"; erro "ouvinte não subiu na porta $porta"; }

  info "VM descartável $vm na rede $REDE (clone fino de $(basename "$DEBIAN_BASE"))"
  virsh vol-create-as "$POOL" "$vm.qcow2" 5G --format qcow2 \
    --backing-vol "$DEBIAN_BASE" --backing-vol-format qcow2 >/dev/null
  virt-install --name "$vm" --osinfo debian13 --boot uefi --vcpus 1 --memory 1024 \
    --disk vol="$POOL/$vm.qcow2",bus=virtio --network network="$REDE",model=virtio \
    --cloud-init user-data="$tmp/user-data",meta-data="$tmp/meta-data" \
    --graphics none --console pty,target_type=serial --import --noautoconsole >/dev/null

  info "esperando o teste (a VM desliga sozinha, ~1 min)"
  timeout 400 script -qfc "virsh console $vm --force" "$tmp/console" >/dev/null 2>&1 </dev/null || true
  local saida
  saida="$(tr -d '\r' < "$tmp/console" | grep -a 'ISOL: ' | sed 's/^.*ISOL: //')"
  echo "$saida"; grep -v PRONTO "$tmp/ouvinte" || true

  grep -q '^== FIM' <<<"$saida" || erro "teste não terminou (sem '== FIM')"
  grep -q 'esperou 60x' <<<"$saida" && erro "VM sem IPv4: DHCP não respondeu (firewall do host?)"
  grep -q '^ping host.*PASSA' <<<"$saida" || erro "VM não alcança o host: o teste não vale"
  if grep -v '^ping host' <<<"$saida" | grep -q 'PASSA' || grep -q 'OUVINTE: conexao' "$tmp/ouvinte"; then
    erro "VAZAMENTO: a rede $REDE NÃO está isolada"
  fi
  info "isolada: nada sai pra LAN, internet ou serviço do host"
}

cmd_estado() {
  virsh net-info "$REDE" 2>/dev/null || erro "rede $REDE não existe: $0 rede"
  confere_isolada
  virsh pool-info "$POOL" 2>/dev/null || info "pool $POOL não existe: $0 pool"
}

case "${1:-}" in
  rede)   cmd_rede ;;
  pool)   cmd_pool ;;
  estado) cmd_estado ;;
  isolamento) cmd_isolamento ;;
  *) sed -n '2,15p' "$0"; exit 1 ;;
esac
