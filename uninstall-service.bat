@echo off
rem Stops and removes a tunnel service. Run as Administrator.
rem   uninstall-service.bat <serviceName>
if "%~1"=="" ( echo Usage: uninstall-service.bat ^<serviceName^> & exit /b 1 )
sc stop "%~1"
sc delete "%~1"
