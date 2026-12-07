# Prepares a Windows Server 2025 (also 2022 / Windows 11) machine for the server-side tunnel.
# Run as Administrator.
#
#   powershell -ExecutionPolicy Bypass -File setup-server2025.ps1 -TunnelPort 9443 -AppPort 5000 `
#       -AllowFrom 192.0.2.10,192.0.2.0/24 [-EnableWin7Suites]
#
#   -TunnelPort        port the tunnel listens on (TLS)
#   -AppPort           port of the old app behind it; blocked from the network so nobody goes around the tunnel
#   -AllowFrom         client addresses or subnets allowed to reach the tunnel port
#   -EnableWin7Suites  turn on the cipher suites Windows 7 / 2008 R2 clients need, if Windows has them off
#
# What it does:
#   1. shows which TLS versions Schannel has on (2025: 1.2 + 1.3 on, 1.0 + 1.1 off - nothing to change)
#   2. checks the cipher suites old clients can use, optionally turns them on (needs a reboot)
#   3. firewall: allows TunnelPort from AllowFrom only, blocks AppPort from the network
#      (loopback is not filtered, so the tunnel still reaches the app on 127.0.0.1)
param(
    [Parameter(Mandatory = $true)][int]$TunnelPort,
    [Parameter(Mandatory = $true)][int]$AppPort,
    [Parameter(Mandatory = $true)][string[]]$AllowFrom,
    [switch]$EnableWin7Suites
)
$ErrorActionPreference = "Stop"

Write-Host "== Schannel protocols (registry overrides only; none = Windows default)"
$base = "HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols"
foreach ($p in "TLS 1.0", "TLS 1.1", "TLS 1.2", "TLS 1.3") {
    foreach ($side in "Client", "Server") {
        $k = Join-Path $base "$p\$side"
        if (Test-Path $k) {
            $v = Get-ItemProperty $k
            Write-Host ("  {0} {1}: Enabled={2} DisabledByDefault={3}" -f $p, $side, $v.Enabled, $v.DisabledByDefault)
        }
    }
}
$t12 = Join-Path $base "TLS 1.2\Server"
if ((Test-Path $t12) -and ((Get-ItemProperty $t12).Enabled -eq 0)) {
    Write-Warning "TLS 1.2 server is DISABLED by a registry override - the tunnel cannot work until that is removed."
}

Write-Host "`n== Cipher suites Windows 7 / 2008 R2 clients can use"
# ECDSA certificate -> ECDHE_ECDSA GCM (best). RSA certificate -> ECDHE_RSA CBC or DHE_RSA GCM.
$win7 = @(
    "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384",
    "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256",
    "TLS_ECDHE_RSA_WITH_AES_256_CBC_SHA384",
    "TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA256",
    "TLS_DHE_RSA_WITH_AES_256_GCM_SHA384",
    "TLS_DHE_RSA_WITH_AES_128_GCM_SHA256"
)
$enabled = @(Get-TlsCipherSuite | ForEach-Object { $_.Name })
$missing = @()
foreach ($s in $win7) {
    if ($enabled -contains $s) { Write-Host "  on   $s" } else { Write-Host "  OFF  $s"; $missing += $s }
}
if ($missing.Count -gt 0) {
    if ($EnableWin7Suites) {
        foreach ($s in $missing) {
            try { Enable-TlsCipherSuite -Name $s; Write-Host "  enabled $s" }
            catch { Write-Warning "  $s is not available on this Windows: $($_.Exception.Message)" }
        }
        Write-Host "  Reboot for the cipher suite changes to apply."
    } else {
        Write-Host "  Some are off. Re-run with -EnableWin7Suites if old clients fail with 'no common algorithm'."
    }
}

Write-Host "`n== Firewall"
$allowName = "tlstunnel $TunnelPort in"
$blockName = "tlstunnel block app $AppPort"
Get-NetFirewallRule -DisplayName $allowName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Get-NetFirewallRule -DisplayName $blockName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $allowName -Direction Inbound -Protocol TCP -LocalPort $TunnelPort `
    -RemoteAddress $AllowFrom -Action Allow -Profile Any | Out-Null
New-NetFirewallRule -DisplayName $blockName -Direction Inbound -Protocol TCP -LocalPort $AppPort `
    -Action Block -Profile Any | Out-Null
Write-Host "  allow TCP $TunnelPort from $($AllowFrom -join ', ')"
Write-Host "  block TCP $AppPort from the network (block rules win over any other allow rule)"

Write-Host "`nDone. Next: build.bat, then"
Write-Host "  tlstunnel.exe $TunnelPort 127.0.0.1 $AppPort --server <thumbprint> --console"
