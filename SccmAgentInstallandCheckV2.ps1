function write-log {
    param ([string]$message)
               
    $date = "{0:MM/dd/yyyy HH:mm:ss}" -f (get-date)
    Write-Output "$($Message);$($date)" >> $logfile
  
         
}


function download-file {
    param(
        [Parameter(Mandatory = $true)]
        [string]$url,
        [Parameter(Mandatory = $true)]
        [string]$file)       

    $WorkingDirectory = $mydir    
    $downloadURL = $url+"/"+$file
    $tokenFilePath = Join-Path -Path $WorkingDirectory -ChildPath $file
    if (Test-Path -Path $tokenFilePath) {
    
           Remove-Item -Path $tokenFilePath -Force -ErrorAction SilentlyContinue
    }
    
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls -bor [Net.SecurityProtocolType]::Tls11 -bor [Net.SecurityProtocolType]::Tls12     
    $result=Invoke-WebRequest  -uri "https://sccmwebapi.trdomain.net/api/FileUpload/Get" -Method Get -UseBasicParsing -ErrorAction SilentlyContinue   

    if ($result.StatusCode -eq 200){
    
        try{
        
                $webclient = New-Object System.Net.WebClient 
                $webclient.DownloadFile($downloadURL, $tokenFilePath) 
                Start-Sleep 5

                if (!(Test-Path -Path $tokenFilePath)){
                    
                    Import-Module BitsTransfer -ErrorAction SilentlyContinue
                    Start-BitsTransfer -Source $downloadURL -Destination $tokenFilePath -ErrorAction stop
                
                }
                    
        }
        catch{
                
                $message =  $_.Exception.Message       
        }

        if (Test-Path -Path $tokenFilePath){
    
            return $true
        
        }
        else{

             return $false   
        }

    
    }
    
}

#--------------------CERTIFICATE CHECK----------------------------------------
    
