New-Item -Path "C:\" -Name "SccmInstall" -ItemType "directory"  -ErrorAction SilentlyContinue

$Destination="C:\SccmInstall"

$fileName="SccmAgentInstallandCheckV3.ps1"    

$url = "https://example.abc.net/Download/$filename"  

$output = Join-Path -Path $Destination -ChildPath $FileName

Invoke-WebRequest -Uri $url -OutFile $output 

Set-Location -Path $Destination

powershell.exe -executionpolicy bypass -file .\SccmAgentInstallandCheckV3.ps1
