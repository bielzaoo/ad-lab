# 0007 · Captura no host, na bridge do lab

- **Data:** 2026-12-12 · **Status:** aceita (script na etapa 3)

**Contexto:** os posts mostram o tráfego de verdade (Kerberos, NTLM, SMB, DRSUAPI).
Capturar dentro de uma VM mexe no que está sendo observado e perde o tráfego entre as
outras.

**Decisão:** tcpdump/Wireshark no **host**, na bridge `virbr-adlab` da rede isolada
(ADR 0004): toda conversa entre as VMs passa por ela. Decifrar fica fora da VM também:
keytab da conta (Kerberos) e senha (NTLM/SMB3), que são de lab.

**Consequências:**
- O host precisa de tcpdump/Wireshark com permissão de captura (`dumpcap` com
  capability ou grupo `wireshark`), a configurar na etapa 3.
- Onde os pcaps ficam (aqui ou junto do post) está em aberto; até lá, `*.pcap*` está no
  `.gitignore`.