function Check-Certificate {  
    
   
    $WorkingDirectory = $mydir
    $domain=$hostnameInfo.Domain
      
    $certifcates =Get-ChildItem Cert:\LocalMachine\My  -ErrorAction SilentlyContinue| Where-Object { $_.EnhancedKeyUsageList -like "*1.3.6.1.5.5.7.3.2*" -and $_.Issuer -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net"}

    if (($certifcates | Measure-Object).Count -eq 0 -and $domain -eq "trdomain.net"){
               
        $isAccessible = Invoke-WebRequest -Uri "https://certenroll.trdomain.net" -UseBasicParsing -DisableKeepAlive -ErrorAction SilentlyContinue
        if ($isAccessible.StatusCode -eq 200){
                
            Get-Certificate -template 1.3.6.1.4.1.311.21.8.1425198.11496361.4933270.2312398.13260458.46.5357106.10110777  -Url "https://certenroll.trdomain.net/ADPolicyProvider_CEP_Kerberos/service.svc/CEP" -SubjectName "CN=$($env:COMPUTERNAME)"  -CertStoreLocation "cert:\LocalMachine\My" -ErrorAction SilentlyContinue
               
        }    
           
    }
    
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
        $result=download-file -url "https://sccmwebapifiletransfer.trdomain.net/Download" -file "rootca.txt"
        if ($result -eq $true) {
            Rename-Item -Path $mydir\rootca.txt  -NewName  $WorkingDirectory\rootca.cer
            $certstore.Add($WorkingDirectory + "\rootca.cer") 
               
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
        $result=download-file -url "https://sccmwebapifiletransfer.trdomain.net/Download" -file "intermediateca.txt"
        if ($result -eq $true) {
            Rename-Item -Path $mydir\intermediateca.txt  -NewName  $WorkingDirectory\intermediateca.cer
            $certstore.Add($WorkingDirectory + "\intermediateca.cer") 
        }
                
        }
    
    $certstore.close() 

    $certifcates =Get-ChildItem Cert:\LocalMachine\My  -ErrorAction SilentlyContinue| Where-Object { $_.EnhancedKeyUsageList -like "*1.3.6.1.5.5.7.3.2*" -and $_.Issuer -eq "CN=TRDOMAIN ENTERPRISE CA, DC=trdomain, DC=net"}    
    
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
   
    $mplist = @{
        mp_ank = "SVPDBS004YE4202.trdomain.net"
        mp_ist = "SVPAPP004TR1901.trdomain.net"
        mp_pl  = "SVPAPP004PL0302.trdomain.net"
        mp_ru  = "SVPAPP004RU0702.rudomain.net"
        mp_ryl = "SVPAPP004RU0802.royal.flight"
    }
    #mp_cmg = "ODEONTECHCMG.TRDOMAIN.NET/CCM_Proxy_MutualAuth/72057594037948320"
            

    $accessibleMPs =@()
    foreach ($mp in $mpList.Values) {
        if (Test-Connection $mp -Count 1 -Quiet) {
            
            $accessibleMPs+=$mp 
        }             
    }

    
    if($accessibleMPs.Count -gt 0){
        
        foreach ($accessibleMP in $accessibleMPs) {
            
            $mpDNSSuffix = $accessibleMP.Substring($accessibleMP.IndexOf(".") + 1)
            
            if ($mpDNSSuffix -eq $domain) {
                
                $currentMP= $accessibleMP
                break    
            }

            if ($domain -eq "WORKGROUP") {
                
                $currentMP= $null
                break
                
            }
        
        }  

    }

    if ([String]::IsNullOrEmpty($currentMP)){
        return $false
    }
    else{
        return $currentMP
    }
   

    
}

#-----------------INSTALL SCCM AGENT---------------------------------------------
function create-installargument {
  
    $domain=$hostnameInfo.Domain
       $WorkingDirectory = $mydir

    $returnMP = Check-MPAccess
 
    $certifcateStatus= Check-Certificate
  
    $cmgfqdn = "https://ODEONTECHCMG.TRDOMAIN.NET/CCM_Proxy_MutualAuth/72057594037948320"

    $cmg="ODEONTECHCMG.TRDOMAIN.NET/CCM_Proxy_MutualAuth/72057594037948320"
    
 
    $isStarted = $false

                
    # joined trdomain and has communication with a mp and valid certificates
    if (($returnMP -ne $false) -and ($domain -eq "trdomain.net") -and ($certifcateStatus -eq $true) -and ($isStarted -eq $false)) {
    
        $isStarted = $true
        $mpurl = "https://" + $returnMP   
        return "/nocrlcheck /UsePKICert  /AllowMetered /mp:$($mpurl) SMSSITECODE=PRI SMSMP=$($mpurl)"
                
    }

    #joined rudomin or royal and has communication with a mp
    if ( ($returnMP -ne $false) -and ($domain -eq "rudomain.net" -or $domain -eq "royal.flight") -and ($isStarted -eq $false)) {
    
        $isStarted = $true
        $mpurl = "http://" + $returnMP   
        return "/nocrlcheck /AllowMetered  /mp:$($mpurl) SMSSITECODE=PRI DNSSUFFIX=$($domain) SMSMP=$($mpurl)"

    }
    <#
    # workgroup clients and has communication with a mp and valid certificates
    if (($returnMP -eq $false) -and ($domain -eq "WORKGROUP") -and ($certifcateStatus -eq $true) -and ($isStarted -eq $false)) {
    
        $isStarted = $true
       
        $mpurl = "https://" + $returnMP   
        $mpDNSSuffix = $returnMP.Substring($returnMP.IndexOf(".") + 1)
       
        return   "/nocrlcheck /UsePKICert /AllowMetered /mp:$($cmgfqdn) CCMHOSTNAME=$($cmg) SMSSITECODE=PRI SMSMP=$($cmgfqdn)"
                
    }
    #>

    #no communication with any mp  but has a valid certificate 
    if (($returnMP -eq $false) -and ($certifcateStatus -eq $true) -and ($isStarted -eq $false)) {
            
        $isStarted = $true
        return "/nocrlcheck /usePKICert /AllowMetered  /mp:$($cmgfqdn) CCMHOSTNAME=$($cmg) SMSSITECODE=PRI SMSMP=$($cmgfqdn)"
            
    }

    #bulk token    
    if ($isStarted -eq $false) {

        $result=download-file -url "https://sccmwebapifiletransfer.trdomain.net/Download" -file "token.txt"
         
        $tokenFilePath = Join-Path -Path $WorkingDirectory -ChildPath "token.txt"
        
        if (Test-Path -Path $tokenFilePath){
        
             $bulktoken = Get-Content -Path $mydir\token.txt
             return "/nocrlcheck /AllowMetered /mp:$($cmgfqdn) CCMHOSTNAME=$($cmg) SMSSITECODE=PRI SMSMP=$($cmgfqdn) CCMALWAYSINF=1 /regtoken:$($bulktoken)"
    
        }
        else
        {
            return $false
        
        }
                           
    }
            
}

#----------------------------READ LOG------------------------------------

Function Read-CMLogfile(
    [Parameter(Mandatory = $true)]
    [array]$path,
    [Parameter()]
    [string]$Keyword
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
    
            foreach ($logline in $logarray) {
                        
                         
                If ($logline.Length -gt 10) {            
                    # split Log text and meta data values
                    $metadata = $logline -split "><"
                                 
                    if ($logline -match '(\d{2}-\d{2}-\d{4})') {
                        # Extract the matched date value from the regular expression match object
                        $format = "MM-dd-yyyy"
                        $date = [DateTime]::ParseExact($Matches[0], $format, $null)
                               
                                
                        # Output the date value to the console or do something else with it
                                
                    }              
    
                    # Clean up Log text by stripping the start and end of each entry
                    $logtext = ($metadata[0]).Substring(0, ($metadata[0]).Length - 6).Substring(5)
                        
                    # Split metadata into an array
                               
                            
                                
                    if ($Keyword -eq "*Raising event*" ) {
                                    
             
                        if (($logtext | select-object @{Label = "LogText"; Expression = { $logtext } }) -like $Keyword) {
                                        
                            $_pattern = '\bHRESULT\s*=\s*"0x[0-9a-fA-F]{8}\"\;'
                            if ($logtext -match $_pattern) {
                                            
                                if ($Matches[0] -like "*0x00000000*") {
                                                    
                                    $returndata = $true
                                                  
                                }
                            }
    
                        }
                                      
                    }
                    else {
                                      
                        $differenceOfDays = (New-TimeSpan -Start $date -End (get-date)).Days  
                                                    
                        if (($logtext | select-object @{Label = "LogText"; Expression = { $logtext } }) -like $Keyword -and $differenceOfDays -le 3 ) {
    
                            $returndata = $true
                        }
                    }        
                            
                }
            }
        }
                
       
    }
    return $returndata
}


