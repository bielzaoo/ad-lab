# 0002 · Windows Server 2022 Core, avaliação de 180 dias

- **Data:** 2026-12-12 · **Status:** aceita

**Contexto:** host com 16 GB de RAM e 16 threads; o lab liga só o que o post pede.
Precisa ser reproduzível por quem lê o blog, sem licença paga.

**Decisão:** DC e membros em **Windows Server 2022 Standard Core**, ISO de avaliação
(180 dias) **en-US, 64 bits**, fixada por SHA-256 em `vm/imagem.env`. Sem GUI: 2 vCPU e
2 GB por VM. A ISO não entra no repo (vem do Evaluation Center, que pede cadastro).

**Alternativas:**
- Desktop Experience: ~2x RAM e disco, e nada que os posts precisem. Administração é por
  PowerShell/WinRM, que é o que vale mostrar.
- Server 2025: mais novo, mas muda padrões (ex.: assinatura SMB e LDAP mais rígidas) que
  deixariam várias técnicas "clássicas" fora do padrão. Reavaliar como post à parte.
- GOAD: pesado demais (5 VMs) e já vem vulnerável; aqui a falha entra por técnica
  (ADR 0006).

**Consequências:**
- A avaliação expira; o lab é refeito do zero com frequência, então não incomoda.
- en-US de propósito: mensagens, nomes de grupos (`Domain Admins`) e eventos batem com a
  documentação e com o que o leitor encontra.
