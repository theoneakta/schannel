# Sends one plain HTTP request into the tunnel and prints the reply headers.
# Works on PowerShell 2.0 (Windows 7 / 2008 R2).
#   powershell -ExecutionPolicy Bypass -File test-http.ps1 -Port 8443 -HostName www.example.com
param(
    [int]$Port = 8443,
    [Parameter(Mandatory = $true)][string]$HostName,   # the real server name, sent as the Host header
    [string]$Path = "/"
)

$client = New-Object System.Net.Sockets.TcpClient("127.0.0.1", $Port)
$stream = $client.GetStream()
$stream.ReadTimeout = 15000

$request = "GET $Path HTTP/1.0`r`nHost: $HostName`r`nUser-Agent: tlstunnel-test`r`nConnection: close`r`n`r`n"
$bytes = [System.Text.Encoding]::ASCII.GetBytes($request)
$stream.Write($bytes, 0, $bytes.Length)

$reader = New-Object System.IO.StreamReader($stream)
try {
    while (($line = $reader.ReadLine()) -ne $null) {
        if ($line -eq "") { break }   # end of headers
        Write-Host $line
    }
} catch {
    Write-Host "No reply - check tlstunnel.log next to tlstunnel.exe"
}
$client.Close()
