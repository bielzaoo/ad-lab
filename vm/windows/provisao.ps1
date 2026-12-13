# provisao.ps1: roda UMA vez, no 1º logon da VM de build (FirstLogonCommands do
# autounattend.xml), a partir do CD de config. Deixa a base pronta pro Ansible e sela.
#
#   1. drivers virtio que o Setup não instalou (balloon, serial, rng) + agente QEMU
#   2. WinRM em HTTP com NTLM, só a partir da rede do lab (ADR 0008)
#   3. sysprep /generalize /oobe /shutdown (ADR 0009): a VM desliga e o disco vira a base
#      (sysprep falhou? C:\Windows\System32\Sysprep\Panther\setuperr.log)
#
# Falhou? A VM fica LIGADA (sem sysprep) e o log fica em C:\Windows\Temp\provisao.log;
# o `lab.sh base` estoura o tempo e avisa. Nada aqui baixa coisa da rede: o lab é isolado.
$ErrorActionPreference = 'Stop'
Start-Transcript -Path C:\Windows\Temp\provisao.log -Append

try {
  $aqui = Split-Path -Parent $PSCommandPath
  $virtio = Get-Volume | Where-Object DriveType -eq 'CD-ROM' |
    ForEach-Object { "$($_.DriveLetter):" } |
    Where-Object { Test-Path "$_\guest-agent\qemu-ga-x86_64.msi" } | Select-Object -First 1
  if (-not $virtio) { throw 'CD do virtio-win não encontrado' }
  Write-Host "virtio-win em $virtio, config em $aqui"

  # 1. Drivers e agente
  foreach ($d in 'Balloon', 'vioserial', 'viorng') {
    pnputil /add-driver "$virtio\$d\2k22\amd64\*.inf" /install
    if ($LASTEXITCODE -notin 0, 3010) { throw "pnputil $d saiu com $LASTEXITCODE" }
  }
  $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @(
    '/i', "$virtio\guest-agent\qemu-ga-x86_64.msi", '/qn', '/norestart')
  if ($p.ExitCode -notin 0, 3010) { throw "qemu-ga saiu com $($p.ExitCode)" }

  # 2. WinRM: HTTP (5985) com NTLM; a mensagem vai cifrada pelo próprio NTLM, então
  #    nada de Basic nem de AllowUnencrypted. Firewall só aceita a rede do lab.
  Enable-PSRemoting -SkipNetworkProfileCheck -Force
  Set-Item WSMan:\localhost\Service\Auth\Basic -Value $false
  Set-Item WSMan:\localhost\Service\AllowUnencrypted -Value $false
  Get-NetFirewallRule -Name 'WINRM-HTTP-In-TCP*' |
    Set-NetFirewallRule -RemoteAddress 10.66.0.0/24 -Enabled True
  # Conta local (não a Administrator embutida) só ganha token de admin pela rede com isso.
  New-ItemProperty -Force -PropertyType DWord -Value 1 -Name LocalAccountTokenFilterPolicy `
    -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System | Out-Null
  # Ping de dentro do lab, pra diagnóstico.
  Get-NetFirewallRule -Name 'FPS-ICMP4-ERQ-In*' |
    Set-NetFirewallRule -RemoteAddress 10.66.0.0/24 -Enabled True

  powercfg /hibernate off

  # 3. Selar. O unattend dos clones fica na pasta do Sysprep (o sysprep o lê de lá) e o
  #    SetupComplete.cmd o apaga no fim do 1º boot de cada clone. NÃO usar a Panther:
  #    nesta hora o Setup ainda a usa e o generalize falha com 0x80070005 (acesso negado).
  $resp = "$env:SystemRoot\System32\Sysprep\unattend.xml"
  Copy-Item "$aqui\sysprep-unattend.xml" $resp -Force
  New-Item -ItemType Directory -Force C:\Windows\Setup\Scripts | Out-Null
  Copy-Item "$aqui\SetupComplete.cmd" C:\Windows\Setup\Scripts\SetupComplete.cmd -Force
  Write-Host 'provisão ok: sysprep'
  Stop-Transcript
  # /quiet esconde erro: se o sysprep falhar, a VM não desliga e o motivo fica em
  # C:\Windows\System32\Sysprep\Panther\setuperr.log.
  & "$env:SystemRoot\System32\Sysprep\sysprep.exe" /generalize /oobe /shutdown /mode:vm /quiet `
    "/unattend:$resp"
} catch {
  Write-Host "FALHOU: $_"
  Stop-Transcript
  # Deixa a janela aberta no console da VM pra ver o erro.
  Read-Host 'provisão falhou (log em C:\Windows\Temp\provisao.log); Enter fecha'
}