#-------- EXECUTE SETUP---------------------------------

function Execute-Process {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = 'true')]
        [String] $Command,

        [String] $Arguments = '',

        [ValidateNotNullOrEmpty()]
        [String] $WorkingDirectory = $mydir,

        [Switch]
        $RedirectStdIn
    )

    $returnValues=@()

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Command
    $startInfo.Arguments = $Arguments

    $startInfo.UseShellExecute = $false
    $startInfo.WorkingDirectory = $WorkingDirectory

    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    if ($RedirectStdIn) {
        $startInfo.RedirectStandardInput = $true
    }

    $startInfo.CreateNoWindow = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    $process.Start()
  
   
    $process.WaitForExit()

    While (-not $process.HasExited) {
       
       $process.Refresh(); Start-Sleep -Seconds 1
    }
    
    Try {
        [Int32]$returnCode = $process.ExitCode
     
    }
    Catch [System.Management.Automation.PSInvalidCastException] {
       
        [Int32]$returnCode = 60013
    }
    
    $process.Dispose()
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
        [Parameter(Mandatory = 'true')]
        [String] $type
    )
    
   
    $WorkingDirectory = $mydir
    $isCompleted=$true
    
    $ccmsetupFilePath = Join-Path -Path $WorkingDirectory -ChildPath "ccmsetup.exe"

        if (!(Test-Path -Path $ccmsetupFilePath)) {
    
            $downloadResult=download-file -url "https://sccmwebapifiletransfer.trdomain.net/Download" -file "ccmsetup.exe"
    }


    #-------agent install---------------------------------------------
    if ($type -eq "install" -and (Test-Path -Path $ccmsetupFilePath)){
        
        $parameters = create-installargument
        
        if ($parameters -ne $false){
            write-log -message ("Sccm Install Parameter={0}" -f $parameters)
            Remove-Item -Path C:\Windows\ccmsetup\Logs\ccmsetup.log -Force -ErrorAction SilentlyContinue | Out-Null
            Test-CCMSetup1
        
            try {
                Execute-Process -Command $WorkingDirectory\ccmsetup.exe -Arguments $parameters -WorkingDirectory $WorkingDirectory -ErrorAction Stop

                $launched = $true
                $counter=0 
                
                # wait until ccmsetup is finished
                do {
                    Start-Sleep -seconds 5
                    $counter+=1
                    $ccmsetupProcess=Get-Process "ccmsetup" -ErrorAction SilentlyContinue | Measure-Object
        
                    if (  ($ccmsetupProcess.Count -eq 0 ) -and  ($counter -lt 200 )) {
                
                        $launched = $true
                    }
                    else { 
                        $launched = $false 
                    }
                } while ($launched -eq $false)



                if ($counter -ge 199){
                    Invoke-Command -ScriptBlock {taskkill /f /im ccmsetup.exe /t}
                    $isCompleted=$false
                }

                if ($launched -eq $true){
                                                                                         
                    $isFindError = Read-CMLogfile -path C:\Windows\ccmsetup\Logs\ccmsetup.log -Keyword "*CcmSetup failed with error code 0x*"
                
                    if ($isFindError -eq $true){
                            
                        $isCompleted=$false
                    }
                    else{
                        $isCompleted=$true
                    }
                }

            }
            catch {
                $isCompleted=$false
            }
        
        }

    }

    #-------agent uninstall---------------------------------------------
    if ($type -eq "uninstall" -and (Test-Path -Path $ccmsetupFilePath)){
        
        $parameters= "/uninstall"
        write-log -message ("Sccm UnInstall Parameter={0}" -f $parameters)
        try{
        
            Execute-Process -Command $WorkingDirectory\ccmsetup.exe -Arguments $parameters -WorkingDirectory $WorkingDirectory -ErrorAction Stop

        }
        catch{
        
            $isCompleted=$false
        }
        
    }
    write-log -message ("Sccm {0} Status={1}" -f $type,$isCompleted )
    return $isCompleted 
}

