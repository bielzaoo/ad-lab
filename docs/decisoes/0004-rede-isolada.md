# 0004 · Rede isolada do libvirt (`ad-lab`, `10.66.0.0/24`)

- **Data:** 2026-12-12 · **Status:** aceita

**Contexto:** o lab é vulnerável de propósito (contas sem pré-autenticação, SMB signing
desligado, LLMNR ligado...). Não pode alcançar a LAN de casa, a internet nem o próprio
notebook. A rede é a única barreira entre ele e o resto.

**Decisão:**

- Rede libvirt **`ad-lab`** (`vm/rede.xml`), **sem `<forward>`**: o libvirt não roteia
  nem faz NAT. `lab.sh rede` recusa o XML se aparecer um `<forward>`.
- Bridge **`virbr-adlab`**, nome fixo: é o ponto de captura (ADR 0007) e o nome que o
  firewall do host conhece.
- Endereços: host `10.66.0.1`, DC01 `10.66.0.10`, fixos em `.11–.49`, DHCP em
  `.100–.199` (VM de ataque e descartáveis).
- **DNS do libvirt desligado** (`<dns enable='no'/>`): quem responde por `lab.internal`
  é o DC (ADR 0005). O DHCP entrega `10.66.0.10` como DNS e `lab.internal` como domínio.
  Sem rota default (rede isolada).
- **Firewall do host** (nftables, `policy drop` no input e no forward, mantido nos
  dotfiles): da `virbr-adlab` entra **só DHCP** (`udp 67`). Nenhum serviço do host fica
  acessível ao lab; host → VM (Ansible/WinRM, captura) volta pelo `established`. No
  forward não há regra pra `virbr-adlab`: cai no `policy drop`, e o libvirt ainda põe
  `reject` próprio (`guest_output`/`guest_input`). Duas barreiras.
- **Prova, não suposição:** `lab.sh isolamento` sobe uma VM Debian descartável na rede e
  ela tenta sair (LAN, internet, serviço do host em duas interfaces), inclusive forçando
  rota default pelo host. Rodar depois de qualquer mudança no firewall ou na rede.

**Resultado em 2026-12-12:** DHCP ok (DNS = `10.66.0.10`); LAN, internet (ICMP e TCP) e
serviço do host bloqueados, com e sem rota forçada; só o ping ao host passa (ICMP é
aceito no input do host em geral).

**Alternativas:**
- Rede `route`/`nat` com regras próprias bloqueando a saída: uma regra errada e o lab
  vaza. Sem forward, não tem o que errar.
- Bridge sem IP no host: isolaria o host também, mas o Ansible em push (ADR 0003) e o
  acesso às VMs precisariam de um salto. O firewall de input resolve.

**Consequências:**
- O lab não baixa nada: atualização do Windows, coleções, pacotes do Linux no domínio,
  tudo entra pela imagem/ISO ou pelo host. Isso também deixa as capturas limpas.
- A VM de ataque precisa de uma interface na `ad-lab`. Se ela ficar com duas (a `default`
  pra internet + a `ad-lab`), ela vira a ponte possível: não ligar `ip_forward` nela.
  Como fazer (2ª interface ou só a `ad-lab`) fica pra quando a VM de ataque entrar no lab.
- Achado no caminho: o `systemd-networkd` (Debian) não aplica o domínio de busca do DHCP
  por padrão (`UseDomains=no`); o Windows aplica. Ajustar só se o Linux no domínio
  precisar.
