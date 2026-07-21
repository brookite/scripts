<#
.SYNOPSIS
Configures UTF-8 console input and output for PowerShell and external tools.
.DESCRIPTION
Load this file as a PowerShell profile to use UTF-8 without a byte-order mark
and enable ANSI color redirection for compatible .NET command-line tools.
.EXAMPLE
Copy-Item .\Microsoft.PowerShell_profile.ps1 $PROFILE
#>

# UTF-8 everywhere for console I/O
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

# External tools
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"
$env:DOTNET_SYSTEM_CONSOLE_ALLOW_ANSI_COLOR_REDIRECTION = "1"
