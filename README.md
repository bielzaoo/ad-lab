# ad-lab

Um Active Directory pequeno, montado inteiro por código, pra reproduzir técnicas de AD e
de redes Windows e ver o que passa na rede: a configuração errada → o ataque → o tráfego
→ como o defensor vê → como corrigir.

**Princípios:**
- O domínio sobe **limpo**; cada falha entra por técnica e sabe se desfazer (ADR 0006).
- O lab é vulnerável de propósito, então vive numa **rede isolada**: nada sai pra LAN,
  internet ou serviço do host, e isso é testado (ADR 0004).
- As VMs são descartáveis; a verdade está aqui. Nada se configura na mão.

## Estrutura

| Caminho | O que é |
|---|---|
| `vm/lab.sh` | Infra no libvirt: `rede`, `pool`, `estado`, `isolamento`, `base`, `testa-base` |
| `vm/rede.xml` | Rede isolada `ad-lab` (bridge `virbr-adlab`, `10.66.0.0/24`) |
| `vm/imagem.env` | ISOs fixadas (Windows e virtio-win: nome + SHA-256) |
| `vm/windows/` | Base Windows: `autounattend.xml`, `provisao.ps1`, `sysprep-unattend.xml`, `SetupComplete.cmd` (ADR 0009) |
| `secrets/` | Fora do git: `provisao.env` (senha do usuário `provisao`, gerada no 1º `base`) |
| `vm/teste/` | Teste de isolamento (cloud-init da VM descartável) |
| `docs/decisoes/` | ADRs: uma decisão por arquivo |

## Rede

| Endereço | Quem |
|---|---|
| `10.66.0.1` | host (bridge `virbr-adlab`, ponto de captura) |
| `10.66.0.10` | `DC01`, DC e DNS de `lab.internal` (NetBIOS `LAB`) |
| `10.66.0.11`–`.49` | membros e Linux no domínio, IP fixo |
| `10.66.0.100`–`.199` | DHCP: VM de ataque e descartáveis |

## Requisitos do host

- KVM/libvirt do sistema, usuário no grupo `libvirt` (sem sudo no dia a dia).
- **Firewall do host:** com `policy drop` no input, a `virbr-adlab` precisa de
  `iifname "virbr-adlab" udp dport 67 accept` (só DHCP), senão as VMs ficam sem IP.
  Nada mais. Sem forward pra ela.
- `lab.sh isolamento` usa a cloud image do Debian 13 (padrão: a do pool do
  `offsec-env`; outra com `DEBIAN_BASE=`).
- ISO de avaliação do Windows Server 2022 en-US (Evaluation Center) e ISO do virtio-win
  0.1.302 no pool `ISOs` do libvirt (`~/Documents/ISOs`). O `lab.sh base` confere as
  duas contra `vm/imagem.env`. As ISOs são anexadas **sem relabel** (o libvirt trocava
  o dono pra `libvirt-qemu` e não devolvia); o QEMU lê por ACL, que o `lab.sh` põe
  sozinho (`setfacl -m u:libvirt-qemu:r`). A pasta precisa de `x` pro `libvirt-qemu`.
- `xorriso` (CD de config), `virt-install`, `curl`. `virt-viewer` pra olhar o console.

## Uso

```bash
./vm/lab.sh rede          # cria a rede isolada (uma vez; autostart)
./vm/lab.sh pool          # cria o pool ad-lab (uma vez)
./vm/lab.sh isolamento    # prova o isolamento (~1 min); repetir depois de mexer no firewall
./vm/lab.sh estado
./vm/lab.sh base          # base Windows selada (~20-40 min, sem tela); MANTER=1 pra depurar
./vm/lab.sh testa-base    # clone fino: DHCP, agente QEMU, WinRM (~5 min)
```

## Estado

- Etapa 0 (fundação): concluída em 2026-12-12. Repo, ADRs 0001–0007, rede isolada
  testada, pool, ISO fixada.
- Etapa 1 (imagem Windows): concluída em 2026-12-13. Base `win2022-core-20261213.qcow2`
  feita só por script (~40 min) e aprovada pelo `testa-base` (DHCP, WinRM, agente QEMU).
  ADRs 0008 (WinRM HTTP/NTLM) e 0009 (base selada).
- Próximo: etapa 2 (DC): `pywinrm` no host (AUR × venv fixado), Ansible com
  `microsoft.ad`, promover `DC01` em `lab.internal`, snapshot `limpo`.
