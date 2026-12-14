#!/usr/bin/env bash
# lab.sh: infraestrutura do ad-lab no libvirt do sistema (sem sudo: basta estar no
# grupo libvirt).
#
#   lab.sh rede     cria a rede isolada "ad-lab" a partir de vm/rede.xml (ADR 0004)
#   lab.sh pool     cria o pool "ad-lab" (discos e bases do lab)
#   lab.sh estado   mostra rede, pool, bases e confere que a rede continua isolada
#   lab.sh isolamento
#                   prova o isolamento: VM Debian descartável na rede tenta sair (LAN,
#                   internet, serviço do host, até com rota forçada) e é apagada no fim.
#                   Rodar de novo depois de mexer no firewall do host ou na rede.
#   lab.sh base     instala o Windows Server 2022 Core sem tela (autounattend), prepara
#                   WinRM e sela com sysprep -> win2022-core-AAAAMMDD.qcow2 no pool
#                   (ADR 0009; ~20-40 min). A senha de provisão nasce em secrets/.
#   lab.sh testa-base
#                   clone fino da base mais nova: 1º boot sem tela, DHCP, agente QEMU e
#                   WinRM respondendo na 5985. Apagado no fim.
#   lab.sh deps     venv do Ansible: ansible-core + pywinrm do lock com hashes e coleções
#                   fixadas (ADR 0010). `deps --atualiza` regera o lock.
#   lab.sh dc       DC01 em lab.internal (10.66.0.10): clone fino da base, playbook
#                   ansible/dc.yml (idempotente) e snapshot "limpo" (ADR 0011; ~20 min)
#   lab.sh volta    DC01 de volta ao snapshot limpo (desfaz técnica) e ligado
#   lab.sh apaga-dc apaga a VM, o disco e os snapshots do DC01
#
# Ajustes por variável: DEBIAN_BASE=<qcow2 da cloud image Debian 13, num pool do
#                       libvirt> (padrão: a da minha VM de ataque, outro repo); MANTER=1 não apaga a VM de build/teste
#                       (pra olhar no virt-viewer); TEMPO_BASE=<s> (padrão 5400)
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
export LIBVIRT_DEFAULT_URI=qemu:///system
REDE=ad-lab
POOL=ad-lab
POOL_DIR=/var/lib/libvirt/images/ad-lab
ISO_POOL=ISOs
BASE_PREFIXO=win2022-core
SEGREDO="$RAIZ/secrets/provisao.env"
DEBIAN_BASE="${DEBIAN_BASE:-/var/lib/libvirt/images/offsec-env/debian-13-20261208-2686.qcow2}"
# shellcheck source=imagem.env
source "$RAIZ/vm/imagem.env"
# UEFI sem Secure Boot (a ISO do Server 2022 não precisa e o lab não ganha nada com ele).
# As ISOs são do usuário (pool ISOs, na home): sem relabel, o libvirt não troca o dono
# pra libvirt-qemu (e às vezes não devolve). O QEMU lê por ACL (README, requisitos).
SEM_RELABEL="seclabel0.model=dac,seclabel0.relabel=no"
# Canal virtio-serial do agente QEMU (o virt-install não põe sozinho pro Windows).
CANAL_AGENTE="--channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0"
BOOT_WIN="firmware=efi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=no,firmware.feature1.name=enrolled-keys,firmware.feature1.enabled=no"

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
    || erro "imagem Debian não encontrada: $DEBIAN_BASE. Baixe a cloud image do Debian 13 (https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2) pra um pool do libvirt e rode com DEBIAN_BASE=<caminho do qcow2>"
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

