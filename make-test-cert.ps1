# Makes a self-signed TEST certificate for the server-side tunnel.
# Run it on Windows 10 / Server 2016 or newer (Server 2025 is fine), as Administrator.
# The .pfx it writes can be imported on another server.
# For real use, take a certificate from your internal CA instead.
#
#   powershell -ExecutionPolicy Bypass -File make-test-cert.ps1 -DnsName app.example.com [-Ecdsa]
#
#   -Ecdsa  ECDSA P-256 key instead of RSA 2048. With old Windows 7 / 2008 R2 clients this gives
#           an ECDHE-ECDSA AES-GCM cipher suite, which they cannot get with an RSA certificate.
#
# Writes tlstunnel-test.pfx (certificate + private key, for the server)
# and tlstunnel-test.cer (public part only, for the clients' trusted roots).
param(
    [Parameter(Mandatory = $true)][string[]]$DnsName,   # every name the clients will use to reach the server
    [switch]$Ecdsa,
    [string]$OutDir = $PSScriptRoot
)

$common = @{
    DnsName           = $DnsName
    CertStoreLocation = "Cert:\LocalMachine\My"
    KeyExportPolicy   = "Exportable"
    NotAfter          = (Get-Date).AddYears(2)
    FriendlyName      = "tlstunnel test"
}
if ($Ecdsa) {
    $cert = New-SelfSignedCertificate @common -KeyAlgorithm ECDSA_nistP256 `
        -Provider "Microsoft Software Key Storage Provider"
} else {
    $cert = New-SelfSignedCertificate @common -KeyAlgorithm RSA -KeyLength 2048 `
        -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
}

$pfxPassword = Read-Host -AsSecureString "Password for the .pfx"
Export-PfxCertificate -Cert $cert -FilePath (Join-Path $OutDir "tlstunnel-test.pfx") -Password $pfxPassword | Out-Null
Export-Certificate -Cert $cert -FilePath (Join-Path $OutDir "tlstunnel-test.cer") | Out-Null

Write-Host "Thumbprint: $($cert.Thumbprint)"
Write-Host "The certificate is already in Local Computer > Personal on THIS machine."
Write-Host "Another server: import tlstunnel-test.pfx into Local Computer > Personal."
Write-Host "Clients: import tlstunnel-test.cer into Local Computer > Trusted Root Certification Authorities."
