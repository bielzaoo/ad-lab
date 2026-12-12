# 0003 · Ansible em push do host, via WinRM

- **Data:** 2026-12-12 · **Status:** aceita (transporte do WinRM a decidir na etapa 1)

**Contexto:** promover o DC, criar OUs/usuários e ligar/desligar cada falha, sempre do
mesmo jeito e desfazível.

**Decisão:** `ansible-playbook` roda no host e entra nas VMs Windows por **WinRM**, com as
coleções `ansible.windows` e `microsoft.ad`, versões fixadas num `requirements.yml`. O
host alcança as VMs pela bridge da rede isolada (10.66.0.1, ADR 0004).

**Em aberto (etapa 1):** WinRM em HTTP com NTLM (simples; o tráfego não sai da rede
isolada) ou HTTPS com certificado do lab. O WinRM de provisão também aparece nas
capturas: dá pra filtrar pela porta (5985/5986) ou provisionar antes de capturar.

**Alternativa:** OpenSSH no Windows (Ansible por SSH). Possível, mas WinRM é o caminho
documentado das coleções e é o que existe num AD de verdade.

**Consequências:** o host precisa de Ansible e `pywinrm`; nenhuma ferramenta extra
fica dentro das VMs além do que o Windows já traz.
