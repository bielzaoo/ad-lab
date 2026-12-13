@echo off
rem SetupComplete.cmd: o Windows roda isto no fim do 1º boot de cada CLONE da base,
rem antes do logon (ADR 0009). Apaga os arquivos de resposta, que trazem a senha de
rem provisão em texto (o Windows só mascara as cópias que ele mesmo faz).
del /f /q "%SystemRoot%\Panther\unattend.xml" 2>nul
del /f /q "%SystemRoot%\Panther\unattend-original.xml" 2>nul
del /f /q "%SystemRoot%\Panther\Unattend\*.xml" 2>nul
del /f /q "%SystemRoot%\System32\Sysprep\unattend.xml" 2>nul
exit /b 0
