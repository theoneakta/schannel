@echo off
rem Turns on TLS 1.2 for Schannel clients and strong crypto for .NET. Run as Administrator, then reboot.
rem Needed on Windows 7 / 2008 R2 / 2008 SP2 (2008 SP2 also needs update KB4019276 first).

set S=HKLM\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2\Client
reg add "%S%" /v Enabled /t REG_DWORD /d 1 /f || goto :fail
reg add "%S%" /v DisabledByDefault /t REG_DWORD /d 0 /f || goto :fail
rem Server side too, for a tunnel running with --server
set S=HKLM\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2\Server
reg add "%S%" /v Enabled /t REG_DWORD /d 1 /f || goto :fail
reg add "%S%" /v DisabledByDefault /t REG_DWORD /d 0 /f || goto :fail

reg add "HKLM\SOFTWARE\Microsoft\.NETFramework\v4.0.30319" /v SchUseStrongCrypto /t REG_DWORD /d 1 /f || goto :fail
reg add "HKLM\SOFTWARE\Microsoft\.NETFramework\v4.0.30319" /v SystemDefaultTlsVersions /t REG_DWORD /d 1 /f || goto :fail
reg query "HKLM\SOFTWARE\Wow6432Node" >nul 2>&1 && (
  reg add "HKLM\SOFTWARE\Wow6432Node\Microsoft\.NETFramework\v4.0.30319" /v SchUseStrongCrypto /t REG_DWORD /d 1 /f
  reg add "HKLM\SOFTWARE\Wow6432Node\Microsoft\.NETFramework\v4.0.30319" /v SystemDefaultTlsVersions /t REG_DWORD /d 1 /f
)

echo Done. Reboot before testing.
exit /b 0

:fail
echo Failed - run this from an Administrator command prompt.
exit /b 1
