@echo off
rem Installs and starts one tunnel as a Windows service. Run as Administrator.
rem   install-service.bat <serviceName> <listenPort> <remoteHost> <remotePort> [--no-revocation]
rem Example:
rem   install-service.bat TlsTunnel-App 8443 app.example.com 443
setlocal
if "%~4"=="" (
  echo Usage: install-service.bat ^<serviceName^> ^<listenPort^> ^<remoteHost^> ^<remotePort^> [--no-revocation]
  exit /b 1
)
set EXE=%~dp0tlstunnel.exe
if not exist "%EXE%" ( echo Run build.bat first. & exit /b 1 )

sc create "%~1" binPath= "\"%EXE%\" %2 %3 %4 %5" start= auto DisplayName= "TLS tunnel %~1 (127.0.0.1:%2 to %3:%4)"
if errorlevel 1 exit /b 1
sc failure "%~1" reset= 86400 actions= restart/5000/restart/5000/restart/60000
sc start "%~1"
