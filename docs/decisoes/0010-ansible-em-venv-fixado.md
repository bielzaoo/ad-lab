# 0010 · Ansible e pywinrm num venv fixado do repo

- **Data:** 2026-12-13 · **Status:** aceita (fecha o "em aberto" do `pywinrm` no plano)

**Contexto:** o Ansible entra nas VMs por WinRM (ADRs 0003 e 0008), e o WinRM precisa do
`pywinrm` no controlador. No notebook (Arch), o `ansible` e as coleções vêm do pacman,
mas o `pywinrm` não está nos repositórios oficiais, só no AUR.

**Decisão:** um **venv em `.venv/`** (fora do git), criado por `lab.sh deps`:
- `ansible/requirements.in`: o topo, com versões exatas (`ansible-core`, `pywinrm`).
- `ansible/requirements.txt`: o lock com **hashes** de tudo, inclusive das dependências,
  instalado com `pip --require-hashes --no-deps`. Regerar: `lab.sh deps --atualiza`
  (pip-tools descartável, num diretório temporário).
- `ansible/requirements.yml`: as coleções `ansible.windows` e `microsoft.ad` com versão
  exata, instaladas em `.venv/collections`. O `ansible/ansible.cfg` aponta **só** pra
  lá, então as coleções do pacman não entram.
- Se o `python3` do sistema mudar de versão, o `lab.sh deps` recria o venv.

**Alternativas:**
- *`python-pywinrm` do AUR + Ansible do pacman:* é um build de terceiro, e o Arch é
  rolling. Um `pacman -Syu` troca o `ansible-core` ou a coleção por baixo do playbook,
  sem aviso.
- *pipx/uv:* não estão instalados, e o `venv` + `pip` da biblioteca padrão bastam.

**Consequências:**
- O lab fica preso às versões testadas, como já acontece com as ISOs (ADR 0009). Para
  atualizar, é preciso mexer no arquivo, testar e fazer commit.
- Quem clonar o repo público recria o mesmo controlador com um comando.
- As coleções do Galaxy são fixadas por versão, **não por hash**: o `ansible-galaxy`
  não confere hash de `requirements.yml`. Se for preciso, dá pra verificar a
  assinatura com um keyring, mas fica de fora por ora.
- O controlador precisa de rede no `lab.sh deps`. O lab em si continua isolado.
