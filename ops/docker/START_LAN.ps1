param(
  [switch]$Tunnel,
  [switch]$SshTunnel
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$root = $PSScriptRoot
$state = Join-Path $root '.runtime'
$settings = Join-Path $state 'install.env'

if (!(Test-Path "$state\project") -or !(Test-Path "$state\ready")) {
  throw 'Run SETUP.cmd first before starting LAN/Tunnel mode.'
}

function Show-MedaiQr {
  param(
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$PngPath
  )
  $qrScript = Join-Path $root 'qr.cjs'
  if (!(Test-Path -LiteralPath $qrScript)) {
    Write-Warning 'Khong tim thay qr.cjs canh START_LAN.ps1 — bo qua buoc tao ma QR.'
    return
  }
  Write-Host ''
  Write-Host "Quet ma QR de mo truc tiep FE: $Url" -ForegroundColor Cyan
  $nodeCmd = (Get-Command node -ErrorAction SilentlyContinue).Source
  if ($nodeCmd) {
    & $nodeCmd $qrScript $Url --png $PngPath --scale 10
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $PngPath)) {
      Write-Host "Da luu anh QR tai: $PngPath" -ForegroundColor Green
    }
  } else {
    Get-Content -LiteralPath $qrScript -Raw | Invoke-R4 exec -T api node - $Url
    Write-Host 'Goi y: cai Node.js de xuat them file anh PNG ma QR.' -ForegroundColor DarkGray
  }
  Write-Host ''
}

$project = (Get-Content -LiteralPath "$state\project" -Raw).Trim()
Remove-Item Env:R4_DB,Env:R4_SESSION,Env:COMPOSE_FILE,Env:COMPOSE_PROJECT_NAME -ErrorAction SilentlyContinue
. "$root\init.ps1"

if ($Tunnel -or $SshTunnel) {
  $env:MEDAI_BIND_HOST = '127.0.0.1'
} else {
  $env:MEDAI_BIND_HOST = '0.0.0.0'
}

Invoke-R4 up -d --wait --pull never | Out-Host
Invoke-R4 exec -T api node check.cjs | Out-Host

$ips = @(
  Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object {
      $_.IPAddress -notlike '127.*' -and
      $_.IPAddress -notlike '169.254.*' -and
      $_.InterfaceAlias -notmatch 'vEthernet|WSL|Docker|Loopback'
    } |
    Select-Object -ExpandProperty IPAddress -Unique
)

Write-Host ''
Write-Host '=== MedAI LAN / Real Device Mode ===' -ForegroundColor Cyan
Write-Host 'Local Web (3 vai tro): http://127.0.0.1:8136/'
if ($SshTunnel) {
  $ssh = (Get-Command ssh -ErrorAction SilentlyContinue).Source
  if (!$ssh) {
    throw 'Khong tim thay ssh.exe (OpenSSH Client) tren may.'
  }
  Write-Host 'Dang mo HTTPS Tunnel qua localhost.run (SSH) toi http://127.0.0.1:8136 ...' -ForegroundColor Green
  Write-Host 'Dung link https://<ten>.lhr.life/ cho iOS Safari / Android Web, va them /api cho APK Android.'
  $qrShown = $false
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $ssh -T -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -R 80:127.0.0.1:8136 nokey@localhost.run 2>&1 | ForEach-Object {
      $line = "$_"
      Write-Host $line
      if (!$qrShown -and $line -match 'https://[a-z0-9.-]+\.lhr\.life') {
        $qrShown = $true
        $tunnelUrl = $Matches[0]
        Write-Host ''
        Write-Host '======================================================' -ForegroundColor Green
        Write-Host "iOS Safari / Android Web : $tunnelUrl/" -ForegroundColor Green
        Write-Host "Android APK (API URL)    : $tunnelUrl/api" -ForegroundColor Green
        Write-Host '======================================================' -ForegroundColor Green
        Show-MedaiQr -Url "$tunnelUrl/" -PngPath (Join-Path $state 'qr_tunnel.png')
      }
    }
  } finally {
    $ErrorActionPreference = $prevEap
  }
} elseif ($Tunnel) {
  $cf = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
  if (!$cf) {
    Write-Warning 'Chua cai cloudflared. Cai bang: winget install Cloudflare.cloudflared'
    Write-Host 'Hoac chay du phong khong can cai them: START_LAN.cmd -SshTunnel'
    exit 0
  }
  Write-Host 'Dang mo Cloudflare HTTPS Tunnel toi http://127.0.0.1:8136 ...' -ForegroundColor Green
  Write-Host 'Dung link https://<ten>.trycloudflare.com/ cho iOS Safari / Android Web, va them /api cho APK Android.'
  $qrShown = $false
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $cf tunnel --url http://127.0.0.1:8136 2>&1 | ForEach-Object {
      $line = "$_"
      Write-Host $line
      if (!$qrShown -and $line -match 'https://[a-z0-9-]+\.trycloudflare\.com') {
        $qrShown = $true
        $tunnelUrl = $Matches[0]
        Write-Host ''
        Write-Host '======================================================' -ForegroundColor Green
        Write-Host "iOS Safari / Android Web : $tunnelUrl/" -ForegroundColor Green
        Write-Host "Android APK (API URL)    : $tunnelUrl/api" -ForegroundColor Green
        Write-Host '======================================================' -ForegroundColor Green
        Show-MedaiQr -Url "$tunnelUrl/" -PngPath (Join-Path $state 'qr_tunnel.png')
      }
    }
  } finally {
    $ErrorActionPreference = $prevEap
  }
} else {
  if ($ips.Count -gt 0) {
    foreach ($ip in $ips) {
      Write-Host "iOS Safari / Android Web : http://${ip}:8136/" -ForegroundColor Green
      Write-Host "Android APK (API URL)    : http://${ip}:3396  (hoac http://${ip}:8136/api)" -ForegroundColor Green
    }
    $primaryUrl = "http://$($ips[0]):8136/"
    Show-MedaiQr -Url $primaryUrl -PngPath (Join-Path $state 'qr_lan.png')
  } else {
    Write-Warning 'Khong tim thay IP LAN IPv4 tu dong. Chay ipconfig de xem IP Wi-Fi cua may.'
  }
  Write-Host 'Luu y: Neu dien thoai cung Wi-Fi chua vao duoc, mo Windows Defender Firewall cho cong TCP 8136 va 3396.'
}
