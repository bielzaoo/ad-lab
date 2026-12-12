# 0001 · Repo próprio, separado do offsec-env

- **Data:** 2026-12-12 · **Status:** aceita

**Contexto:** um AD pequeno, montado por código, pra reproduzir técnicas de AD e redes
Windows e escrever sobre elas no blog. O atacante é a VM do `offsec-env`; este repo é o
alvo. Lab de curso não pode ser publicado, então o lab precisa ser próprio.

**Decisão:** código num repo próprio, `ad-lab`. O plano e as decisões de alto nível
ficam nas notas (fora daqui); este repo se explica sozinho pelos ADRs. Mesmas convenções
do `offsec-env`: KVM/libvirt local, script antes de módulo, Ansible em push do host,
nomes em português, "faz na mão; na 3ª repetição, codifica".

**Alternativa:** pasta dentro do `offsec-env`. Descartada: ciclo de vida diferente (o lab
é destruído e refeito o tempo todo; a VM de ataque vive um engajamento).

**Consequências:**
- O repo vai ser **público** junto com o 1º post ("Montando o lab"), depois de uma
  revisão. Desde o 1º commit: autor com e-mail noreply do GitHub, nada de lab de curso,
  nada pessoal, nenhuma senha real (as do lab são de lab, e mesmo assim por variável).
- Os dois repos se encontram só na rede `ad-lab` (ADR 0004).
