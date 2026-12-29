$ErrorActionPreference='Stop'
$DbName='smart_healthcare_auth_test_20261229_204734'
$env:DB_NAME=$DbName
$env:SMART_HEALTHCARE_TEST_DATABASE=$DbName
$Utf=New-Object System.Text.UTF8Encoding($false)
function Get-RandomText([int]$n) {
 $rng=[Security.Cryptography.RandomNumberGenerator]::Create()
 try{$b=New-Object byte[] ($n*2);$rng.GetBytes($b);return ([BitConverter]::ToString($b).Replace('-','').ToLower()).Substring(0,$n)}finally{$rng.Dispose()}
}
function Write-Private([string]$file,[string]$value) {
 if(Test-Path -LiteralPath $file){throw 'Unexpected existing private file'}
 $stage=Join-Path $state ([guid]::NewGuid().ToString('N'))
 [IO.File]::WriteAllText($stage,$value,$Utf)
 Move-Item -LiteralPath $stage -Destination $file -ErrorAction Stop
}
function Initialize-Demo {
 if(Test-Path $accounts){throw 'Accounts already exist. Check installation folder.'}
 New-Item -Type Directory $state -ErrorAction Stop|Out-Null
 $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
 & icacls $state /inheritance:r /grant:r ("*"+$sid+':(OI)(CI)F') | Out-Null
 if($LASTEXITCODE){throw 'Use a local NTFS folder with private ACL support'}
 $prefix=Get-RandomText 10
 Write-Private $settings ("R4_DB="+(Get-RandomText 48)+"`nR4_SESSION="+(Get-RandomText 64)+"`n")
 $lines=foreach($u in 'AD1','BS1','BS2','BS3','BN1','BN2','BN3'){$u+' | r4'+$u.ToLower()+' | A9z'+(Get-RandomText 13)}
 Write-Private $accounts (($lines -join "`n")+"`n")
 Write-Private "$state\project" ('medair4'+$prefix)
}
function Invoke-R4 {
 $res=& docker compose --project-directory "$root" --env-file "$settings" -p "$project" -f "$root\compose.yaml" @args
 if($LASTEXITCODE){throw 'Compose failed. Do not remove existing data.'}
 return $res
}
function Confirm-Db {
 $actual=Invoke-R4 exec -T db psql -U postgres -d $DbName -Atc 'select current_database()'
 if($actual -ne $DbName){throw 'Wrong DB'}
 $history=Invoke-R4 exec -T db psql -U postgres -d $DbName -Atc 'select count(*) from medai_schema_history'
 if($history -ne '5'){throw 'Unexpected schema'}
}
function New-Seed {
 Confirm-Db
 $cnt=Invoke-R4 exec -T db psql -U postgres -d $DbName -Atc 'select count(*) from auth_account'
 if($cnt -ne '0'){throw 'Initialization interrupted. No further write allowed.'}
 Get-Content -LiteralPath $accounts -Raw | & docker compose --project-directory "$root" --env-file "$settings" -p "$project" -f "$root\compose.yaml" run --rm -T --no-deps api node seed.cjs
 if($LASTEXITCODE){throw 'Seed failed. Keep project and logs for inspection.'}
 Confirm-Db
 $counts=Invoke-R4 exec -T db psql -U postgres -d $DbName -Atc 'select (select count(*) from auth_account),(select count(*) from appointment),(select count(*) from visit_result_version)'
 if($counts -ne '7|9|3'){throw 'Seed verification failed'}
 Write-Private "$state\ready" $project
}
