# Makes a self-signed TEST certificate for the server-side tunnel.
# Run it on Windows 10 / Server 2016 or newer (New-SelfSignedCertificate options), as Administrator.
# The .pfx it writes can then be imported on the old server.
# For real use, take a certificate from your internal CA instead.
#
#   powershell -ExecutionPolicy Bypass -File make-test-cert.ps1 -DnsName app.example.com
#
# Writes tlstunnel-test.pfx (certificate + private key, for the server)
# and tlstunnel-test.cer (public part only, for the clients' trusted roots).
param(
    [Parameter(Mandatory = $true)][string[]]$DnsName,   # every name the clients will use to reach the server
    [string]$OutDir = $PSScriptRoot
)

$cert = New-SelfSignedCertificate -DnsName $DnsName -CertStoreLocation Cert:\LocalMachine\My `
    -KeyAlgorithm RSA -KeyLength 2048 -KeyExportPolicy Exportable -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider" `
    -NotAfter (Get-Date).AddYears(2) -FriendlyName "tlstunnel test"

$pfxPassword = Read-Host -AsSecureString "Password for the .pfx"
Export-PfxCertificate -Cert $cert -FilePath (Join-Path $OutDir "tlstunnel-test.pfx") -Password $pfxPassword | Out-Null
Export-Certificate -Cert $cert -FilePath (Join-Path $OutDir "tlstunnel-test.cer") | Out-Null

Write-Host "Thumbprint: $($cert.Thumbprint)"
Write-Host "Server: import tlstunnel-test.pfx into Local Computer > Personal (if this is not already the server)."
Write-Host "Clients: import tlstunnel-test.cer into Local Computer > Trusted Root Certification Authorities."
