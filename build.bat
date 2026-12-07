@echo off
rem Builds tlstunnel.exe with the C# compiler that ships with .NET Framework 4.x.
cd /d "%~dp0"

set CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe
if not exist "%CSC%" set CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe
if not exist "%CSC%" (
  echo .NET Framework 4.x not found. Install .NET 4.8 ^(Win7 SP1 / 2008 R2 SP1^) or 4.6 ^(2008 SP2^).
  exit /b 1
)

"%CSC%" /nologo /optimize /r:System.ServiceProcess.dll /out:tlstunnel.exe tlstunnel.cs
if errorlevel 1 exit /b 1
echo Built %~dp0tlstunnel.exe
