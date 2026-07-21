<#
.SYNOPSIS
Exports saved Windows Wi-Fi passwords as NetworkManager connection files.
.DESCRIPTION
Uses netsh to export personal Wi-Fi profiles, then creates UTF-8 .nmconnection
files suitable for a Linux system running NetworkManager.
.PARAMETER OutputDir
Destination directory. Defaults to .\nmconnections beside this script.
.PARAMETER InterfaceName
NetworkManager interface name written to each connection.
.PARAMETER BasePriority
Autoconnect priority assigned to the first exported profile.
.EXAMPLE
.\GenerateWiFiPasswordList.ps1 -OutputDir .\connections -InterfaceName wlan0
#>
param(
    [string]$OutputDir = ".\nmconnections",
    [string]$InterfaceName = "wlan0",
    [int]$BasePriority = 100
)

$ErrorActionPreference = "Stop"

function Convert-ToSafeFileName {
    param([string]$Name)

    return ($Name -replace '[\\/:*?"<>|]', '_')
}

function Escape-NmKeyfileValue {
    param([string]$Value)

    if ($null -eq $Value) {
        return ""
    }

    # Minimal escaping for NetworkManager keyfiles. SSIDs and PSKs are normally plain strings.
    return ($Value -replace '\\', '\\')
}

if ([System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = [System.IO.Path]::GetFullPath($OutputDir)
}
else {
    $OutputDir = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot $OutputDir))
}

[System.IO.Directory]::CreateDirectory($OutputDir) | Out-Null

$TempDir = Join-Path $env:TEMP ("wifi-export-" + [guid]::NewGuid().ToString())
New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

try {
    Write-Host "Exporting Windows Wi-Fi profiles..."
    netsh wlan export profile key=clear folder="$TempDir" | Out-Null

    $XmlFiles = Get-ChildItem -Path $TempDir -Filter "*.xml"

    if ($XmlFiles.Count -eq 0) {
        Write-Error "No Wi-Fi profiles were exported. Are there saved Wi-Fi networks on this Windows system?"
    }

    $Index = 0

    foreach ($File in $XmlFiles) {
        [xml]$Xml = [System.IO.File]::ReadAllText($File.FullName, [System.Text.Encoding]::UTF8)

        $ProfileNameNode = $Xml.SelectSingleNode("//*[local-name()='WLANProfile']/*[local-name()='name']")
        $SsidNode = $Xml.SelectSingleNode("//*[local-name()='SSIDConfig']/*[local-name()='SSID']/*[local-name()='name']")
        $AuthNode = $Xml.SelectSingleNode("//*[local-name()='authEncryption']/*[local-name()='authentication']")
        $EncryptionNode = $Xml.SelectSingleNode("//*[local-name()='authEncryption']/*[local-name()='encryption']")
        $KeyNode = $Xml.SelectSingleNode("//*[local-name()='sharedKey']/*[local-name()='keyMaterial']")

        if ($null -eq $ProfileNameNode -or $null -eq $SsidNode) {
            Write-Warning "Skipping $($File.Name): cannot read profile name or SSID."
            continue
        }

        $ProfileName = $ProfileNameNode.InnerText
        $SSID = $SsidNode.InnerText
        $Authentication = if ($AuthNode) { $AuthNode.InnerText } else { "" }
        $Encryption = if ($EncryptionNode) { $EncryptionNode.InnerText } else { "" }
        $Password = if ($KeyNode) { $KeyNode.InnerText } else { "" }

        if ([string]::IsNullOrWhiteSpace($Password)) {
            Write-Warning "Skipping '$SSID': no saved password found. It may be an open, enterprise, or unavailable profile."
            continue
        }

        $SupportedPersonalAuth = @(
            "WPA2PSK",
            "WPAPSK",
            "WPA3SAE",
            "WPA2PSK/WPA3SAE"
        )

        if ($Authentication -notin $SupportedPersonalAuth) {
            Write-Warning "Skipping '$SSID': unsupported authentication type '$Authentication'."
            continue
        }

        $NmKeyMgmt = switch ($Authentication) {
            "WPA3SAE" { "sae" }
            default   { "wpa-psk" }
        }

        $Uuid = [guid]::NewGuid().ToString()
        $Priority = $BasePriority - $Index
        $Index++

        $SafeFileName = Convert-ToSafeFileName $ProfileName
        $OutputPath = Join-Path $OutputDir "$SafeFileName.nmconnection"

        $EscapedProfileName = Escape-NmKeyfileValue $ProfileName
        $EscapedSSID = Escape-NmKeyfileValue $SSID
        $EscapedPassword = Escape-NmKeyfileValue $Password

        $Content = @"
[connection]
id=$EscapedProfileName
uuid=$Uuid
type=wifi
interface-name=$InterfaceName
autoconnect=true
autoconnect-priority=$Priority

[wifi]
mode=infrastructure
ssid=$EscapedSSID

[wifi-security]
key-mgmt=$NmKeyMgmt
psk=$EscapedPassword

[ipv4]
method=auto

[ipv6]
method=auto
"@

        $ParentDir = Split-Path -Parent $OutputPath

        if (-not (Test-Path -LiteralPath $ParentDir)) {
            New-Item -ItemType Directory -Force -Path $ParentDir | Out-Null
        }

        [System.IO.File]::WriteAllText(
            $OutputPath,
            $Content,
            [System.Text.UTF8Encoding]::new($false)
        )

        Write-Host "Created: $OutputPath"
        Write-Host "  SSID: $SSID"
        Write-Host "  Auth: $Authentication"
        Write-Host "  Encryption: $Encryption"
        Write-Host "  Priority: $Priority"
    }
}
finally {
    Remove-Item -Recurse -Force $TempDir -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "Done. Output directory: $OutputDir"
Write-Host "Copy generated .nmconnection files to Raspberry Pi:"
Write-Host "  /etc/NetworkManager/system-connections/"
