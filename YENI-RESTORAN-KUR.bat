@echo off
setlocal
chcp 65001 >nul
title ServiQ - Yeni Restoran Kurulumu

REM Cift tiklayin; gerisini kurulum betigi yapar (Node.js yoksa kurar, Git gerekmez).
REM Ayni islem PowerShell'de tek satirla da yapilir:
REM   irm https://serviq.com.tr/kur.ps1 ^| iex

set "LOCAL_PS1=%~dp0public\kur.ps1"
if exist "%LOCAL_PS1%" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%LOCAL_PS1%"
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$u=@('https://serviq.com.tr/kur.ps1','https://serviq-qr.pastacihani.workers.dev/kur.ps1'); foreach($x in $u){ try { $s = Invoke-RestMethod -UseBasicParsing $x; if ($s -match 'SERVIQ') { Invoke-Expression $s; break } } catch {} }"
)
echo.
pause