#------------------------------------------HEALTY CHECK---------------------------------------------
function check-Logfiles{

    [CmdletBinding()]
    param (
        [Parameter(Mandatory = 'true')]
        [String] $searchtype
    )
    

    $wmiHealty = $true

    try {
        $totalCCMLogFiles= Get-ChildItem -Path C:\Windows\ccm\Logs\* | measure

        $policytrigger = "Machine Policy Cycle"
        Invoke-WMIMethod -Namespace root\ccm -Class SMS_CLIENT -Name TriggerSchedule "{00000000-0000-0000-0000-000000000022}" -ErrorAction stop | Out-Null
        
        $policytrigger = "Hardware Inventory Cycle"
        Invoke-WMIMethod -Namespace root\ccm -Class SMS_CLIENT -Name TriggerSchedule "{00000000-0000-0000-0000-000000000001}" -ErrorAction stop | Out-Null
    
        $policytrigger = "Discovery Data Collection Cycle"
        Invoke-WMIMethod  -Namespace root\ccm -Class SMS_CLIENT -Name TriggerSchedule "{00000000-0000-0000-0000-000000000003}" -ErrorAction stop | Out-Null    
    
        $policytrigger = " State Message Refres"
        Invoke-WMIMethod  -Namespace root\ccm -Class SMS_CLIENT -Name TriggerSchedule "{00000000-0000-0000-0000-000000000111}" -ErrorAction stop | Out-Null
    }
    catch {
        $wmiHealty = $false
    }
   
    if ($wmiHealty -eq $true){
        start-Sleep -Seconds 120

        if ($searchtype -eq "light"){

            
            $CcmMessaging = Read-CMLogfile -path C:\Windows\CCM\Logs\CcmMessaging.log -Keyword "*Raising event*"
            
            $LocationServices = Read-CMLogfile -path C:\Windows\CCM\logs\LocationServices.log -Keyword "*There are no certificates available to install*"
            
            if ($LocationServices -eq $false){

                $LocationServices = Read-CMLogfile -path C:\Windows\CCM\Logs\LocationServices.log -Keyword "*Raising event*"
            }
        
            $CcmNotificationAgent = Read-CMLogfile -path C:\Windows\CCM\logs\CcmNotificationAgent.log -Keyword "*Successfully sent*"
            $ClientIDMamanger = Read-CMLogfile -path C:\Windows\CCM\Logs\ClientIDManagerStartup.log -Keyword "*Computed HardwareID*"  
        }
        
        if ($searchtype -eq "deep"){

            $CcmMessaging = Read-CMLogfile -path C:\Windows\CCM\Logs\CcmMessaging.log -Keyword "*Raising event*"
            $LocationServices = Read-CMLogfile -path C:\Windows\CCM\logs\LocationServices.log -Keyword "*There are no certificates available to install*"
            
            $_CcmNotificationAgent = Read-CMLogfile -path C:\Windows\CCM\logs\CcmNotificationAgent.log -Keyword "*Message validation failure with error = 80041002*"
            
            if ($_CcmNotificationAgent -eq $true){
                $CcmNotificationAgent=$false
            }
            else{
                $CcmNotificationAgent = Read-CMLogfile -path C:\Windows\CCM\logs\CcmNotificationAgent.log -Keyword "*Successfully sent*"
            }

            $ClientIDMamanger = Read-CMLogfile -path C:\Windows\CCM\Logs\ClientIDManagerStartup.log -Keyword "*Computed HardwareID*"  
        }
          
    

        if ( ($CcmMessaging -eq $true) -and ($LocationServices -eq $true) -and ($CcmNotificationAgent -eq $true) -and ($ClientIDMamanger -eq $true) -and ($totalCCMLogFiles.Count -gt 50) ) {

            write-log -message ("CcmMessaging={0} - LocationServices={1} - CcmNotificationAgent={2} - ClientIDMamanger={3} - totalCCMLogFiles={4}" -f $CcmMessaging, $LocationServices,$CcmNotificationAgent,$ClientIDMamanger,$totalCCMLogFiles.Count)
            return $true 
        
        } 
        else{
            write-log -message ("CcmMessaging={0} - LocationServices={1} - CcmNotificationAgent={2} - ClientIDMamanger={3} - totalCCMLogFiles={4}" -f $CcmMessaging, $LocationServices,$CcmNotificationAgent,$ClientIDMamanger,$totalCCMLogFiles.Count)
            return $false
        }

    }
    else{
        write-log -message "WMI Repository cannot be opened"
        return $false
    }
}
#-------------------------------------------------------------------------------------------
function check-healty {

    $agentHealty=$true
    $serviceStatus=$false
    write-log -message ("First Sccm agent Healty stared")
    $ccmExec=Get-Service -name CcmExec -ErrorAction SilentlyContinue
    
    if ($ccmExec.Status -ne "Running"){
        try {
            Invoke-Command -ScriptBlock {taskkill /f /im ccmexec.exe /t} -ErrorAction SilentlyContinue | Out-Null
            Start-Service -Name CcmExec -ErrorAction Stop
            start-Sleep -Seconds 120
            $ccmExec=Get-Service -name CcmExec -ErrorAction SilentlyContinue
            if ($ccmExec.Status -eq "Running"){
                $serviceStatus=$true
            }
            
        }
        catch {
            return $false
        }
    }
    else{
        $serviceStatus=$true
    }
    write-log -message ("Sccm Agent Service Status={0}" -f $ccmExec.Status)
    if ($serviceStatus -eq $true){
        
        $agentHealty=check-Logfiles -searchtype "deep"
        
        if  ($agentHealty -eq $false){
            write-log -message ("Second Sccm agent Healty stared")
            try{

                $namespace = "root\ccm\locationservices"
                $class = "TrustedRootKey"
                $validTrustedRootKey = "0602000000A4000052534131000800000100010059667509D8C1685DC5818C655867B50870B31FE41B0E2EF0D33C3A7332A46460CF89D12A3FAC48FFFAEFCB8A1D5FADEA6E914EA731FB317A49409D3008BFB181505322DE913333DA962D07C4728F5CE66565C7496E80592CDC21AD88E7AFD1853BC63172DF6F3809EB07D7542AF1FF8240AA5F62AF571707DF05407F3E096752BC8C26A71FDA0C4C3A92CE812C95C5213D68202E9D080BD538D03D159382ABA126CBAC5E85B016F78FE96467FD925C1CFA3DCCD979D05B711A4D9DE25004472E39636938418CA7CD3C1908C8172984FCFAA66D2682D662A5EEAB2AAFA6BD5940A2AEAEAFC34EDF15AB408651114C95A71B5ADF9A78C80EDBC61EA0A1F7A613DC"
         
                $currentTrustedRootKey = (Get-WmiObject -Namespace root\ccm\locationservices -Class TrustedRootKey).TrustedRootKey
                
                if ($currentTrustedRootKey -ne $validTrustedRootKey) {
                    $wmi = Get-WmiObject -Namespace $namespace -Class $class -Filter "TrustedRootKey='$currentTrustedRootKey'"
                    $wmi.TrustedRootKey = $validTrustedRootKey
                    $wmi.Put()
                    Get-ChildItem Cert:\LocalMachine\SMS  -ErrorAction SilentlyContinue| Remove-Item
                }

                Restart-Service -name CcmExec -Force -ErrorAction Stop
                start-Sleep -Seconds 480
                $agentHealty=check-Logfiles -searchtype "light"
                if ($agentHealty -eq $true){
                    return $true
                }
                else {
                    return $false
                } 
            }
            catch {
        
                 return $false
            }
            
        }
        else{
            
            return $true
        }
        
    }
    else{
        return $false
    }
}

