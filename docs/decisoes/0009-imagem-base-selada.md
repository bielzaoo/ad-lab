# 0009 · Base Windows por script, selada com sysprep

- **Data:** 2026-12-13 · **Status:** aceita

**Contexto:** cada VM Windows do lab (DC, membro, futuramente a VM Windows de ataque do
ambiente-ofensivo) precisa nascer igual, sem clique, e rápido o bastante pra refazer o
lab do zero quando quiser.

**Decisão:** `lab.sh base` monta **uma base selada** por script (sem Packer, pela
convenção "script antes de ferramenta"):

1. Confere o SHA-256 das ISOs fixadas em `vm/imagem.env` (Windows e virtio-win 0.1.302,
   ambas no pool `ISOs`).
2. Gera um **CD de config temporário** com `autounattend.xml` e `sysprep-unattend.xml`
   (senha trocada no build), `provisao.ps1` e `SetupComplete.cmd`. A ISO do Windows fica
   intocada. O CD é apagado no fim do build porque leva a senha.
3. `virt-install` em **q35 + UEFI sem Secure Boot**, disco e rede virtio (o driver
   `viostor` entra no WinPE pelo CD do virtio-win), na rede isolada `ad-lab`. O prompt
   "Press any key" do boot UEFI pela ISO é vencido com `virsh send-key`. O disco vem
   antes do CD na ordem de boot, então os reboots seguintes não param no prompt.
4. Primeiro logon automático do `provisao` → `provisao.ps1`: drivers restantes, agente
   QEMU e WinRM (ADR 0008). Depois `sysprep /generalize /oobe /shutdown /mode:vm`.
5. A VM desliga e o disco vira `win2022-core-AAAAMMDD.qcow2` no pool `ad-lab`. A VM de
   build é apagada. **A base nunca mais é ligada**: cada máquina é um clone fino dela.

No primeiro boot de cada clone, o `sysprep-unattend.xml` roda sem tela: nome aleatório
(o Ansible renomeia), UTC, senha do Administrator. O `SetupComplete.cmd` apaga os
arquivos de resposta, que trazem a senha em texto. `lab.sh testa-base` prova um clone:
DHCP, agente QEMU e WinRM respondendo.

**Alternativas:**
- **Packer** (plugin QEMU): resolve as mesmas coisas com mais uma ferramenta e um HCL.
  Entra só se o script crescer demais.
- **ISO do Windows refeita** com `efisys_noprompt.bin` em vez do `send-key`: são 5 GB a
  regravar a cada build. O `send-key` é feio, mas é barato.
- **Sem sysprep** (copiar a VM instalada): os SIDs de máquina se repetem. No AD isso
  quebra a confiança entre membros e mascara comportamentos que os posts querem mostrar.

**Consequências:**
- Avaliação de 180 dias contada a partir do primeiro boot de cada clone. Lab refeito do
  zero não expira (ADR 0002).
- Sem Windows Update (rede isolada): a base fica no patch da ISO, de 2022. Pra um lab de
  técnicas de AD é até desejável. Se algum post pedir patch, entra por MSU offline no
  `provisao.ps1`.
- O `virtio-win` é confiança no primeiro uso: o `CHECKSUM` do fedorapeople só cobre os
  RPMs.

**Tropeços do 1º build (2026-12-13), já no código:**
- O unattend dos clones na `C:\Windows\Panther` fazia o generalize falhar com
  `0x80070005`, porque o Setup ainda usa essa pasta no 1º logon. Agora ele vai pra
  `System32\Sysprep\unattend.xml`. Com `/quiet`, o sysprep não mostra o erro: a VM
  simplesmente não desliga. O motivo fica em `System32\Sysprep\Panther\setuperr.log`.
- O `virt-install` não cria o canal do agente QEMU pro Windows: `--channel` explícito.
- O libvirt (`dynamic_ownership`) passou as ISOs da home pra `libvirt-qemu` e não
  devolveu. Agora os CDs vão com `seclabel relabel=no` e o QEMU lê por ACL.
- O build segura a suspensão (`systemd-inhibit`): com a tampa fechada, a VM congelaria.

