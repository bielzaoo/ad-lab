# 0006 · O domínio sobe limpo; a falha entra por técnica

- **Data:** 2026-12-12 · **Status:** aceita

**Contexto:** cada post explica *por que* a técnica funciona: a configuração errada → o
ataque → o que passa na rede → como o defensor vê → como corrigir.

**Decisão:** o provisionamento base cria um domínio **sem falha nenhuma** (snapshot
`limpo`). Cada técnica é uma role/tag que **liga** a configuração errada e sabe
**desligá-la** (ex.: conta sem pré-autenticação; conta de serviço com SPN e senha fraca;
SMB signing desligado no membro; direitos de replicação por ACL).

**Alternativa:** gerador de AD vulnerável (BadBlood, GOAD). Descartado: espalha falhas
que não são o assunto do post e esconde a causa.

**Consequências:**
- A role da técnica é a própria explicação do "por que funciona" (o diff entre limpo e
  vulnerável), e o desligar é a seção "como corrigir".
- Uma técnica por vez sobre o `limpo`; combinar falhas só quando o post for a cadeia.
- Ensinar o conceito, não entregar a arma: roles configuram o alvo, não automatizam o
  ataque.
