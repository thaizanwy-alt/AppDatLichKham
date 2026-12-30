param([ValidateSet('SETUP','CHECK','START','STOP')][string]$Action)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$root=$PSScriptRoot
$state=Join-Path $root '.runtime'
$settings=Join-Path $state 'install.env'
$accounts=Join-Path $root 'TAI_KHOAN_DEMO.txt'
$package='com.example.frontend.team13minhr4'
$web='http://127.0.0.1:8136'
$api='http://127.0.0.1:3396'
. "$root\init.ps1"
# Không dùng kết nối Docker từ xa hoặc biến ứng dụng của máy lập trình.
if($env:DOCKER_HOST -or (docker context inspect --format '{{.Endpoints.docker.Host}}') -notmatch '^npipe:.*(docker_engine|dockerDesktopLinuxEngine)$'){throw 'Use local Docker Desktop Linux engine'}
if((docker info --format '{{.OSType}}') -ne 'linux'){throw 'Start Docker Desktop in Linux mode'}
Remove-Item Env:R4_DB,Env:R4_SESSION,Env:COMPOSE_FILE,Env:COMPOSE_PROJECT_NAME -ErrorAction SilentlyContinue
function Get-ReleaseHash([string]$file) {
 $s=[IO.File]::OpenRead($file)
 $h=[Security.Cryptography.SHA256]::Create()
 try { return [BitConverter]::ToString($h.ComputeHash($s)).Replace('-','').ToLowerInvariant() }
 finally { $s.Dispose();$h.Dispose() }
}
function Test-Package {
 foreach($s in (Get-Content -LiteralPath "$root\SHA256SUMS.txt" -Encoding UTF8)){
   if($s -notmatch '^([0-9a-f]{64})  ([a-zA-Z0-9_./-]+)$'){throw 'Manifest invalid'}
   $digest=$Matches[1];$rel=$Matches[2]
   if($rel.StartsWith('/') -or $rel.Contains('..') -or (Get-ReleaseHash (Join-Path $root $rel)) -ne $digest){throw "File mismatch $rel"}
 }
}
function Assert-Images {
 $ids=Get-Content -LiteralPath "$root\images.json" -Raw|ConvertFrom-Json
 foreach($im in $ids.PSObject.Properties){
  $actual=docker image inspect --format '{{.Id}}' $im.Name 2>$null
  if($LASTEXITCODE -or $actual -ne $im.Value){throw "Wrong local image $($im.Name)"}
 }
}
function Test-Ports {
 $own=@()
 if($project){$own=@(docker ps --filter "label=com.docker.compose.project=$project" --format '{{.Ports}}')}
 foreach($port in 3396,8136){
  if(($own -join ' ') -match "(?:127\.0\.0\.1|0\.0\.0\.0):$port->"){continue}
  $probe=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,$port)
  try{$probe.Start()}catch{throw "Port $port busy. Keep the other project running."}finally{$probe.Stop()}
 }
}
function Test-Project {
 if($project -notmatch '^medair4[a-f0-9]{10}$'){throw 'Wrong installation ID'}
 $ids=@(docker ps -aq --filter "label=com.docker.compose.project=$project")
 if($LASTEXITCODE){throw 'Docker inspect failure'}
 foreach($id in $ids){
  $meta=docker inspect $id|ConvertFrom-Json
  if($meta.Config.Labels.'com.docker.compose.project.working_dir' -ne $root){throw 'Wrong project folder. Restore original path.'}
 }
}
function Get-Device {
 $script:adbc=(Get-Command adb.exe -ErrorAction SilentlyContinue).Source
 if(!$adbc){foreach($candidate in @("$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe","C:\LDPlayer\LDPlayer9\adb.exe","D:\LDPlayer\LDPlayer9\adb.exe")){if(Test-Path -LiteralPath $candidate){$script:adbc=$candidate;break}}}
 if(!$adbc){Write-Warning 'ADB missing. Add platform-tools to PATH for LDPlayer.';return}
 $devices=@(& $adbc devices|Where-Object {$_ -match '^\S+\s+(device|offline|unauthorized)\s*$'})
 if($devices.Count -ne 1 -or $devices[0] -notmatch '^([A-Za-z0-9._:-]+)\s+device\s*$'){Write-Warning 'Need one online Android device or emulator only. No device changes.';return}
 $script:serial=$Matches[1]
}
# Chỉ tạo reverse cho cổng còn trống, không thay rule do công cụ khác quản lý.
function Connect-Device([bool]$configure) {
 Get-Device
 if(!$serial){return $false}
 foreach($p in 3396,8136){
   $entry=@(& $adbc -s $serial reverse --list|Where-Object {$_ -match "\s+tcp:$p\s+"})
   if($entry.Count -gt 0 -and $entry[0] -notmatch "\s+tcp:$p\s+tcp:$p\s*$"){throw "ADB conflict at $p"}
   if(!$entry.Count){
    if(!$configure){Write-Warning 'Run START to link Android device';return $false}
    & $adbc -s $serial reverse --no-rebind "tcp:$p" "tcp:$p" | Out-Null
    if($LASTEXITCODE){throw 'ADB reverse failed'}
   }
 }
 $path=@(& $adbc -s $serial shell pm path $package |Where-Object {$_ -match '^package:'})
 if(!$path.Count -and $configure){
    & $adbc -s $serial install --no-streaming -t "$root\MedAI-Minh-R4.apk" |Out-Host
    if($LASTEXITCODE){throw 'Install failed. Keep existing apps and data.'}
    $path=@(& $adbc -s $serial shell pm path $package |Where-Object {$_ -match '^package:'})
 }
 $details=& $adbc -s $serial shell dumpsys package $package
 if($path.Count -ne 1 -or !($details -match 'versionCode=65\s')){Write-Warning 'R4 missing or wrong version. No replacement performed.';return $false}
 $apkPath=$path[0].Substring(8).Trim()
 if($apkPath -notmatch '^/data/app/[-a-zA-Z0-9+_/.=~]+\.apk$'){throw 'Unexpected APK path'}
 $apkSha=(& $adbc -s $serial shell sha256sum $apkPath) -split '\s+'
 if($apkSha[0] -ne (Get-ReleaseHash "$root\MedAI-Minh-R4.apk")){throw 'Different installed APK. No overwrite.'}
 Write-Host "Android $serial OK | $package | code 65 | reverse 3396 + 8136"
 if($Action -eq 'START'){& $adbc -s $serial shell am start -n "$package/com.example.frontend.MainActivity"|Out-Host}
 return $true
}
function Test-Stack {
 Confirm-Db
 foreach($url in @("$api/hello","$web/api/hello","$web/","$web/main.dart.js")){
  $req=[Net.HttpWebRequest]::Create($url)
  $req.Proxy=$null
  $req.AllowAutoRedirect=$false
  $req.Timeout=45000
  $res=$req.GetResponse()
  try{
   if([int]$res.StatusCode -ne 200){throw "Unexpected response $url"}
   $stream=$res.GetResponseStream()
   if($url.EndsWith('/hello')){
    $reader=New-Object IO.StreamReader($stream)
    if($reader.ReadToEnd() -notmatch 'Hello World'){throw "Failed $url"}
   }else{
    if($stream.ReadByte() -lt 0){throw "Empty resource $url"}
    $stream.CopyTo([IO.Stream]::Null)
   }
  }finally{$res.Dispose()}
 }
 Invoke-R4 exec -T api node check.cjs |Out-Host
 Write-Host "MedAI Minh R4 | $project | $DbName | API $api | Admin $web/"
}
$lock=New-Object Threading.Mutex($false,'Local\MedAINhom13Release4')
try{
 try{$held=$lock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
 if(!$held){throw 'Another launcher is running'}
 if($Action -ne 'STOP'){Test-Package}
 if(!(Test-Path "$state\project")){
  if($Action -ne 'SETUP' -or (Test-Path $state)){throw 'Run SETUP in a new folder. Keep incomplete data for review.'}
  Test-Ports
  if((Get-PSDrive -Name $root.Substring(0,1)).Free -lt 1GB){throw 'Need at least 1 GiB free after extraction'}
  $ids=Get-Content "$root\images.json" -Raw|ConvertFrom-Json
  foreach($im in $ids.PSObject.Properties){
    $local=docker image ls -q --no-trunc $im.Name
    if($LASTEXITCODE -or ($local -and $local -ne $im.Value)){throw "Image tag already used $($im.Name)"}
  }
  docker image load -i "$root\images.tar" |Out-Host
  if($LASTEXITCODE){throw 'Image load failed'}
  Assert-Images
  Initialize-Demo
 }
 $project=Get-Content "$state\project" -Raw
 Test-Project
 if($Action -eq 'STOP'){
  # Giữ cả hai volume. Không chạm dịch vụ hoặc reverse cổng của bản demo khác.
  Invoke-R4 stop |Out-Host
  Write-Host "Stopped $project. Data retained."
 } else {
  Assert-Images
  if(!(Test-Path "$state\ready")){
    if($Action -ne 'SETUP'){throw 'Run SETUP first'}
    Test-Ports
    Invoke-R4 up -d --wait --pull never db|Out-Host
    New-Seed
  }
  if((Get-Content "$state\ready" -Raw) -ne $project){throw 'Initialization receipt mismatch'}
  foreach($v in 'pg','files'){
    $label=docker volume inspect --format '{{json .Labels}}' ($project+'_'+$v) |ConvertFrom-Json
    if($label.'com.docker.compose.project' -ne $project){throw 'Missing volume. Do not initialize over old data'}
  }
  if($Action -ne 'CHECK'){
   Test-Ports
   Invoke-R4 up -d --wait --pull never |Out-Host
  }
  Test-Stack
  $ok=Connect-Device ($Action -ne 'CHECK')
  if($Action -eq 'START' -and !$env:MEDAI_NO_BROWSER){Start-Process "$web/"}
  if(!$ok){Write-Warning 'Web ready. Android pending. Retry START with one online LDPlayer.';exit 2}
 }
}finally{if($held){$lock.ReleaseMutex()};$lock.Dispose()}