#------   END OF FUNCTIONS   ---------------------------------------------------------------------------------------------------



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

$global:mydir = $ScriptPath
#$script:mydir="C:\SCCMInstall"

#delete  neccessary file from working directory-------------------------------------- 

Get-ChildItem  -Path $mydir -Recurse -File | where {$_.Name -like "*.txt"} | Remove-Item -ErrorAction SilentlyContinue
$script:logfile = $mydir+"\"+$env:COMPUTERNAME + "_sccmagent.txt" 


#collect required information about the computer-------------------------------------

#get computer name 
$script:hostnameInfo = Get-WmiObject Win32_ComputerSystem 
$computername = $hostnameInfo.Name
if ($hostnameInfo.Domain -ne "WORKGROUP"){
    
    $computername = $hostnameInfo.Name +"." + $hostnameInfo.Domain 
}
$osinfo=(Get-WmiObject Win32_OperatingSystem).caption

#get user
$logs = Get-WinEvent -FilterHashtable @{Logname = 'Security'; ID = 4624 } -MaxEvents 1000 -ErrorAction SilentlyContinue | Where { ($_.Properties[9]).value -like "*User32*" }

foreach ($log in $logs) {
            
    if (($log.Properties[8]).Value -in ('11', '10', '2') ) {

        [String]$username = ($log.Properties[5]).Value
        $userlogondate += $log.TimeCreated
        BREAK
    }
}
if ([String]::IsNullOrEmpty($username)) {
             
    $username = "NoUserInfo"      
    $_userlogondate ="01-01-2000"
        
}
else{
    $_userLogonDate = ("{0:MM/dd/yyyy HH:mm:ss}" -f $userlogondate)       
}

