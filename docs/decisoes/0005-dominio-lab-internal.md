# 0005 · Domínio `lab.internal` (NetBIOS `LAB`)

- **Data:** 2026-12-12 · **Status:** aceita

**Contexto:** o nome do domínio aparece em toda captura, comando e post. Não pode ser de
curso nem de empresa, e não pode colidir com nada real.

**Decisão:** domínio **`lab.internal`**, NetBIOS **`LAB`**, DC **`DC01`** em `10.66.0.10`.

**Por quê:** `.internal` é reservado pela ICANN pra uso privado (2024): nunca vai existir
na internet. `.local` colide com mDNS (o Linux no domínio e o próprio host resolveriam
pelo Avahi). Subdomínio de um domínio real vazaria consultas pra fora em host mal
configurado e amarra o lab a um nome pessoal no repo público.

**Consequências:** o DC é o DNS autoritativo de `lab.internal`; o DNS do libvirt fica
desligado na rede do lab e o DHCP aponta pro DC (ADR 0004).
