#get script location--------------------------------------------------------------
if ($MyInvocation.MyCommand.CommandType -eq "ExternalScript")
{ 
    $ScriptPath = Split-Path -Parent -Path $MyInvocation.MyCommand.Definition 
}

else
{ 
    $ScriptPath = Split-Path -Parent -Path ([Environment]::GetCommandLineArgs()[0])

    if (!$ScriptPath)
    { 
        $ScriptPath = "." 
    }
}

#$global:mydir="C:\SccmInstall"
$global:mydir = $ScriptPath

#clear old log file if exists
Remove-Item -Path $mydir\*.txt -Force -ErrorAction SilentlyContinue
Remove-Item -Path $mydir\*.log -Force -ErrorAction SilentlyContinue

#get computer name 
$global:hostnameInfo = Get-WmiObject Win32_ComputerSystem 
$computername = $hostnameInfo.Name
if ($hostnameInfo.PartOfDomain)
{    
    $computername = $hostnameInfo.Name +"." + $hostnameInfo.Domain 
}

$global:logfile = $mydir +"\"+ $hostnameInfo.Name + "_sccmagent.txt" 
$global:ccmsetuplogFile=$hostnameInfo.Name + "_ccmsetup.log"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 

function write-log {
    param ([string]$message)
               
    $date = "{0:MM/dd/yyyy HH:mm:ss}" -f (get-date)
    "$($Message);$($date)" | Out-File $logfile -Encoding utf8 -Append
    Write-Host $message -ForegroundColor Yellow
         
}
#----------------------------DOWNLOAD FILE------------------------------------
function download-file {
    param(
    
        [Parameter(Mandatory = $true)]
        [string]$file,
        [string]$url= "https://intunefuncdotnet8.azurewebsites.net/api/DownloadBlobFile?code=omRfWwiml7Zec-O1pSXkuWnaoc57qedXOKbKuwodgQALAzFumZWOvw==&fileName="
        
        )  
    $Url = $url + $file

    $downloadPath = Join-Path -Path  $mydir -ChildPath $file
    
    if (Test-Path -Path $downloadPath) {
        
        if ($file -eq "ccmsetup.exe"){
            return $true 
            
            
        }
        else{
            Remove-Item -Path $downloadPath -Force -ErrorAction SilentlyContinue
        }
    }
    else{
        
        try {
            Add-Type -AssemblyName System.Net.Http
        
            # Create HttpClient with timeout of 10 minutes
            $handler = New-Object System.Net.Http.HttpClientHandler
            $client = New-Object System.Net.Http.HttpClient($handler)
            $client.Timeout = [System.TimeSpan]::FromMinutes(10)
        
            # Get response and check status
            $response = $client.GetAsync($Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result
            $response.EnsureSuccessStatusCode()
        
        
            # Create file and stream content
            $fileStream = [System.IO.File]::Create($downloadPath)
            $response.Content.CopyToAsync($fileStream).Wait()
            $fileStream.FlushAsync()
        
            $fileStream.Close()
        
            $actualSize = (Get-Item $downloadPath).Length
            write-log -message ("Download : Completed. {0} file size: {1}" -f $fileName,$actualSize) 
        
        
            return $true
        }
        catch {
            write-log -message ("Download : FAILED. {0} could not be downloaded. " -f $_) 
            return $false
        }
        finally {
        
            $client.Dispose()
        
        }

     }
    
}
#-----------------------------UPLOAD FILE------------------------------------
function upload-file {

    param(
    
    [Parameter(Mandatory = $true)]
    [string]$file)       

    $url = "https://intunefuncdotnet8.azurewebsites.net/api/UploadBlobLogFile?code=71VzcSOM3yIqnsaqBjTA72SeOKRCDrHx_L-bsfLcTiwFAzFu8JjtvQ%3D%3D"


    $fileuploadPath = Join-Path -Path  $mydir -ChildPath $file

    $FilePath = Get-ChildItem -Path $fileuploadPath -File 
    $boundary = [System.Guid]::NewGuid().ToString()
    $CODEPAGE = "iso-8859-1" # alternatives are ASCII, UTF-8 
    $enc = [System.Text.Encoding]::GetEncoding($CODEPAGE)
    
    $importConfigFileEnc= $enc.GetString([System.IO.File]::ReadAllBytes($FilePath))
    $LF = "`r`n"
    $bodyLines = (
            "--$boundary",
            "Content-Disposition: form-data; name=`"file`"; filename=`"$($FilePath.Name)`"",
            "Content-Type: text/plain$LF",
            $importConfigFileEnc,
            "--$boundary--$LF"
        ) -join $LF

    Invoke-RestMethod -Uri $url -Method Post -ContentType "multipart/form-data; boundary=`"$boundary`"" -Body $bodyLines           


}

#----------------------------READ LOG------------------------------------
Function Read-CMLogfile(
    [Parameter(Mandatory = $true)][array]$path,
    [Parameter(Mandatory=$true)][String]$SearchString,
    [datetime]$StartTime = [datetime]::MinValue,
    [bool]$searchByTime=$false
    
) {
    
    $returndata = $false
          
    if (Test-Path -Path $path) {
                    
        $cmlogformat = $false
        $cmslimlogformat = $false
        # Use .Net function instead of Get-Content, much faster.
        $file = [System.io.File]::Open($path, 'Open', 'Read', 'ReadWrite')
        $reader = New-Object System.IO.StreamReader($file)
        [string]$LogFileRaw = $reader.ReadToEnd()
        $reader.Close()
        $file.Close()
    
        $pattern = "LOG\[(.*?)\]LOG(.*?)time(.*?)date"
        $patternslim = '\$\$\<(.*?)\>\<thread='
        
     
        if (([Regex]::Match($LogFileRaw, $pattern)).Success -eq $true) { $cmlogformat = $true }
        elseif (([Regex]::Match($LogFileRaw, $patternslim)).Success -eq $true) { $cmslimlogformat = $true }

        $Matches = $null
        If ($cmlogformat) {
                            
            # Split each Logentry into an array since each entry can span over multiple lines
            $logarray = $LogFileRaw -split "<!"

            :loop for ($i=($logarray.Count - 1);$i -ge 0; $i--) {
               
               
               
                If ($logarray[$i].Length -gt 10) {            
                    # split Log text and meta data values
                    $metadata = $logarray[$i] -split "><"
                                 
                    if ($logarray[$i] -match 'time=\"(?<Time>.+)(?<TZAdjust>[+|-])(?<TZOffset>\d{2,3})\"\s+date=\"(?<Date>\d{2}-\d{2}-\d{4})\"') {
                        # Extract the matched date value from the regular expression match object
                         try{
                             $date=[datetime]::ParseExact($("$($matches.date) $($matches.time)"),"MM-dd-yyyy HH:mm:ss.fff", $null) 
                             if ($searchByTime -eq $false){
                                If ($date -lt $StartTime) {
                                    break loop
                                }
                            } 
                        }
                        catch{
                        } 
                                
                    } 
                
                    # Clean up Log text by stripping the start and end of each entry
                    $logtext = ($metadata[0]).Substring(0, ($metadata[0]).Length - 6).Substring(5)
                    
                    if ($SearchString -eq "Raising event" ) {
                                    
                       $pattern = '\bHRESULT\s*=\s*"0x[0-9a-fA-F]{8}\"\;'
                        if ($logtext -match $pattern) {
                                        
                            if ($Matches[0] -like "*0x00000000*") {
                                $returndata = $true
                            }
                        }
                                      
                    }
                    else {
                        If ($logtext -match $SearchString) {
                            #Write-Output $LogData[$i]
                            $returndata = $true
                            break                   
                       
                        }
                                    
                    }        
                            
                }
            
            }
                 
        }
             
    }
    if ( $returndata -eq $true){
        if ($searchByTime -eq $true){
            return $date
        }
        else {
            return $true
        }
    }
    else{
        return $false
    }
}

#--------------------CERTIFICATE CHECK---------------------------------------- 
function Check-Certificate {  
    
   

    $domain=$hostnameInfo.Domain
      
      
    $rootca = $false
    $certstore = new-object system.security.cryptography.x509certificates.x509Store('Root', 'LocalMachine')
    $certstore.Open('ReadWrite')
    foreach ($certreq in $certstore.Certificates) {
             
        if ($certreq.SubjectName.Name-eq "CN=TRDOMAIN ROOT CA") {
            $rootca = $true
            break
            }
   }
         
    if ($rootca -eq $false) {
        $result=download-file -file "root-ca.cer"
        if ($result -eq $true) {
            $certstore.Add($mydir + "\root-ca.cer") 
               
            }
      }
    
    $certstore.close()
      
    $intermediateca = $false
    $certstore = new-object system.security.cryptography.x509certificates.x509Store('CA', 'LocalMachine')
    $certstore.Open('ReadWrite')
    foreach ($certreq in $certstore.Certificates) {
        if ($certreq.SubjectName.Name -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net") {
            $intermediateca = $true
            break
        }
    }


    if ($intermediateca -eq $false) {
        $result=download-file -file "intermediateca.cer"
        if ($result -eq $true) {
            $certstore.Add($mydir + "\intermediateca.cer") 
        }
                
        }
    
    $certstore.close() 

    $certifcates = Get-ChildItem Cert:\LocalMachine\My  -ErrorAction SilentlyContinue| Where-Object { $_.EnhancedKeyUsageList -like "*1.3.6.1.5.5.7.3.2*" -and $_.Issuer -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net"}

    if (($certifcates | Measure-Object).Count -eq 0 -and $domain -eq "trdomain.net"){
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 
   
        $isAccessible = Invoke-WebRequest -Uri "https://certenroll.trdomain.net" -UseBasicParsing -DisableKeepAlive -ErrorAction SilentlyContinue 2>&1>$null
       
        if ($isAccessible.StatusCode -eq 200){
            
            Get-Certificate -template 1.3.6.1.4.1.311.21.8.1425198.11496361.4933270.2312398.13260458.46.5357106.10110777  -Url "https://certenroll.trdomain.net/ADPolicyProvider_CEP_Kerberos/service.svc/CEP" -SubjectName "CN=$($env:COMPUTERNAME)"  -CertStoreLocation "cert:\LocalMachine\My" -ErrorAction SilentlyContinue
               
        }    
           
    }

    $certifcates =Get-ChildItem Cert:\LocalMachine\My  -ErrorAction SilentlyContinue| Where-Object { $_.EnhancedKeyUsageList -like "*1.3.6.1.5.5.7.3.2*" -and $_.Issuer -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net"}    
    

    Get-ChildItem  -Path $mydir -File | where {$_.Name -like "*.cer"} | Remove-Item -ErrorAction SilentlyContinue
    if (($certifcates | Measure-Object).Count -gt 0){

        return $true

    }
    else{
        
        return $false

    }
         

}

#--------------------Mp CHECK -------------------------------
function Check-MPAccess{
    
    $domain=$hostnameInfo.Domain  
    
    $mplist =[ordered] @{
        mp_ank  = "SVPDBS004YE4202.trdomain.net"
        mp_ryl  = "SVPAPP004RU0802.royal.flight"
        mp_ru   = "SVPAPP004RU0702.rudomain.net"
        mp_pl   = "SVPAPP004PL0302.trdomain.net"
        mp_ist  = "SVPAPP004TR1901.trdomain.net"
        mp_ank2 ="SVPAPP004YE4202.trdomain.net"
        
        
    }
    $accessibleMP=$null
    $accessibleMPs =@()
    foreach ($mp in $mpList.Values){
    
        $traceroute=Test-NetConnection -ComputerName $mp  -InformationLevel "Detailed" -ErrorAction SilentlyContinue  
        if ($traceroute.PingSucceeded -eq "True") {
        
            
            $accessibleMPs+=$traceroute 
        }             
    }

  

    if ($accessibleMPs.Count -gt 0){
    
        $enk=  $accessibleMPs[0] | Select -ExpandProperty PingReplyDetails | Select -ExpandProperty  RoundtripTime
        #$accessibleMP =  $accessibleMPs[0].ComputerName

        foreach ($mp in $accessibleMPs){
             
             if (($hostnameInfo.PartOfDomain) -and ($domain -ne "azuretrdomain.net")){
                $mpDNSSuffix = ($mp.ComputerName).Substring(($mp.Computername).IndexOf(".") + 1)
                if ($mpDNSSuffix -eq $domain ) {   
                    $accessibleMP= $mp.ComputerName
                    break    
                }
            }
            else{

                $temp  =  $mp | Select -ExpandProperty PingReplyDetails | Select -ExpandProperty  RoundtripTime
                if ($enk -gt  $temp ) {
        
                    $enk = $temp
                    $accessibleMP=  $mp.ComputerName
        
                }  

            }
    
        }
                        
    }  
    return $accessibleMP
}

#-----------------INSTALL SCCM AGENT---------------------------------------------
function create-installargument {
  
    $domain=$hostnameInfo.Domain

    $returnMP = Check-MPAccess
 
    $certifcateStatus= Check-Certificate
  
    $cmgurl = "https://ODEONTECHCMG.TRDOMAIN.NET/CCM_Proxy_MutualAuth/72057594037948320"

    $cmg="ODEONTECHCMG.TRDOMAIN.NET/CCM_Proxy_MutualAuth/72057594037948320"  

    if ($returnMP -ne $null){
        $mpDNSSuffix = $returnMP.Substring($returnMP.IndexOf(".") + 1)
    }
    
    $isStarted = $false
          
    # joined trdomain and has communication with a mp and valid certificates
    if (($returnMP -ne $null) -and ($domain -eq "trdomain.net") -and ($certifcateStatus -eq $true) -and ($isStarted -eq $false)) {
    
        $isStarted = $true
        $mpurl = "https://" + $returnMP   
        return "/nocrlcheck /UsePKICert  /AllowMetered /mp:$($mpurl) SMSSITECODE=PRI SMSMP=$($mpurl)"
                
    }

    #joined rudomin or royal and has communication with a mp
    if ( ($returnMP -ne $null) -and ($domain -eq "rudomain.net" -or $domain -eq "royal.flight") -and ($isStarted -eq $false)) {
    
        $isStarted = $true
        $mpurl = "http://" + $returnMP   
        return "/nocrlcheck /AllowMetered  /mp:$($mpurl) SMSSITECODE=PRI DNSSUFFIX=$($domain) SMSMP=$($returnMP)"

    }

    
    
    #WG or Azuretrdomain client has communication with any mp
    if (($returnMP -ne $null) -and ($isStarted -eq $false)){
        
        if ($certifcateStatus -eq $false -and ($mpDNSSuffix -eq "rudomain.net" -or $mpDNSSuffix -eq "royal.flight")){
            
            $isStarted = $true 
            $mpurl = "http://" + $returnMP   
            return "/nocrlcheck /AllowMetered  /mp:$($mpurl) SMSSITECODE=PRI DNSSUFFIX=$($domain) SMSMP=$($returnMP)"
        }

         
        if ($certifcateStatus -eq $true -and $isStarted -eq $false){
            
            $isStarted = $true
            $mpurl = "https://" + $returnMP    
            return "/nocrlcheck /UsePKICert  /AllowMetered /mp:$($mpurl) SMSSITECODE=PRI SMSMP=$($mpurl)"
        
         }
        
    }
    
    #do not match with any option
    if ($isStarted -eq $false){
        
        $downloadResult= download-file  -file "token.txt" | Out-Null
        $tokenFilePath = Join-Path -Path $mydir -ChildPath "token.txt" 
        
        if (Test-Path -Path $tokenFilePath){

            $bulktoken = Get-Content -Path $mydir\token.txt
            return "/nocrlcheck /AllowMetered /mp:$($cmgurl) CCMHOSTNAME=$($cmg) SMSSITECODE=PRI SMSMP=$($cmgurl) CCMALWAYSINF=1 /regtoken:$($bulktoken)"
    
        }
        else
        {
             write-log -message "Sccm Agent INSTALL : FAILED. token file could not be found. Please contact to Sccm Team"
             exit 1
        
        }

    }
   
            
}

#-----------------------------------------INSTALL AGENT---------------------------------------------
Function Test-CCMSetup1 {
    New-PSDrive -PSProvider Registry -Name HKU -Root HKEY_USERS -ErrorAction SilentlyContinue | Out-Null
    $correctValue = '%USERPROFILE%\AppData\Roaming'
    $currentValue = (Get-Item 'HKU:\S-1-5-18\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders\').GetValue('AppData', $null, 'DoNotExpandEnvironmentNames')

    # Only fix if the value is wrong
    if ($currentValue -ne $correctValue) { Set-ItemProperty -Path  'HKU:\S-1-5-18\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders\' -Name 'AppData' -Value $correctValue }
    
   &{mofcomp "C:\Program Files\Microsoft Policy Platform\ExtendedStatus.mof"} *> $null
     
}

function install-agent {

    [CmdletBinding()]
    param (
        [ValidateSet('Install', 'Uninstall')]
        [System.String]$Action = 'Install'   
    )
    
    $ccmsetupFilePath = Join-Path -Path $mydir -ChildPath "ccmsetup.exe"
    
    if ($Action -eq 'Install') {
     
        $parameters = create-installargument
          
    }
     
    if ($Action -eq 'Uninstall') {
     
        $parameters= "/uninstall"
    }

    $downloadResult=$true
    
    if (!(Test-Path -Path $ccmsetupFilePath)) {
       
        $downloadResult=download-file -file "ccmsetup.exe" 
       
    }
    
   #-------agent install---------------------------------------------
  
    if ($downloadResult -eq $true){
        
        Test-CCMSetup1
        
        Remove-Item -Path "C:\Windows\ccmsetup\Logs\ccmsetup.log" -Force -ErrorAction SilentlyContinue 2>&1>$null
           
        write-log -message ("Sccm Agent {0} : STARTED. Parameter : {1}" -f $action,$parameters)
            
            
           
        try{
            
            Start-Process -FilePath $mydir\ccmsetup.exe -ArgumentList $parameters -wait -ErrorAction Stop

        }
        catch [System.InvalidOperationException] {  
            Start-Sleep 5
            Remove-Item -Path $mydir\ccmsetup.exe -Force #-ErrorAction SilentlyContinue    
            download-file  -url "https://sccmwebapifiletransfer.trdomain.net/Download/" -file "ccmsetup.exe" | Out-Null

            if (!(Test-Path -Path $ccmsetupFilePath)) {

                write-log -message ("Sccm Agent {0} : FAILED. ccmsetup.exe file cannot be downloaded.Please contact to Sccm Team" -f $action)
                exit 1

            }

            try {
                Start-Process -FilePath $mydir\ccmsetup.exe -ArgumentList $parameters -wait -ErrorAction SilentlyContinue
            }
            catch {
                write-log -message ("Sccm Agent {0} : FAILED. ccmsetup.exe file cannot be executed.Please contact to Sccm Team" -f $action)
                exit 1
            }         
        }
           
        $launched = $false
        $counter=0    
        # wait until ccmsetup is finished
        do {
            Start-Sleep -seconds 5
            $counter+=1
            $ccmsetupProcess=Get-Process "ccmsetup" -ErrorAction SilentlyContinue | Measure-Object
        
            if (  ($ccmsetupProcess.Count -eq 0) -or ($counter -gt 200 )) {
                
                $launched = $true
                    
            }
            else { 
                $launched = $false 
            }
        } while ($launched -eq $false)

        write-log -message ("Sccm Agent {0} : Duration {1} x 5 seconds" -f $action,$counter)
            
        if ($counter -ge 195){
            try {
                Get-Process ccmsetup | Stop-Process -Force 
            }
            catch {
                Invoke-Command -ScriptBlock {taskkill /f /im ccmsetup.exe /t} -ErrorAction SilentlyContinue
                write-log -message ("Sccm Agent {0} : Timeout error" -f $action)   
            }
            
        }
   
    }
   
}

#------------------------------------------Check Register.pol file---------------------------------------------
function check-registrypol{

  #registry.pol file checking
  $trigger = "{00000000-0000-0000-0000-000000000113}"
  Invoke-WmiMethod -Namespace 'root\ccm' -Class 'sms_client' -Name TriggerSchedule -ArgumentList @($trigger) -ErrorAction SilentlyContinue | Out-Null
  Start-Sleep 15
  $MachineRegistryFile = "$($env:WinDir)\System32\GroupPolicy\Machine\registry.pol" 
  $wuhandler  = Read-CMLogfile -path C:\Windows\CCM\Logs\WUAHandler.log -SearchString "0x80004005"
  $wuhandler1 = Read-CMLogfile -path C:\Windows\CCM\Logs\WUAHandler.log -SearchString "0x87d00692"

 
  if ($wuhandler -eq $true -or $wuhandler1 -eq $true ){
    try { 
        if (Test-Path -Path $MachineRegistryFile) {
        Remove-Item $MachineRegistryFile -Force 
        write-Log -message "GPO Cache : Deleted the registry.pol file" 
        Invoke-Command -ScriptBlock {gpupdate.exe /force } -ErrorAction SilentlyContinue 2>&1>$null
        } 
    }
    catch {write-log -message "GPO Cache : Failed to remove the registry.pol file" }
   
    #check point : Microsoft-Windows-GroupPolicy/Operational  EventID 7000 -7007  / 7017 - 7299  / 1096

   }
    
}
#------------------------------------------HEALTY CHECK---------------------------------------------
function check-healty{


    $healtyStatus=$true
    $svcStatus=  Get-Service -name "CcmExec" -ErrorAction SilentlyContinue
    if ($svcStatus.Status -eq "Running"){
        try {
            $WMI = Get-WmiObject -Namespace root/ccm -Class SMS_Client -ErrorAction Stop 
        }
        catch {
            $healtyStatus=$false  
        }
    }
    else{
        try {
            Invoke-Command -ScriptBlock {taskkill /F /FI "SERVICES eq CcmExec"} -ErrorAction SilentlyContinue | Out-Null
            Start-Service -Name  "CcmExec" -ErrorAction Stop
            Start-Sleep 30
        }
        catch {
            $healtyStatus=$false  
        }
    }      

    if ($healtyStatus -eq $true){
        
  
        # Checking BITS Service
        $Errors = Get-BitsTransfer -AllUsers | Where-Object { ($_.JobState -like "TransientError") -or ($_.JobState -like "Transient_Error") -or ($_.JobState -like "Error") }
        if ($null -ne $Errors) {
            $Errors | Remove-BitsTransfer -ErrorAction SilentlyContinue
            Invoke-Expression -Command 'sc.exe sdset bits "D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;CCLCSWLOCRRC;;;AU)(A;;CCLCSWRPWPDTLOCRRC;;;PU)"' | out-null
            Restart-Service -Name BITS -Force -ErrorAction SilentlyContinue
        }

        #check certificate expire date 
            
        $certifcates = Get-ChildItem Cert:\LocalMachine\My  -ErrorAction SilentlyContinue| Where-Object { $_.EnhancedKeyUsageList -like "*1.3.6.1.5.5.7.3.2*" -and $_.Issuer -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net"} -ErrorAction SilentlyContinue
        if (($certifcates | Measure-Object).Count -gt 0){
            if ($certifcates.NotAfter -lt (Get-Date)){
    
                $certifcates | Remove-Item
            }   
    
        }

        check-registrypol
    
        #Restart SCCM Service
        write-log -message "Sccm Agent Service : Sccm service is being restarted. It will take 7-8 minutes."
        Restart-Service "CcmExec" -Force -ErrorAction SilentlyContinue
        Start-Sleep 300
        

         $ccmExec=Get-Service -name CcmExec -ErrorAction SilentlyContinue
        if ($ccmExec.Status -eq "Running"){
            #Checking Logs 
            write-log -message "Sccm Agent Component :  Some of Sccm components will be trigerred" 
            
            $machinePolicyTrigger = "{00000000-0000-0000-0000-000000000022}"
            Invoke-WmiMethod -Namespace 'root\ccm' -Class 'sms_client' -Name TriggerSchedule -ArgumentList @($machinePolicyTrigger) -ErrorAction SilentlyContinue 2>&1>$null

            $hardwareTrigger = "{00000000-0000-0000-0000-000000000001}"
            Invoke-WmiMethod -Namespace 'root\ccm' -Class 'sms_client' -Name TriggerSchedule -ArgumentList @($hardwareTrigger) -ErrorAction SilentlyContinue 2>&1>$null


            $statemsgCahceCleanTrigger = "{00000000-0000-0000-0000-000000000112}"
            Invoke-WmiMethod -Namespace 'root\ccm' -Class 'sms_client' -Name TriggerSchedule -ArgumentList @($statemsgCahceCleanTrigger) -ErrorAction SilentlyContinue 2>&1>$null

            $statemsgUnSendTrigger = "{00000000-0000-0000-0000-000000000111}"
            Invoke-WmiMethod -Namespace 'root\ccm' -Class 'sms_client' -Name TriggerSchedule -ArgumentList @($statemsgUnSendTrigger) -ErrorAction SilentlyContinue 2>&1>$null
            
        

            Start-Sleep 60

            write-log -message "Sccm Agent Service : Sccm service is restarted.It is running"
            $serviceUPTime = Read-CMLogfile -path C:\Windows\CCM\Logs\ClientIDManagerStartup.log -SearchString 'SHUTDOWN'  -searchByTime $true 
            if ($serviceUPTime){
                $CcmMessaging = Read-CMLogfile -path C:\Windows\CCM\Logs\CcmMessaging.log  -StartTime $serviceUPTime -SearchString 'Raising event'  
                $StateMessage = Read-CMLogfile -path C:\Windows\CCM\Logs\StateMessage.log  -StartTime $serviceUPTime -SearchString "Successfully forwarded State Messages to the MP"
                $CcmNotificationAgent = Read-CMLogfile -path C:\Windows\CCM\logs\CcmNotificationAgent.log -StartTime $serviceUPTime  -SearchString "Successfully sent"
                $locationservice = Read-CMLogfile -path C:\Windows\CCM\logs\LocationServices.log -StartTime $serviceUPTime  -SearchString "There are no certificates available to install"       
                $ClientIDManager1 = Read-CMLogfile -path C:\Windows\CCM\Logs\ClientIDManagerStartup.log -StartTime $serviceUPTime  -SearchString  "RegTask: Failed to refresh site code." 
                $ClientIDManager2 = Read-CMLogfile -path C:\Windows\CCM\Logs\ClientIDManagerStartup.log -StartTime $serviceUPTime  -SearchString  "RegTask: Failed to send registration request message." 

                if (($CcmMessaging -eq $false) -or ($StateMessage -eq $false) -or ($CcmNotificationAgent -eq $false)  -or ($locationservice -eq $false) -or ($ClientIDManager1 -eq $true)  -or ($ClientIDManager1 -eq $true)) {  
                    $healtyStatus = $false
                }
                write-log -message ("Sccm Log Result : CcmMessaging={0} - StateMessage={1} - CcmNotificationAgent={2} - ClientIDManager={3} - Locationservice={4}" -f $CcmMessaging, $StateMessage,$CcmNotificationAgent,$ClientIDManager,$locationservice)  
                
            }
            else {
                $healtyStatus = $false
                write-log -message "Sccm Log Result : ClientIDManagerStartup.log file cannot be read. Sccm Agent is not healthy"
            } 
        
        } 
        
    }
    
   
     #Return SCCM Healty Status
     return  $healtyStatus 
}

function Check-InstallStatus{
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = 'true')]
        [String] $installtype
    )
    
    $ccmSetupSuccesCodeZero = Read-CMLogfile -path C:\Windows\ccmsetup\Logs\ccmsetup.log  -SearchString  "CcmSetup is exiting with return code 0"
    $ccmSetupSuccesCodeSeven = Read-CMLogfile -path C:\Windows\ccmsetup\Logs\ccmsetup.log  -SearchString "CcmSetup is exiting with return code 7"
    $ccmSetupFailCode=Read-CMLogfile -path C:\Windows\ccmsetup\Logs\ccmsetup.log -SearchString "CcmSetup failed with error code 0x"
    
    if ( (($ccmSetupSuccesCodeZero -eq $true) -or ($ccmSetupSuccesCodeSeven -eq $true)) -and ($ccmSetupFailCode -eq $false)){
        
        write-log -message ("Sccm Agent {0} : SUCCESS. It is completed" -f $installtype) 
        return $true
    }
    else{
        try {
             
            if ($installtype -eq "install"){
                write-log -message ("Sccm Agent {0} : FAILED. Installation Could not be completed" -f $installtype) 
             }  
             
             if (Test-Path -Path C:\Windows\ccmsetup\Logs\ccmsetup.log) 
             {
                 copy-item -Path C:\Windows\ccmsetup\Logs\ccmsetup.log -Destination  $mydir\$ccmsetuplogFile -Force -ErrorAction SilentlyContinue 
                 upload-file $ccmsetuplogFile
                 Start-Sleep 5
                 $_logfile = [string][System.IO.Path]::GetFileName($logfile)
                 upload-file $_logfile 
             }
            
             write-log -message ("Log File : Sccm Log files was uploaded for analysis" -f $installtype) 
            
        }
        catch {
            write-log -message ("Log File : Log files cannot be upload to analyze.Please contact to Sccm Team")      
        }
     
        return $false
    }

}
#------   END OF FUNCTIONS   ---------------------------------------------------------------------------------------------------




#get OS Name
$osinfo=(Get-WmiObject Win32_OperatingSystem).caption


#get user info
$logs = Get-WinEvent -FilterHashtable @{Logname = 'Security'; ID = 4624 } -MaxEvents 1000 -ErrorAction SilentlyContinue | Where { ($_.Properties[9]).value -like "*User32*" }

foreach ($log in $logs) {
            
    if (($log.Properties[8]).Value -in ('11', '10', '2') ) {
        [String]$username = ($log.Properties[5]).Value
        break
    }
}
if ([String]::IsNullOrEmpty($username)) {
    $username = "NoLoggedUser"           
}

#get IP adrress 

$ipaddr = Get-WmiObject -Query "select * from win32_NetworkAdapterConfiguration where IPEnabled=True and not Description like '%Vpn%'" -ErrorAction SilentlyContinue 
    
if (($ipaddr | Measure-Object).Count -gt 0 ){
    [string]$ipaddress = $ipaddr.IPAddress[0]
}


#delete  neccessary file from working directory-------------------------------------- 

Get-ChildItem  -Path $mydir  -File | where {$_.Name -like "*.txt"} | Remove-Item -ErrorAction SilentlyContinue


write-log -message ("Computer Info : ComputerName={0} - UserName={1} - IPadress={2} -  OSName={3}" -f $computername,$username,$ipaddress,$osinfo)   




#----------------------------------START CHECKING SCCM AGENT STATUS ---------------------------------------------------------------

$ccmexec = Get-Service -Name CcmExec -ErrorAction SilentlyContinue | Measure-Object

if ($ccmexec.Count -gt 0){
    
    write-log -message ("Sccm Agent Status : Installed. Healty check process will be started")

    $healtyAgent=check-healty        
    
    write-log -message ("Sccm Agent Healty  : {0}" -f $healtyAgent)
    
    # if healty check is false 
    if ($healtyAgent -eq $false)
    {  
        install-agent -Action "Uninstall"
        $result=Check-InstallStatus -installtype "UNINSTALL"
        Start-Sleep 120
        #if uninstall is completed 
        if ($result -eq $true){
          
            write-log -message ("Sccm Info : Obsolate files will be cleaned")  
            Invoke-Command -ScriptBlock {taskkill /f /im ccmsetup.exe /t} -ErrorAction SilentlyContinue 2>&1>$null
            Invoke-Command -ScriptBlock {taskkill /f /im CmRcService.exe /t} -ErrorAction SilentlyContinue 2>&1>$null
            Invoke-Command -ScriptBlock {taskkill /F /FI "SERVICES eq ccmexec"} -ErrorAction SilentlyContinue 2>&1>$null
            Get-ChildItem Cert:\LocalMachine\SMS  -ErrorAction SilentlyContinue| Remove-Item -ErrorAction SilentlyContinue
 
            Start-Sleep 30
            # Remove directories
            Remove-Item -Path "C:\Windows\CCM" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "C:\Windows\CCMCache" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "C:\Windows\CCMSetup" -Recurse -Force -ErrorAction SilentlyContinue

            # Remove files
            Remove-Item -Path "C:\Windows\smscfg.ini" -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "C:\Windows\sms*.mif" -Force -ErrorAction SilentlyContinue

            # Remove registry keys
            $regKeys = @(
                "HKLM:\Software\Microsoft\CCM",
                "HKLM:\System\CurrentControlSet\Services\Clisvcl",
                "HKLM:\System\CurrentControlSet\Services\CcmExec",
                "HKLM:\Software\Microsoft\CCMSetup",
                "HKLM:\Software\Microsoft\SystemCertificates\SMS\Certificates",
                "HKLM:\Software\Microsoft\SMS\Mobile Client"
            )

            foreach ($key in $regKeys) {
                Remove-Item -Path $key -Recurse -Force -ErrorAction SilentlyContinue
            }
            # Remove WMI namespaces
            Get-WmiObject -Namespace "root" -Class __Namespace | Where-Object { $_.Name -eq "ccm" } | Remove-WmiObject -ErrorAction SilentlyContinue
            Get-WmiObject -Namespace "root\cimv2" -Class __Namespace | Where-Object { $_.Name -eq "sms" } | Remove-WmiObject -ErrorAction SilentlyContinue
            
            write-log -message ("Sccm Info : Deleted obsolate files")
        }
        
       
        
        $ccmexec = Get-Service -Name CcmExec -ErrorAction SilentlyContinue | Measure-Object
        if ($ccmexec.Count -eq 0){
            install-agent -Action "Install"  
            $result=Check-InstallStatus -installtype "INSTALL"

        }
        else{

            write-log -message ("Sccm Agent UNINSTALL : FAILED. Contact to SCCM Team")        

        }
        
    }
}
else{
    write-log -message ("Sccm Agent Status : Not Installed. Sccm agent installation wil be started.")
    install-agent -Action "Install"
    $result=Check-InstallStatus -installtype "INSTALL"
  
    Remove-Item -Path $mydir\token.txt -Force -ErrorAction SilentlyContinue
   
    
}