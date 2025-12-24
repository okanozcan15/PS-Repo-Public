New-Item -Path "C:\" -Name "SccmInstall" -ItemType "directory"  -ErrorAction SilentlyContinue

$Destination="C:\SccmInstall"

$fileName="SccmAgentInstallandCheckV3.ps1"    

$url = "https://intunefuncdotnet8.azurewebsites.net/api/DownloadBlobFile?code=omRfWwiml7Zec-O1pSXkuWnaoc57qedXOKbKuwodgQALAzFumZWOvw==&fileName=$filename"  

$output = Join-Path -Path $Destination -ChildPath $FileName

Invoke-WebRequest -Uri $url -OutFile $output 

Set-Location -Path $Destination

powershell.exe -executionpolicy bypass -file .\SccmAgentInstallandCheckV3.ps1


<#

New-Item -Path "C:\" -Name "SccmInstall" -ItemType "directory"  -ErrorAction SilentlyContinue

$Destination="C:\SccmInstall"

$fileName="SccmAgentInstallandCheckV3.txt"    

$url = "https://sccmwebapifiletransfer.trdomain.net/Download/$filename"

$output = Join-Path -Path $Destination -ChildPath $FileName

Set-Location -Path $Destination

Invoke-WebRequest -Uri $url -OutFile $output 
        
Rename-Item -Path $output -NewName  "SccmAgentInstallandCheckV3.ps1"   

powershell.exe -executionpolicy bypass -file .\SccmAgentInstallandCheckV3.ps1  


#>