# Caminho da ISO no pool ISOs, conferida contra o SHA-256 fixado em vm/imagem.env.
iso_conferida() {
  local nome="$1" sha="$2" caminho
  caminho="$(virsh vol-path --pool "$ISO_POOL" "$nome" 2>/dev/null)" \
    || erro "ISO $nome não está no pool $ISO_POOL (~/Documents/ISOs; depois virsh pool-refresh $ISO_POOL)"
  [[ -r "$caminho" ]] || erro "sem leitura em $caminho (dono trocado pelo libvirt?): sudo chown $USER: $caminho"
  getfacl -cp "$caminho" 2>/dev/null | grep -q '^user:libvirt-qemu:r' \
    || { setfacl -m u:libvirt-qemu:r "$caminho" && info "ACL de leitura pro libvirt-qemu em $nome"; }
  info "conferindo SHA-256 de $nome"
  sha256sum -c --quiet <<<"$sha  $caminho" || erro "SHA-256 de $nome não bate com vm/imagem.env"
}

# Senha de provisão (usuário `provisao` e Administrator da base): gerada uma vez, fica em
# secrets/ (fora do git). Complexidade do Windows: maiúscula, minúscula e dígito.
senha_provisao() {
  if [[ ! -f "$SEGREDO" ]]; then
    (umask 077; mkdir -p "$(dirname "$SEGREDO")"
     python3 -I -c '
import secrets, string
a = string.ascii_letters + string.digits
while True:
    s = "".join(secrets.choice(a) for _ in range(24))
    if any(c.isupper() for c in s) and any(c.islower() for c in s) and any(c.isdigit() for c in s):
        break
print("PROVISAO_USUARIO=provisao\nPROVISAO_SENHA=" + s)' > "$SEGREDO")
    info "senha de provisão gerada em ${SEGREDO#"$RAIZ"/}"
  fi
  # shellcheck source=/dev/null
  source "$SEGREDO"
  [[ "${PROVISAO_SENHA:-}" =~ ^[A-Za-z0-9]{16,}$ ]] || erro "PROVISAO_SENHA inválida em $SEGREDO"
}

ultima_base() {
  virsh vol-list --pool "$POOL" | awk '{print $1}' \
    | { grep -E "^$BASE_PREFIXO-[0-9]{8}\.qcow2$" || true; } | sort | tail -1
}

espera_desligar() {
  local vm="$1" limite="$2" t=0
  while [[ "$(virsh domstate "$vm" 2>/dev/null)" != "shut off" ]]; do
    (( t >= limite )) && return 1
    sleep 30; t=$((t + 30))
    if (( t % 300 == 0 )); then info "esperando $vm desligar ($((t / 60)) min)"; fi
  done
  return 0  # sem isto a função herda o status da última linha do laço
}

cmd_base() {
  confere_isolada
  virsh pool-info "$POOL" &>/dev/null || erro "pool $POOL não existe: $0 pool"
  iso_conferida "$WIN_ISO_NOME" "$WIN_ISO_SHA256"
  iso_conferida "$VIRTIO_ISO_NOME" "$VIRTIO_ISO_SHA256"
  senha_provisao

  # globais (não local): o trap EXIT roda depois que a função retorna
  base="$BASE_PREFIXO-$(date +%Y%m%d).qcow2" vm=adlab-base-build cfg=adlab-base-cfg.iso
  tmp="" selada=""
  virsh vol-info --pool "$POOL" "$base" &>/dev/null \
    && erro "$base já existe (refazer: virsh vol-delete --pool $POOL $base)"
  virsh dominfo "$vm" &>/dev/null && erro "já existe uma VM $vm (sobra de outro build?)"
  tmp="$(mktemp -d)"
  limpa_base() {
    if [[ -n "${MANTER:-}" && -z "$selada" ]]; then
      info "MANTER=1: VM $vm e CD $cfg (com a senha!) ficaram; apagar depois:"
      info "  virsh destroy $vm; virsh undefine $vm --nvram; virsh vol-delete --pool $POOL $cfg; virsh vol-delete --pool $POOL $base"
      rm -rf "$tmp"; return
    fi
    virsh destroy "$vm" &>/dev/null || true
    virsh undefine "$vm" --nvram &>/dev/null || true
    virsh vol-delete --pool "$POOL" "$cfg" &>/dev/null || true
    [[ -n "$selada" ]] || virsh vol-delete --pool "$POOL" "$base" &>/dev/null || true
    rm -rf "$tmp"
  }
  trap limpa_base EXIT

  # CD de config: respostas com a senha, script de provisão (UTF-8 com BOM, senão o
  # PowerShell 5.1 lê como ANSI) e SetupComplete.cmd (CRLF).
  local w="$RAIZ/vm/windows" cd="$tmp/cd"
  mkdir "$cd"
  sed "s/__SENHA__/$PROVISAO_SENHA/g" "$w/autounattend.xml" > "$cd/autounattend.xml"
  sed "s/__SENHA__/$PROVISAO_SENHA/g" "$w/sysprep-unattend.xml" > "$cd/sysprep-unattend.xml"
  { printf '\xEF\xBB\xBF'; sed 's/\r$//; s/$/\r/' "$w/provisao.ps1"; } > "$cd/provisao.ps1"
  sed 's/\r$//; s/$/\r/' "$w/SetupComplete.cmd" > "$cd/SetupComplete.cmd"
  xorriso -as mkisofs -quiet -J -r -V ADLAB_CFG -o "$tmp/cfg.iso" "$cd"
  virsh vol-create-as "$POOL" "$cfg" "$(stat -c %s "$tmp/cfg.iso")" --format raw >/dev/null
  virsh vol-upload --pool "$POOL" "$cfg" "$tmp/cfg.iso"

  info "VM de build $vm (2 vCPU, 4 GB) -> $base"
  virsh vol-create-as "$POOL" "$base" 40G --format qcow2 >/dev/null
  # Disco primeiro na ordem de boot: vazio, o UEFI cai no CD do Windows; depois da
  # instalação, os reboots vão direto pro disco, sem o "Press any key".
  virt-install --name "$vm" --osinfo win2k22 --machine q35 --boot "$BOOT_WIN" \
    --vcpus 2 --memory 4096 \
    --disk vol="$POOL/$base",bus=virtio,boot.order=1 \
    --disk vol="$ISO_POOL/$WIN_ISO_NOME",device=cdrom,bus=sata,$SEM_RELABEL,boot.order=2 \
    --disk vol="$ISO_POOL/$VIRTIO_ISO_NOME",device=cdrom,bus=sata,$SEM_RELABEL \
    --disk vol="$POOL/$cfg",device=cdrom,bus=sata \
    --network network="$REDE",model=virtio --graphics spice $CANAL_AGENTE \
    --import --noautoconsole >/dev/null

  # O boot do CD no UEFI pede "Press any key": aperta espaço por um tempo.
  local i
  for i in $(seq 40); do virsh send-key "$vm" KEY_SPACE &>/dev/null || true; sleep 1; done

  info "instalando sem tela; acompanhar: virt-viewer -c qemu:///system $vm"
  espera_desligar "$vm" "${TEMPO_BASE:-5400}" || erro \
    "$vm não desligou em ${TEMPO_BASE:-5400}s. Refazer com MANTER=1 e ver o console (log em C:\\Windows\\Temp\\provisao.log)"
  selada=1
  info "base selada: $base ($(virsh vol-path --pool "$POOL" "$base"))"
  info "próximo: $0 testa-base"
}

cmd_testa_base() {
  confere_isolada
  base="$(ultima_base)"
  [[ -n "$base" ]] || erro "nenhuma base no pool $POOL: $0 base"
  vm=adlab-testebase disco=adlab-testebase.qcow2
  virsh dominfo "$vm" &>/dev/null && erro "já existe uma VM $vm (sobra de outro teste?)"
  limpa_testebase() {
    if [[ -n "${MANTER:-}" ]]; then
      info "MANTER=1: $vm ficou. Apagar: virsh destroy $vm; virsh undefine $vm --nvram; virsh vol-delete --pool $POOL $disco"
      return
    fi
    virsh destroy "$vm" &>/dev/null || true
    virsh undefine "$vm" --nvram &>/dev/null || true
    virsh vol-delete --pool "$POOL" "$disco" &>/dev/null || true
  }
  trap limpa_testebase EXIT

  info "clone fino de $base"
  virsh vol-create-as "$POOL" "$disco" 40G --format qcow2 \
    --backing-vol "$(virsh vol-path --pool "$POOL" "$base")" --backing-vol-format qcow2 >/dev/null
  virt-install --name "$vm" --osinfo win2k22 --machine q35 --boot "$BOOT_WIN" \
    --vcpus 2 --memory 2048 --disk vol="$POOL/$disco",bus=virtio \
    --network network="$REDE",model=virtio --graphics spice $CANAL_AGENTE \
    --import --noautoconsole >/dev/null

  local mac ip="" t=0
  mac="$(virsh domiflist "$vm" | awk -v r="$REDE" '$3 == r {print $5}')"
  info "1º boot do clone (specialize + OOBE, alguns minutos); esperando DHCP de $mac"
  until [[ -n "$ip" ]]; do
    (( t >= 900 )) && erro "clone sem IP em 15 min"
    sleep 10; t=$((t + 10))
    ip="$(virsh net-dhcp-leases "$REDE" --mac "$mac" | awk '/ipv4/ {sub(/\/.*/, "", $5); print $5}' | tail -1)"
  done
  info "IP $ip; esperando WinRM na 5985"
  until timeout 2 bash -c "</dev/tcp/$ip/5985" 2>/dev/null; do
    (( t >= 1500 )) && erro "WinRM não abriu em $ip:5985"
    sleep 10; t=$((t + 10))
  done

  # Identify sem autenticação: prova listener e firewall. Login (NTLM) é com o Ansible,
  # na etapa 2.
  local resp
  resp="$(curl -sS --max-time 10 -H 'WSMANIDENTIFY: unauthenticated' \
    -H 'Content-Type: application/soap+xml;charset=UTF-8' --data-binary @- \
    "http://$ip:5985/wsman" <<'XML'
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsmid="http://schemas.dmtf.org/wbem/wsman/identity/1/wsmanidentity.xsd"><s:Header/><s:Body><wsmid:Identify/></s:Body></s:Envelope>
XML
  )" || erro "WinRM não respondeu ao Identify"
  grep -q 'ProductVendor>Microsoft' <<<"$resp" || erro "resposta inesperada do WinRM: $resp"
  info "WinRM ok: $(grep -o 'ProductVersion>[^<]*' <<<"$resp" | head -1 | cut -d'>' -f2)"

  t=0
  until virsh qemu-agent-command "$vm" '{"execute":"guest-ping"}' &>/dev/null; do
    (( t >= 120 )) && erro "agente QEMU não respondeu"
    sleep 10; t=$((t + 10))
  done
  info "agente QEMU ok: $(virsh qemu-agent-command "$vm" '{"execute":"guest-get-host-name"}' | grep -o '"host-name":"[^"]*"')"
  info "base $base aprovada"
}

# Ambiente do controlador Ansible (ADR 0010): venv com ansible-core e pywinrm do lock com
# hashes, coleções fixadas em .venv/collections. Nada do pacman nem do AUR entra.
VENV="$RAIZ/.venv"
export ANSIBLE_CONFIG="$RAIZ/ansible/ansible.cfg"
# Aviso do cryptography sobre DSA no agente SSH do ansible-core: nada a ver com WinRM.
export PYTHONWARNINGS="ignore:DSA is deprecated"
cmd_deps() {
  local a="$RAIZ/ansible"
  if [[ "${1:-}" == --atualiza ]]; then
    # Regera o lock a partir do requirements.in, com um pip-tools descartável.
    local t; t="$(mktemp -d)"
    python3 -m venv "$t/venv" && "$t/venv/bin/pip" install -q pip-tools
    "$t/venv/bin/pip-compile" -q --generate-hashes --allow-unsafe --strip-extras --no-header \
      -o "$a/requirements.txt" "$a/requirements.in"
    rm -rf "$t"
    info "lock regerado: conferir o diff de ansible/requirements.txt antes do commit"
  fi
  # Venv de outra versão do Python (o Arch atualizou o python3)? Refaz do zero.
  if [[ -x "$VENV/bin/python" ]] && \
     [[ "$("$VENV/bin/python" -VV 2>/dev/null)" != "$(python3 -VV)" ]]; then
    info "python3 do sistema mudou: recriando o venv"; rm -rf "$VENV"
  fi
  [[ -x "$VENV/bin/python" ]] || python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --disable-pip-version-check --require-hashes --no-deps \
    -r "$a/requirements.txt"
  "$VENV/bin/ansible-galaxy" collection install -r "$a/requirements.yml" \
    -p "$VENV/collections" >/dev/null
  info "$("$VENV/bin/ansible" --version | head -1), pywinrm $("$VENV/bin/python" -c \
    'import importlib.metadata as m; print(m.version("pywinrm"))')"
  # Só as do venv podem aparecer (collections_path do ansible.cfg).
  "$VENV/bin/ansible-galaxy" collection list 2>/dev/null | grep -E '^(# |[a-z]+\.[a-z])'
}

# ansible-playbook do venv, de dentro de ansible/ (pega o ansible.cfg de lá).
playbook() {
  [[ -x "$VENV/bin/ansible-playbook" ]] || erro "venv do Ansible ausente: $0 deps"
  (cd "$RAIZ/ansible" && "$VENV/bin/ansible-playbook" "$@")
}

# DC01 (etapa 2): MAC fixo + reserva DHCP, então o clone já nasce no IP dele e o Ansible
# entra direto; o playbook torna o IP estático (ADR 0011).
DC_VM=adlab-dc01
DC_DISCO=adlab-dc01.qcow2
DC_MAC=52:54:00:66:00:10
DC_IP=10.66.0.10

# Reserva DHCP na rede (viva e persistente). A vm/rede.xml já traz as do lab; isto só
# cobre a rede criada antes da reserva existir.
garante_reserva() {
  local mac="$1" ip="$2" nome="$3"
  virsh net-dumpxml "$REDE" | grep -q "mac='$mac'" && return 0
  virsh net-update "$REDE" add-last ip-dhcp-host \
    "<host mac='$mac' name='$nome' ip='$ip'/>" --live --config >/dev/null
  info "reserva DHCP $mac -> $ip ($nome)"
}

espera_winrm() {
  local ip="$1" limite="$2" t=0
  until timeout 2 bash -c "</dev/tcp/$ip/5985" 2>/dev/null; do
    (( t >= limite )) && erro "WinRM não abriu em $ip:5985 em $((limite / 60)) min"
    sleep 10; t=$((t + 10))
  done
}

cmd_dc() {
  confere_isolada
  garante_reserva "$DC_MAC" "$DC_IP" dc01
  if ! virsh dominfo "$DC_VM" &>/dev/null; then
    local base
    base="$(ultima_base)"
    [[ -n "$base" ]] || erro "nenhuma base no pool $POOL: $0 base"
    virsh vol-info --pool "$POOL" "$DC_DISCO" &>/dev/null \
      && erro "disco $DC_DISCO sobrou sem VM: virsh vol-delete --pool $POOL $DC_DISCO"
    info "$DC_VM: clone fino de $base (2 vCPU, 2 GB, $DC_MAC -> $DC_IP)"
    virsh vol-create-as "$POOL" "$DC_DISCO" 40G --format qcow2 \
      --backing-vol "$(virsh vol-path --pool "$POOL" "$base")" --backing-vol-format qcow2 >/dev/null
    virt-install --name "$DC_VM" --osinfo win2k22 --machine q35 --boot "$BOOT_WIN" \
      --vcpus 2 --memory 2048 --disk vol="$POOL/$DC_DISCO",bus=virtio \
      --network network="$REDE",model=virtio,mac="$DC_MAC" --graphics spice $CANAL_AGENTE \
      --import --noautoconsole >/dev/null
    info "1º boot do clone (specialize + OOBE, alguns minutos)"
  elif [[ "$(virsh domstate "$DC_VM")" != running ]]; then
    virsh start "$DC_VM" >/dev/null
  fi
  info "esperando WinRM em $DC_IP"
  espera_winrm "$DC_IP" 1500

  playbook dc.yml

  if virsh snapshot-info "$DC_VM" limpo &>/dev/null; then
    info "snapshot limpo já existe (voltar: $0 volta)"
    return
  fi
  # Snapshot interno com a VM desligada: consistente (sem memória) e funciona com UEFI.
  info "desligando $DC_VM pro snapshot limpo"
  virsh shutdown "$DC_VM" >/dev/null
  espera_desligar "$DC_VM" 600 || erro "$DC_VM não desligou em 10 min"
  virsh snapshot-create-as "$DC_VM" limpo \
    --description "DC01 em lab.internal, limpo (etapa 2): $(date -I), base $(ultima_base)" >/dev/null
  virsh start "$DC_VM" >/dev/null
  info "snapshot limpo criado; $DC_VM ligado de novo"
}

# Volta o DC pro snapshot limpo (desfaz qualquer técnica, ADR 0006) e liga.
cmd_volta() {
  virsh snapshot-info "$DC_VM" limpo &>/dev/null || erro "$DC_VM sem snapshot limpo: $0 dc"
  virsh snapshot-revert "$DC_VM" limpo --running --force >/dev/null
  info "$DC_VM no snapshot limpo; esperando WinRM"
  espera_winrm "$DC_IP" 600
  info "pronto"
}

cmd_apaga_dc() {
  virsh destroy "$DC_VM" &>/dev/null || true
  virsh undefine "$DC_VM" --nvram --snapshots-metadata &>/dev/null || true
  virsh vol-delete --pool "$POOL" "$DC_DISCO" &>/dev/null || true
  info "$DC_VM apagado (as senhas em secrets/ ficam: o próximo dc reusa)"
}

cmd_estado() {
  virsh net-info "$REDE" 2>/dev/null || erro "rede $REDE não existe: $0 rede"
  confere_isolada
  virsh pool-info "$POOL" 2>/dev/null || info "pool $POOL não existe: $0 pool"
  info "base mais nova: $(ultima_base || true)"
}

# base e testa-base são longos: impede que suspender (ou fechar a tampa) congele a VM no
# meio (mesmo padrão do `selar` do offsec-env).
inibe_suspensao() {
  if [[ -z "${ADLAB_INIBIDO:-}" ]] && command -v systemd-inhibit >/dev/null; then
    ADLAB_INIBIDO=1 exec systemd-inhibit --what=sleep:idle:handle-lid-switch \
      --who=ad-lab --why="lab.sh $1" "$0" "$@"
  fi
}

case "${1:-}" in
  rede)   cmd_rede ;;
  pool)   cmd_pool ;;
  estado) cmd_estado ;;
  isolamento) cmd_isolamento ;;
  base)   inibe_suspensao "$@"; cmd_base ;;
  testa-base) inibe_suspensao "$@"; cmd_testa_base ;;
  deps)   cmd_deps "${2:-}" ;;
  dc)     inibe_suspensao "$@"; cmd_dc ;;
  volta)  cmd_volta ;;
  apaga-dc) cmd_apaga_dc ;;
  *) sed -n '2,32p' "$0"; exit 1 ;;
esac
