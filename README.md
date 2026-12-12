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
| `vm/lab.sh` | Infra no libvirt: `rede`, `pool`, `estado`, `isolamento` |
| `vm/rede.xml` | Rede isolada `ad-lab` (bridge `virbr-adlab`, `10.66.0.0/24`) |
| `vm/imagem.env` | ISO do Windows fixada (nome + SHA-256) |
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
- ISO de avaliação do Windows Server 2022 en-US (Evaluation Center); confere com
  `sha256sum` contra `vm/imagem.env`.

## Uso

```bash
./vm/lab.sh rede          # cria a rede isolada (uma vez; autostart)
./vm/lab.sh pool          # cria o pool ad-lab (uma vez)
./vm/lab.sh isolamento    # prova o isolamento (~1 min); repetir depois de mexer no firewall
./vm/lab.sh estado
```

## Estado

- Etapa 0 (fundação): concluída em 2026-12-12. Repo, ADRs 0001–0007, rede isolada
  testada, pool, ISO fixada.
- Próximo: etapa 1 (imagem Windows): virtio-win, `autounattend.xml` (Standard Core, WinRM,
  usuário de provisão), `virt-install`, sysprep → base selada.
