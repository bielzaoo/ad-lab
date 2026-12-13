# 0011 · DC01: IP por reserva, promoção por Ansible, snapshot interno "limpo"

- **Data:** 2026-12-13 · **Status:** aceita

**Contexto:** a etapa 2 sobe o `DC01` (`lab.internal`, `10.66.0.10`, ADR 0005) a partir
da base selada (ADR 0009), sem passo manual, e precisa de um ponto "limpo" pra onde
voltar depois de cada técnica (ADR 0006).

**Decisão:**
- **IP:** a VM nasce com o MAC fixo `52:54:00:66:00:10`, e a rede (`vm/rede.xml`) tem uma
  reserva DHCP desse MAC pro `.10`. O clone já sobe no IP do DC, e o Ansible entra
  direto, sem descobrir IP. O playbook então troca o DHCP por IP **estático** no mesmo
  endereço (`netsh`, de uma vez, sem derrubar o WinRM), porque DC com IP dinâmico é
  configuração errada.
- **Promoção:** `ansible/dc.yml` (idempotente): nome `DC01`, papel AD DS,
  `microsoft.ad.domain` cria a floresta `lab.internal` / `LAB` com DNS integrado,
  cliente DNS aponta pro próprio DC, zona reversa `10.66.0.0/24` (pra ter PTR nas
  capturas), OUs, grupos e 5 usuários genéricos. Nada de falha: o domínio sobe limpo.
- **Nomes do AD em inglês** (`OU=Corp`, `Users`, `Groups`, ...): é o que aparece nas
  capturas e nos prints dos posts, que são em inglês. O código e os comentários
  continuam em português.
- **Conta do Ansible:** o `provisao` continua. Ao criar a floresta, as contas locais do
  servidor viram contas do domínio: `provisao` vira `LAB\provisao`, ainda em
  `BUILTIN\Administrators` (admin do domínio na prática), com a mesma senha. O WinRM
  continua em NTLM (ADR 0008). O `Administrator` também vira o do domínio, com a senha de
  provisão.
- **Usuário sempre qualificado: `LAB\provisao`.** No DC promovido, o NTLM recusa o nome
  sem domínio (`provisao`), mas aceita `LAB\provisao`, o UPN e até `Administrator` sem
  domínio. Num Windows ainda fora do domínio, `LAB` é desconhecido e o NTLM cai no SAM
  local, então o mesmo usuário serve antes e depois da promoção. Os dois casos foram
  testados.
- **Senhas:** o DSRM e os usuários nascem no 1º uso pelo lookup `password` do Ansible,
  um arquivo por senha em `secrets/dominio/` e `secrets/usuarios/` (fora do git), 24
  caracteres. O playbook confere a complexidade do Windows antes de usar.
- **Snapshot `limpo`:** **interno, com a VM desligada** (`virsh snapshot-create-as`),
  testado com UEFI no libvirt 12.10. `lab.sh volta` reverte e liga.

**Alternativas:**
- *IP estático direto, sem reserva:* o Ansible teria de achar o IP do DHCP pelo lease e
  depois reconectar no `.10`, no meio do playbook.
- *Conta dedicada do domínio pro Ansible:* outra senha e outra conta privilegiada só pra
  isso. O `provisao` já existe e já é o usuário do ADR 0008.
- *Snapshot externo ou cópia do qcow2:* mais peças (overlay, NVRAM separada) sem ganho
  com a VM desligada.

**Consequências:**
- O `provisao` é um admin do domínio que não faz parte de cenário nenhum. Aparece em
  enumeração (BloodHound, `net group`) e no tráfego da 5985. Os posts dizem que é a conta
  de provisão do lab.
- `lab.sh volta` reverte o DC inteiro. Quando houver membro (etapa 5), a senha da conta
  de máquina pode divergir depois de um revert só do DC: reverter os dois juntos.
- A troca DHCP → estático derruba a conexão WinRM em curso. O playbook dispara a troca
  em segundo plano (`async`, `poll: 0`) e reconecta depois.
- O cliente DNS do DC leva `::1` além de `10.66.0.10` e `127.0.0.1`: a promoção o põe no
  IPv6, e sem ele a tarefa mudaria a cada rodada.
- A reserva está na `vm/rede.xml`. Para uma rede criada antes dela, o `lab.sh dc` a
  aplica com `net-update`.
