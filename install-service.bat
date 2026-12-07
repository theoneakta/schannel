@echo off
rem Installs and starts one tunnel as a Windows service. Run as Administrator.
rem   install-service.bat <serviceName> <listenPort> <remoteHost> <remotePort> [options]
rem Examples:
rem   client side:  install-service.bat TlsTunnel-App 8443 app.example.com 9443
rem   server side:  install-service.bat TlsTunnel-AppSrv 9443 127.0.0.1 5000 --server <thumbprint>
setlocal
if "%~4"=="" (
  echo Usage: install-service.bat ^<serviceName^> ^<listenPort^> ^<remoteHost^> ^<remotePort^> [options]
  exit /b 1
)
set EXE=%~dp0tlstunnel.exe
if not exist "%EXE%" ( echo Run build.bat first. & exit /b 1 )

set NAME=%~1
shift
set ARGS=
:args
if "%~1"=="" goto run
set ARGS=%ARGS% %1
shift
goto args

:run
sc create "%NAME%" binPath= "\"%EXE%\"%ARGS%" start= auto DisplayName= "TLS tunnel %NAME%"
if errorlevel 1 exit /b 1
sc failure "%NAME%" reset= 86400 actions= restart/5000/restart/5000/restart/60000
sc start "%NAME%"
