param([ValidateSet('Menu','Check','Wizard','Install','Verify','Apply','Restore','Plan')][string]$Mode='Menu',[string]$Selection='ReBAR')
function Invoke-Settings {
param([ValidateSet('Plan','Apply','Restore')][string]$Action='Plan',[string]$Groups='ReBAR')
$ErrorActionPreference='Stop'
$lm=[Microsoft.Win32.Registry]::LocalMachine
$backupPath='SOFTWARE\AMD-ReBAR-Fix\GpuSettingsV2'
$control='SYSTEM\CurrentControlSet\Control'
$graphics="$control\GraphicsDrivers"
$selected=$Groups.Split(',')
$allowed='ReBAR','Cache','Stutter','HAGS','MPO','TDR','FastStartup','GameDVR'
if($selected | Where-Object {$_ -notin $allowed}){throw 'Unknown group'}
if(![Environment]::Is64BitProcess -or [Environment]::OSVersion.Version.Build -ge 22000){throw 'Windows 10 x64 required'}
$back=$lm.OpenSubKey($backupPath)
if($Action -eq 'Restore'){
 if(!$back){throw 'No saved settings'}
 $selected=$back.GetValue('Groups').Split(',')
}
if($Action -eq 'Apply' -and $back){throw 'Restore the existing GPU settings snapshot first.'}
$identity='Windows'
if($selected | Where-Object {$_ -in 'ReBAR','Cache','Stutter'}){
 $cards=@(Get-PnpDevice -Class Display -PresentOnly | Where-Object InstanceId -like 'PCI*VEN_1002*')
 if($cards.Count -ne 1){throw 'Select driver tweaks only with one present AMD display adapter.'}
 $gpu=$cards[0]
 $slot=(Get-PnpDeviceProperty -InstanceId $gpu.InstanceId -KeyName DEVPKEY_Device_Driver).Data
 if($slot -notmatch '^\{4d36e968-e325-11ce-bfc1-08002be10318\}\\[0-9]{4}$'){throw 'Invalid slot'}
 $amd="$control\Class\$slot"
 $key=$lm.OpenSubKey($amd)
 if($key.GetValue('ProviderName') -notlike '*Advanced Micro Devices*'){throw 'Unverified AMD provider'}
 $identity=$gpu.InstanceId+'|'+$slot
 $key.Close()
}
function Setting($group,$path,$name,$target){
 if($group -notin $selected){return}
 $k=$lm.OpenSubKey($path)
 if(!$k -and $group -notin 'MPO','GameDVR'){throw "Missing key $path"}
 $old='absent'
 if($k -and $k.GetValueNames() -contains $name){
   if($k.GetValueKind($name) -ne 'DWord'){throw "Unexpected type for $name"}
   $old=[string]$k.GetValue($name)
 }
 if($k){$k.Close()}
 [pscustomobject]@{Group=$group;Path=$path;Name=$name;Original=$old;Value=[string]$target}
}
$items=@(
 foreach($n in 'KMD_EnableReBarForLegacyASIC','KMD_RebarControlMode','KMD_RebarControlSupport'){Setting ReBAR $amd $n 1}
 Setting Cache $amd ShaderCache 2
 Setting Stutter $amd StutterMode 0
 Setting HAGS $graphics HwSchMode 2
 Setting MPO 'SOFTWARE\Microsoft\Windows\Dwm' OverlayTestMode 5
 Setting FastStartup "$control\Session Manager\Power" HiberbootEnabled 0
 Setting GameDVR 'SOFTWARE\Policies\Microsoft\Windows\GameDVR' AllowGameDVR 0
 Setting TDR $graphics TdrDelay 10
 Setting TDR $graphics TdrDdiDelay 10
)
if(!$items.Count){throw 'No settings selected'}
if($Action -eq 'Plan'){$items | Format-Table Group,Name,Original,Value;return}
if($Action -eq 'Apply'){
 $back=$lm.CreateSubKey($backupPath)
 $back.SetValue('Groups',($selected -join ','))
 $back.SetValue('Identity',$identity)
 foreach($i in $items){$back.SetValue($i.Name,$i.Original)}
 $back.Flush()
}else{
 if($identity -ne $back.GetValue('Identity')){throw 'GPU or driver slot changed. Backup retained.'}
 foreach($i in $items){
  $i.Value=$back.GetValue($i.Name)
  if($null -eq $i.Value){throw 'Incomplete snapshot'}
  if($i.Value -ne 'absent'){$null=[int]$i.Value}
 }
}
function Write-Settings($field){
 foreach($i in $items){
  $k=$lm.OpenSubKey($i.Path,$true)
  try {
   $v=$i.$field
   if(!$k -and $v -eq 'absent'){continue}
   if(!$k){$k=$lm.CreateSubKey($i.Path)}
   if($v -eq 'absent'){$k.DeleteValue($i.Name,$false)}
   else{$k.SetValue($i.Name,[int]$v,[Microsoft.Win32.RegistryValueKind]::DWord)}
   $k.Flush()
   if([string]$k.GetValue($i.Name,'absent') -ne $v){throw "Verification failed for $($i.Name)"}
  }finally{if($k){$k.Close()}}
 }
}
try{Write-Settings Value}catch{
 $failure=$_
 Write-Settings Original
 throw "Write failed. Prior values restored. Backup retained. $failure"
}
$back.Close()
if($Action -eq 'Restore'){$lm.DeleteSubKey($backupPath)}
"GPU settings $Action complete. Restart Windows and check again."

}
function Invoke-Filter {
param([ValidateSet('Check','Wizard','Install','Verify')][string]$Action='Check')
$ErrorActionPreference='Stop'
$Folder=Join-Path $PSScriptRoot Driver
$newHashes=@{
 'amdkmpfd.inf'='013bdf0ddd59b9e14baea8a4b598b080f80acfaa91dcf59e9485cd4d6b4af0e5'
 'amdkmpfd.cat'='259049bacedac8880fb1817dc067ad04cad2eff7a814020c7773d6261b531b7e'
 'amdkmpfd.sys'='b3fbc91665cc3242ab67dfed1579969c16c8296bcf79f42d0fcab1ac678a3752'
}
function Confirm-Package([string]$dir){
 if(!$dir){throw 'Select the folder containing the three original AMD files.'}
 $base=Get-Item -LiteralPath $dir
 if(!$base.PSIsContainer -or $base.FullName.StartsWith([string][char]92) -or ($base.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Use an ordinary local folder.'}
 $expected=$newHashes
 foreach($name in $expected.Keys){
  $f=Get-Item -LiteralPath (Join-Path $base.FullName $name)
  if(($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -gt 1MB -or (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -ne $expected[$name]){throw "Unexpected package file: $name"}
 }
 $sig=Get-AuthenticodeSignature -LiteralPath (Join-Path $base.FullName 'amdkmpfd.cat')
 if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.GetNameInfo('SimpleName',$false) -ne 'Microsoft Windows Hardware Compatibility Publisher'){throw 'Catalog trust verification failed'}
 return $base.FullName
}
function Get-Decision($attached,$running,$large,$existing,$compatible){
 if($attached -and $running){return 'Already attached and running. No installation required.'}
 if($large){return 'A large BAR is already allocated. Leave the PCI driver unchanged.'}
 if($attached -or $running -or $existing){return 'Existing filter or pending change detected. Restart and check again. No replacement.'}
 if(!$compatible){return 'Unsupported or ambiguous root bus, GPU or memory configuration. No changes.'}
 return 'Eligible'
}

function Get-BarRanges {
param([switch]$RangesOnly)
$ErrorActionPreference = 'Stop'
$gpus=@(Get-PnpDevice -Class Display -PresentOnly | Where-Object InstanceId -like 'PCI*VEN_1002*')
if(!$gpus.Count){throw 'No active AMD display adapter'}
foreach ($gpu in $gpus) {
  $id=$gpu.InstanceId
  $pdo=(Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_PDOName).Data
  if(!$RangesOnly){"$($gpu.FriendlyName) $pdo"}
  $key='HKLM/HARDWARE/RESOURCEMAP/PnP Manager/PnpManager'.Replace([char]47,[char]92)
  $line=(& reg.exe query $key /v "$pdo.Translated") -join ' '
  if($LASTEXITCODE -or $line -notmatch 'REG_RESOURCE_LIST +([0-9A-Fa-f]+)'){throw 'PCI resource list unavailable'}
  [byte[]]$b=foreach($pair in [regex]::Matches($Matches[1],'..')){[Convert]::ToByte($pair.Value,16)}
  if (!$b -or $b.Length -lt 20 -or [BitConverter]::ToUInt32($b,0) -ne 1 -or ![Environment]::Is64BitProcess) {throw 'Expected one x64 translated resource list'}
  $count=[BitConverter]::ToUInt32($b,16)
  if (20+20*$count -gt $b.Length) {throw 'Incomplete descriptors'}
  for($i=0;$i -lt $count;$i++){
    $pos=20+20*$i
    $kind=$b[$pos]
    if ($kind -notin 3,7){continue}
    $flags=[BitConverter]::ToUInt16($b,$pos+2)
    $start=[BitConverter]::ToUInt64($b,$pos+4)
    $size=[uint64][BitConverter]::ToUInt32($b,$pos+12)
    if ($kind -eq 7){
      $shift=switch ($flags -band 0xe00){512 {8} 1024 {16} 2048 {32} default {throw 'Unknown length encoding'}}
      $size=$size -shl $shift
    }
    if($RangesOnly){[pscustomobject]@{Id=$id;Bytes=$size};continue}
    '0x{0:X} - 0x{1:X}  {2} MiB' -f $start,($start+$size-1),($size/1MB)
  }
  if($RangesOnly){continue}
  for($i=0;$i -lt 10 -and $id;$i++){
    $stack=(Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Stack -ErrorAction SilentlyContinue).Data
    if($stack -like '*amdkmpfd*'){"amdkmpfd attached at $id";break}
    $id=(Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Parent -ErrorAction SilentlyContinue).Data
  }
}
if(!$RangesOnly){Get-Service amdkmpfd -ErrorAction SilentlyContinue}

}
if($Action -eq 'Verify'){Confirm-Package $Folder;return}
$os=Get-CimInstance Win32_OperatingSystem
if(![Environment]::Is64BitProcess -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $os.ProductType -ne 1 -or [int]$os.BuildNumber -notin (19041..19045)){throw 'This installer targets Windows 10 x64 client builds 19041-19045.'}
$cards=@(Get-PnpDevice -Class Display -PresentOnly | Where-Object InstanceId -like 'PCI*VEN_1002*')
if($cards.Count -ne 1){throw 'Requires one present AMD display adapter.'}
$card=$cards[0]
$roots=@(Get-PnpDevice -PresentOnly | Where-Object InstanceId -match '^ACPI\\PNP0A0[38]\\')
$id=$card.InstanceId
$root=$null
for($i=0;$id -and $i -lt 16;$i++){
 if($id -in $roots.InstanceId){$root=$id;break}
 $id=(Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Parent).Data
}
if(!$root){throw 'No matching PCI root on the AMD adapter parent chain.'}
function RootValue($n){(Get-PnpDeviceProperty -InstanceId $root -KeyName "DEVPKEY_Device_$n").Data}
$stack=RootValue Stack
$filters=RootValue LowerFilters
$inf=RootValue DriverInfPath
$service=Get-Service amdkmpfd -ErrorAction SilentlyContinue
$attached=[bool]($stack -like '*\amdkmpfd')
$running=$service.Status -eq 'Running'
$existing=$null -ne $service -or [bool]$filters -or (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Services\amdkmpfd') -or (Test-Path "$env:windir/System32/drivers/amdkmpfd.sys")
$ranges=@(Get-BarRanges -RangesOnly | Where-Object Id -eq $card.InstanceId)
$max=($ranges | Measure-Object Bytes -Maximum).Maximum
$compatible=$roots.Count -eq 1 -and $inf -eq 'machine.inf' -and $card.Status -eq 'OK' -and $roots[0].Status -eq 'OK' -and $card.FriendlyName -match 'Radeon.*RX [5679][0-9]{3}' -and $max -eq 256MB
"$($card.FriendlyName) | largest PCI memory range $($max/1MB) MiB"
"Root $root | $inf | filter attached $attached | running $running"
$decision=Get-Decision $attached $running ($max -gt 256MB) $existing $compatible
$decision
if($decision -ne 'Eligible'){return}
$Folder=Confirm-Package $Folder
$version=(Select-String -LiteralPath "$Folder/amdkmpfd.inf" -Pattern '^DriverVer=').Line
"Verified AMD $version at $Folder" 
if($Action -eq 'Check'){return}
if($Action -eq 'Wizard'){
 'A 256 MiB range alone does not establish the cause. Verify BIOS ReBAR, Above 4G decoding and a compatible discrete GPU first.'
 'This is a boot-start PCI bus driver. Save work and have recovery media and your BitLocker key available. Windows may decline the package.'
 if((Read-Host 'Type INSTALL to request a restore point and Windows driver installation') -cne 'INSTALL'){return}
 $argsLine='-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" Install'
 $child=Start-Process "$PSHOME/powershell.exe" -ArgumentList $argsLine -Verb RunAs -Wait -PassThru
 if($child.ExitCode){throw "Installation stopped ($($child.ExitCode)). Check System Protection and Windows INF/setupapi.dev.log."}
 'Check the result above or in Windows INF/setupapi.dev.log. Restart manually and run PCI-Filter.bat again.'
 return
}
$principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if(!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Elevation required'}
$label='AMD-Fix PCI '+[guid]::NewGuid().ToString('N').Substring(0,10)
try{
 Checkpoint-Computer -Description $label -RestorePointType DEVICE_DRIVER_INSTALL
 if(!(Get-ComputerRestorePoint | Where-Object Description -eq $label)){throw 'A new restore point could not be confirmed. Check System Protection and the Windows restore-point frequency limit.'}
 $Folder=Confirm-Package $Folder
 & "$env:windir/System32/pnputil.exe" /add-driver (Join-Path $Folder amdkmpfd.inf) /install
 $rc=$LASTEXITCODE
 if($rc -notin 0,3010){throw "PnPUtil returned $rc"}
 "Windows accepted the request. Restore point: $label. Restart and verify the actual stack and BAR."
}finally{[void](Read-Host 'Press Enter to close')}

}
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
function RegistryAction($mode,$groups){
 $argsList="-NoProfile -ExecutionPolicy Bypass -File ""$PSCommandPath"" $mode $groups"
 $proc=Start-Process "$PSHOME\powershell.exe" -ArgumentList $argsList -Verb RunAs -Wait -PassThru
 if($proc.ExitCode){throw 'Registry operation failed or cancelled. Check the snapshot before retrying.'}
 'Restart to pick up the restored or updated settings.'
}

if($Mode -in 'Plan','Apply','Restore'){Invoke-Settings $Mode $Selection;return}
if($Mode -ne 'Menu'){Invoke-Filter $Mode;return}
$all='ReBAR,Cache,Stutter,HAGS,MPO,FastStartup,GameDVR,TDR'
function Set-Options($groups){
 Invoke-Settings Plan $groups
 'FastStartup disables hybrid shutdown. GameDVR disables recording.'
 if($groups.Split(',') -contains 'TDR'){'TDR extends recovery timeouts to 10 seconds. For driver debugging only.'}
 'Type APPLY to back up and write these values. Enter skips registry changes.'
 if((Read-Host) -ceq 'APPLY'){RegistryAction Apply $groups}
}
while($true){
 'AMD ReBAR Fix | Windows 10 x64'
 '1  Full setup: check/install PCI filter and preview all 11 registry changes'
 'B  Check only       P  Filter only      5  Selected registry groups'
 '6  Restore registry snapshot            Q  Quit'
 try{
  $choice=Read-Host 'Choice'
  if(!$choice){return}
  switch($choice){
   '1' {Invoke-Filter Wizard; Set-Options $all}
   'B' {Invoke-Filter Check}
   'P' {Invoke-Filter Wizard}
   '5' {
    "Enter comma-separated groups: $all"
    $s=(Read-Host).Replace(' ','')
    if($s){Set-Options $s}
   }
   '6' {
    'Type RESTORE to restore the saved registry values'
    if((Read-Host) -ceq 'RESTORE'){RegistryAction Restore ''}
   }
   'Q' {return}
  }
 }catch{Write-Warning $_}
}