#get IP adrress 

$ipaddr = Get-WmiObject -Query "select * from win32_NetworkAdapterConfiguration where IPEnabled=True and not Description like '%Vpn%'" -ErrorAction SilentlyContinue 
    
if (($ipaddr | Measure-Object).Count -gt 0 ){
    [string]$ipaddress = $ipaddr.IPAddress[0]
}

if ([String]::IsNullOrEmpty($ipaddress)) {
             
   $ipaddress="0.0.0.0"
        
}

write-log -message ("ComputerName={0} - Domain={1} - UserName={2}" -f $hostnameInfo.Name,$hostnameInfo.Domain,$username)    


#START CHECKING SCCM AGENT STATUS ---------------------------------------------------------------

$ccmexec = Get-Service -Name CcmExec -ErrorAction SilentlyContinue | Measure-Object
$message=@()
if ($ccmexec.Count -gt 0){

    $healtyResult=check-healty        
    write-log -message ("Sccm agent Healty Status={0}" -f $healtyResult)

    if ($healtyResult -eq $false){
        $Uninstallresult =  install-agent -type "uninstall" 
        Start-Sleep 120
        Invoke-Command -ScriptBlock {taskkill /f /im ccmexec.exe /t} -ErrorAction SilentlyContinue | Out-Null
        Invoke-Command -ScriptBlock {
        cmd.exe /c "rd c:\windows\ccm /S /Q"
        cmd.exe /c "rd c:\windows\ccmcache /S /Q"
        cmd.exe /c "rd c:\windows\ccmsetup /S /Q"

        cmd.exe /c "del c:\windows\smscfg.ini"
        cmd.exe /c "del c:\windows\sms*.mif /Q"
        
        cmd.exe /c "reg delete HKLM\software\Microsoft\ccm /f"
        cmd.exe /c "reg delete HKLM\System\CurrentControlSet\Services\clisvcl /f"
        cmd.exe /c "reg delete HKLM\System\CurrentControlSet\Services\ccmexec /F"

        cmd.exe /c "reg delete HKLM\software\Microsoft\CCMSETUP /f"
        cmd.exe /c "reg delete HKLM\software\Microsoft\Systemcertificates\SMS\Certificates /f"
        cmd.exe /c cmd.exe /c '"reg delete HKLM\software\Microsoft\SMS\Mobile Client" /f'

        } -ErrorAction SilentlyContinue | Out-Null

        Get-WmiObject -Namespace "root" -Query "SELECT * FROM __Namespace WHERE Name = 'ccm'" -ErrorAction SilentlyContinue| ForEach-Object {$_.Delete()} | Out-Null
        Get-WmiObject -Namespace "root\cimv2" -Query "SELECT * FROM __Namespace WHERE Name = 'sms'" -ErrorAction SilentlyContinue | ForEach-Object {$_.Delete()} | Out-Null
        Get-ChildItem Cert:\LocalMachine\SMS  -ErrorAction SilentlyContinue | Remove-Item
        
        Start-Sleep 15

        
        $ccmexec = Get-Service -Name CcmExec -ErrorAction SilentlyContinue | Measure-Object

        if ( ($Uninstallresult -eq $true) -or  ($ccmexec.Count -eq 0))
        {
            $Installresult = install-agent -type "install"
            $message += "ReInstallStatus:{0}" -f  $Installresult          
        }
        else 
        {
            $message += "UnInstallStatus:{0}" -f $Uninstallresult
        }
    }
    else{
        
        $message += "AgentStatus:{0}" -f $healtyResult

    }

}
else{
    $Installresult= install-agent -type "install"
    $message += "NewInstallStatus:{0}" -f  $Installresult
}

Get-ChildItem  -Path $mydir -Recurse -File | where {$_.Name -ne "SccmAgentInstallandCheckV2.ps1"  -and $_.Name -notlike "*_sccmagent.txt"} | Remove-Item -ErrorAction SilentlyContinue

Get-ScheduledTask -TaskName SCCM* -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue
Get-ScheduledTask -TaskName ConfigMan* -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue

$entry = New-Object 'System.Collections.Generic.Dictionary[String,object]'
$entry =  @{
    ComputerName    =  $computername
    IPAddress       =  $ipaddress
    OSType          =  $osinfo
    LoggedUserName  =  $username
    LastLogonDate   =  $_userlogondate
    ProductType     =  $hostnameInfo.Model
    Logs            =  $message

}    

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls -bor [Net.SecurityProtocolType]::Tls11 -bor [Net.SecurityProtocolType]::Tls12
$uriAddLog = "https://sccmwebapi.trdomain.net/api/SccmInstallLog"

$body = ConvertTo-Json $entry
Invoke-WebRequest -ContentType application/json -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -uri $uriAddLog -Method Post -UseBasicParsing -ErrorAction SilentlyContinue | Out-Null
