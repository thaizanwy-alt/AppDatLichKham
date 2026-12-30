param(
  [switch]$Tunnel
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$root = $PSScriptRoot
$state = Join-Path $root '.runtime'
$settings = Join-Path $state 'install.env'

if (!(Test-Path "$state\project") -or !(Test-Path "$state\ready")) {
  throw 'Run SETUP.cmd first before starting LAN/Tunnel mode.'
}

$project = (Get-Content -LiteralPath "$state\project" -Raw).Trim()
Remove-Item Env:R4_DB,Env:R4_SESSION,Env:COMPOSE_FILE,Env:COMPOSE_PROJECT_NAME -ErrorAction SilentlyContinue
. "$root\init.ps1"

if ($Tunnel) {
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
if (!$Tunnel) {
  if ($ips.Count -gt 0) {
    foreach ($ip in $ips) {
      Write-Host "iOS Safari / Android Web : http://${ip}:8136/" -ForegroundColor Green
      Write-Host "Android APK (API URL)    : http://${ip}:3396  (hoac http://${ip}:8136/api)" -ForegroundColor Green
    }
  } else {
    Write-Warning 'Khong tim thay IP LAN IPv4 tu dong. Chay ipconfig de xem IP Wi-Fi cua may.'
  }
  Write-Host 'Luu y: Neu dien thoai cung Wi-Fi chua vao duoc, mo Windows Defender Firewall cho cong TCP 8136 va 3396.'
} else {
  $cf = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
  if (!$cf) {
    Write-Warning 'Chua cai cloudflared. Cai bang: winget install Cloudflare.cloudflared'
    Write-Host 'Sau khi cai, chay: cloudflared tunnel --url http://127.0.0.1:8136'
    Write-Host 'Tren dien thoai iOS/Android: mo link https://<ten>.trycloudflare.com/ (APK dung https://<ten>.trycloudflare.com/api).'
    exit 0
  }
  Write-Host 'Dang mo Cloudflare HTTPS Tunnel toi http://127.0.0.1:8136 ...' -ForegroundColor Green
  Write-Host 'Dung link https://<ten>.trycloudflare.com/ cho iOS Safari / Android Web, va them /api cho APK Android.'
  & $cf tunnel --url http://127.0.0.1:8136
}
