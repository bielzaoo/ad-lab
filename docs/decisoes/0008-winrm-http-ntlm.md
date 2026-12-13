# 0008 · WinRM em HTTP com NTLM, só da rede do lab

- **Data:** 2026-12-13 · **Status:** aceita (fecha o "em aberto" do ADR 0003)

**Contexto:** o Ansible entra nas VMs Windows por WinRM (ADR 0003). Faltava o transporte:
HTTP (5985) ou HTTPS (5986).

**Decisão:** **HTTP na 5985 com NTLM**. O NTLM cifra a mensagem do WinRM, então
`AllowUnencrypted` e `Basic` ficam **desligados**. A regra de firewall do WinRM só aceita
`10.66.0.0/24` (a rede isolada, ADR 0004). Quem entra é o usuário local `provisao`
(grupo Administrators, `LocalAccountTokenFilterPolicy=1` pra ter token de admin pela
rede). A senha é gerada no primeiro `lab.sh base` e fica em `secrets/provisao.env`, fora
do git. Quando o domínio subir (etapa 2), o Ansible passa a usar conta do domínio
(Kerberos ou NTLM), e isso se decide lá.

**Alternativa:** HTTPS com certificado do lab. Protege contra quem está na rede, mas a
rede é isolada e só tem as VMs do lab e o host. O custo é gerar, distribuir e renovar o
certificado em cada base e cada clone, sem ganho real aqui.

**Consequências:**
- O WinRM de provisão aparece nas capturas (5985, cifrado pelo NTLM). Filtrar pela porta
  ou provisionar antes de capturar (ADR 0007).
- A VM de ataque, quando entrar na `ad-lab`, também alcança a 5985. Isso é realista, e a
  senha de provisão não é segredo do cenário de nenhum post.
- O host precisa de `pywinrm` pro Ansible (etapa 2). O `testa-base` só usa o Identify sem
  autenticação, via curl.
