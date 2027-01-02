#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
#::  rtd-oem-windows-setup-splash.ps1 // Windows
#:: Author(s):    RTD team
#:: Version:      Repository revision
#::
#:: Purpose:      Present Windows Setup presets and stream progress from the configuration worker.
#:: Value:        Keep the interactive and unattended workflows on the same worker.
#:: Usage:        Run interactively or supply -AutoStart. System changes require elevation.
#::               -Unattended requires elevation, starts immediately, returns the
#::               worker exit code and leaves restart and sealing to Workstation.
#:: Examples:     .\rtd-oem-windows-setup-splash.ps1 -Unattended -Preset Minimal
#::               .\rtd-oem-windows-setup-splash.ps1 -Preset Minimal -SkipSysprep
#:: Dependencies: Windows PowerShell, WPF and the RTD Windows Setup worker.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

# RunTime Data Windows Setup graphical launcher
#
# This WPF frontend keeps the configuration worker usable from a terminal while
# providing an elevated, splash-style progress experience for interactive runs.

[CmdletBinding()]
param(
    [ValidateSet("Aggressive", "Minimal", "LeaveDefaults")]
    [string]$Preset = "Aggressive",

    [switch]$SkipSoftware,

    [switch]$SkipGuestTools,

    [switch]$SkipSysprep,

    [switch]$Restart,

    [switch]$ApplyDodSecureDefaults,

    [switch]$AutoStart,

    [switch]$Unattended,

    [string]$WorkerPath
)

$ErrorActionPreference = "Stop"
# Fail closed if the window closes before the worker reports its result.
$Script:WorkerExit = 1
$Script:WorkerProcess = $null
$Script:WorkerRunning = $false
$Script:SysprepInProgress = $false
$Script:CompletedWithWarnings = $false
$Script:AutoStartTimer = $null
$Script:AutoStartRemainingSeconds = 300
$Script:LineQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$Script:WorkerUrl = "https://raw.githubusercontent.com/vonschutter/RTD-Core-Admin-Tools/main/core/rtd-oem-windows-setup.ps1"
$Script:BannerUrl = "https://raw.githubusercontent.com/vonschutter/RTD-Core-Admin-Tools/main/modules/oem-bundle-manager.mod/image/runtime-data.png"
$Script:CoreDir = "C:\RTD\core"
$Script:StatePath = Join-Path $Script:CoreDir "state.json"
$Script:SetupState = $null
$Script:FrontendLog = "C:\RTD\log\windows-setup-splash.log"

function Test-SetupAdministrator {
    # Check whether the current launcher is elevated.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-SetupVirtualMachine {
    # Identify virtual hardware before offering guest options.
    try {
        $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
        $baseBoard = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction SilentlyContinue
        $fingerprint = @(
            $computerSystem.Manufacturer,
            $computerSystem.Model,
            $bios.Manufacturer,
            ($bios.SMBIOSBIOSVersion -join " "),
            $bios.Version,
            $baseBoard.Manufacturer,
            $baseBoard.Product
        ) | Where-Object { $_ -and $_.ToString().Trim() }

        return (($fingerprint -join " ") -match "Microsoft Corporation.*Virtual|Hyper-V|VMware|VirtualBox|Oracle|QEMU|KVM|Red Hat|RHV|oVirt|Bochs|Proxmox|Xen")
    } catch {
        return $false
    }
}

function Start-SetupElevated {
    # Relaunch Setup with elevation and the selected options.
    if (Test-SetupAdministrator) {
        return
    }

    if ($Unattended) { throw "Run unattended setup as administrator." }

    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-STA",
        "-File", ('"{0}"' -f $PSCommandPath),
        "-Preset", $Preset
    )
    if ($SkipSoftware) {
        $arguments += "-SkipSoftware"
    }
    if ($SkipGuestTools) {
        $arguments += "-SkipGuestTools"
    }
    if ($SkipSysprep) {
        $arguments += "-SkipSysprep"
    }
    if ($Restart) {
        $arguments += "-Restart"
    }
    if ($ApplyDodSecureDefaults) {
        $arguments += "-ApplyDodSecureDefaults"
    }
    if ($AutoStart) {
        $arguments += "-AutoStart"
    }
    if ($WorkerPath) {
        $arguments += @("-WorkerPath", ('"{0}"' -f $WorkerPath))
    }

    try {
        Start-Process -FilePath "powershell.exe" -ArgumentList $arguments -Verb RunAs | Out-Null
    } catch {
        [System.Windows.MessageBox]::Show(
            "Administrative access is required to configure Windows.`n`n$($_.Exception.Message)",
            "RunTime Data Windows Setup",
            [System.Windows.MessageBoxButton]::OK,
            [System.Windows.MessageBoxImage]::Error
        ) | Out-Null
    }
    exit
}

function New-SetupDefaultState {
    # Create a clean progress record.
    return [ordered]@{
        Runs = 0
        Completed = [ordered]@{}
    }
}

function ConvertTo-SetupStateHashtable {
    # Convert persisted settings into a mutable lookup table.
    param(
        [Parameter(Mandatory = $true)]
        $InputObject
    )

    if ($InputObject -is [hashtable] -or $InputObject -is [System.Collections.Specialized.OrderedDictionary]) {
        return $InputObject
    }

    $table = [ordered]@{}

    foreach ($property in $InputObject.PSObject.Properties) {
        if ($property.Value -is [pscustomobject]) {
            $table[$property.Name] = ConvertTo-SetupStateHashtable -InputObject $property.Value
        } else {
            $table[$property.Name] = $property.Value
        }
    }

    return $table
}

function Read-SetupState {
    # Read progress left by an earlier setup run.
    if (-not (Test-Path -LiteralPath $Script:StatePath -PathType Leaf)) {
        return (New-SetupDefaultState)
    }

    try {
        $state = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $Script:StatePath -Raw -ErrorAction Stop) -ErrorAction Stop
        $stateTable = ConvertTo-SetupStateHashtable -InputObject $state
        if (-not $stateTable.Contains("Runs")) {
            $stateTable["Runs"] = 0
        }
        if (-not $stateTable.Contains("Completed") -or -not $stateTable.Completed) {
            $stateTable["Completed"] = [ordered]@{}
        }
        return $stateTable
    } catch {
        return (New-SetupDefaultState)
    }
}

function Test-SetupStateCompleted {
    # Check whether a setup phase is complete.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    return $Script:SetupState.Completed.Contains($Name) -and [bool]$Script:SetupState.Completed[$Name].Completed
}

function Save-SetupState {
    # Write setup state for the next launch.
    try {
        New-Item -Path $Script:CoreDir -ItemType Directory -Force | Out-Null
        if (-not $Script:SetupState.Contains("UpdatedAt")) {
            $Script:SetupState["UpdatedAt"] = $null
        }
        $Script:SetupState["UpdatedAt"] = (Get-Date).ToUniversalTime().ToString("o")
        $Script:SetupState | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Script:StatePath -Encoding UTF8
    } catch {
        Add-SetupOutput "Could not update setup state '$($Script:StatePath)': $($_.Exception.Message)"
        $Script:CompletedWithWarnings = $true
    }
}

function Set-SetupStateCompleted {
    # Mark the selected phase as complete.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $Script:SetupState.Completed[$Name] = [ordered]@{
        Completed = $true
        Status = "completed"
        CompletedAt = (Get-Date).ToUniversalTime().ToString("o")
    }
    Save-SetupState
}

function Initialize-SetupTransportSecurity {
    # Prepare transport settings for HTTPS downloads.
    [System.Net.ServicePointManager]::SecurityProtocol =
        [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
}

function Assert-SetupPowerShellSyntax {
    # Reject a worker that fails PowerShell parsing.
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile(
        $Path,
        [ref]$tokens,
        [ref]$parseErrors
    ) | Out-Null

    if ($parseErrors.Count -gt 0) {
        $details = $parseErrors | ForEach-Object {
            "line $($_.Extent.StartLineNumber): $($_.Message)"
        }
        throw "PowerShell syntax validation failed for '$Path': $($details -join '; ')"
    }
}

function Resolve-SetupWorker {
    # Locate the local or downloaded configuration worker.
    if ($WorkerPath) {
        if (Test-Path -LiteralPath $WorkerPath -PathType Leaf) {
            Assert-SetupPowerShellSyntax -Path $WorkerPath
            return (Resolve-Path -LiteralPath $WorkerPath).Path
        }
        throw "The explicitly requested configuration script was not found: $WorkerPath"
    }

    $cacheDirectory = "C:\RTD\cache"
    $downloadPath = Join-Path $cacheDirectory "rtd-oem-windows-setup.ps1"
    $siblingWorker = Join-Path $PSScriptRoot "rtd-oem-windows-setup.ps1"
    $resolvedScriptDirectory = [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd("\")
    $resolvedCacheDirectory = [System.IO.Path]::GetFullPath($cacheDirectory).TrimEnd("\")

    # Trust a worker distributed beside the frontend unless both files are in
    # the download cache. Cached workers are refreshed below to prevent stale
    # or partially downloaded scripts from being reused indefinitely.
    $bundledCandidates = @()
    if ($resolvedScriptDirectory -ne $resolvedCacheDirectory) {
        $bundledCandidates += $siblingWorker
    }
    $bundledCandidates += "C:\RTD\core\rtd-oem-windows-setup.ps1"

    foreach ($candidate in $bundledCandidates | Select-Object -Unique) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            try {
                Assert-SetupPowerShellSyntax -Path $candidate
                return (Resolve-Path -LiteralPath $candidate).Path
            } catch {
                # Try the downloadable worker when a bundled copy is invalid.
            }
        }
    }

    New-Item -Path $cacheDirectory -ItemType Directory -Force | Out-Null
    $temporaryPath = "$downloadPath.download"
    try {
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        $cacheBuster = (Get-Date).ToUniversalTime().Ticks
        $downloadUrl = "{0}?rtd_cache_bust={1}" -f $Script:WorkerUrl, $cacheBuster
        $requestHeaders = @{
            "Cache-Control" = "no-cache, no-store"
            "Pragma" = "no-cache"
        }
        Invoke-WebRequest -Uri $downloadUrl -Headers $requestHeaders -OutFile $temporaryPath -UseBasicParsing -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $temporaryPath -PathType Leaf) -or (Get-Item -LiteralPath $temporaryPath).Length -eq 0) {
            throw "The downloaded configuration script is empty."
        }
        Assert-SetupPowerShellSyntax -Path $temporaryPath
        Move-Item -LiteralPath $temporaryPath -Destination $downloadPath -Force
        return $downloadPath
    } catch {
        Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $downloadPath -PathType Leaf) {
            Assert-SetupPowerShellSyntax -Path $downloadPath
            return (Resolve-Path -LiteralPath $downloadPath).Path
        }
        throw
    }
}

function Resolve-SetupBanner {
    # Locate the splash window artwork.
    $localBanner = Join-Path $PSScriptRoot "Media_files\runtime-data.png"
    if (Test-Path -LiteralPath $localBanner -PathType Leaf) {
        return (Resolve-Path -LiteralPath $localBanner).Path
    }

    try {
        $cacheDirectory = "C:\RTD\cache"
        $downloadPath = Join-Path $cacheDirectory "runtime-data.png"
        New-Item -Path $cacheDirectory -ItemType Directory -Force | Out-Null
        Invoke-WebRequest -Uri $Script:BannerUrl -OutFile $downloadPath -UseBasicParsing -TimeoutSec 10
        return $downloadPath
    } catch {
        return $null
    }
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -TypeDefinition @"
using System.Collections.Concurrent;
using System.Diagnostics;

public static class SetupOutputBridge
{
    public static void Attach(Process process, ConcurrentQueue<string> queue)
    {
        process.OutputDataReceived += (sender, args) =>
        {
            if (args.Data != null) queue.Enqueue(args.Data);
        };
        process.ErrorDataReceived += (sender, args) =>
        {
            if (args.Data != null) queue.Enqueue("ERROR: " + args.Data);
        };
    }
}
"@
Start-SetupElevated
Initialize-SetupTransportSecurity

try {
    $Script:ResolvedWorker = Resolve-SetupWorker
} catch {
    if ($Unattended) { throw }
    [System.Windows.MessageBox]::Show(
        "The Windows configuration script could not be located or downloaded.`n`n$($_.Exception.Message)",
        "RunTime Data Windows Setup",
        [System.Windows.MessageBoxButton]::OK,
        [System.Windows.MessageBoxImage]::Error
    ) | Out-Null
    exit 1
}
$Script:ResolvedBanner = Resolve-SetupBanner

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RunTime Data Windows Setup" Width="1024" Height="716" MinWidth="680" MinHeight="470"
        WindowStartupLocation="CenterScreen" WindowState="Maximized" ResizeMode="CanResize"
        FontFamily="Segoe UI" Foreground="#122E49" FontSize="13">
    <Window.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#082947" Offset="0"/>
            <GradientStop Color="#005795" Offset="0.56"/>
            <GradientStop Color="#0089B9" Offset="1"/>
        </LinearGradientBrush>
    </Window.Background>
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="24,11"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
        </Style>
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#122E49"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Margin" Value="0,3,0,3"/>
        </Style>
        <Style TargetType="ComboBox">
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Padding" Value="8,4"/>
        </Style>
    </Window.Resources>

    <Border Background="#F5F8FC" Margin="18,12" CornerRadius="16"
            MaxWidth="1080" MaxHeight="650">
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="80"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="66"/>
        </Grid.RowDefinitions>
        <Border Background="White" CornerRadius="16,16,0,0" Padding="22,0"
                BorderBrush="#DFE7EF" BorderThickness="0,0,0,1">
            <Grid>
                <TextBlock x:Name="BannerFallback" Text="RunTime Data" FontSize="24"
                           FontWeight="Bold" VerticalAlignment="Center"/>
                <Image x:Name="BannerImage" Width="226" Height="64" HorizontalAlignment="Left"/>
                <Border Background="#EDF5FD" CornerRadius="18" HorizontalAlignment="Right"
                        VerticalAlignment="Center" Padding="14,7">
                    <TextBlock Text="RTD   /   Windows Setup" Foreground="#1763A0" FontWeight="Bold"/>
                </Border>
            </Grid>
        </Border>
        <Grid Grid.Row="1" Margin="24,14,24,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="0.92*"/>
                <ColumnDefinition Width="16"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <Border Grid.Column="0" Background="White" BorderBrush="#D6E1EB" BorderThickness="1" CornerRadius="12" Padding="16,14">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="Options">
                    <TextBlock Text="Setup options" FontSize="18" FontWeight="SemiBold"/>
                    <TextBlock Text="Windows settings and software for this PC."
                               Foreground="#50697E" TextWrapping="Wrap" FontSize="12" Margin="0,3,0,10"/>
                    <TextBlock Text="Configuration preset" Foreground="#52718D" FontSize="12" Margin="0,0,0,4"/>
                    <ComboBox x:Name="PresetChoice" SelectedIndex="0">
                        <ComboBoxItem Content="Aggressive" Tag="Aggressive"/>
                        <ComboBoxItem Content="Minimal" Tag="Minimal"/>
                        <ComboBoxItem Content="Leave Defaults" Tag="LeaveDefaults"/>
                    </ComboBox>
                    <TextBlock x:Name="PresetDescription" TextWrapping="Wrap" Foreground="#50697E"
                               FontSize="12" Margin="0,5,0,8"/>
                    <CheckBox x:Name="InstallSoftwareChoice" Content="Install standard RTD applications" IsChecked="True"/>
                    <CheckBox x:Name="GuestToolsChoice"
                              Content="Install virtual-machine guest tools"
                              ToolTip="Selected automatically when supported virtual-machine hardware is detected."/>
                    <CheckBox x:Name="ActivateChoice"
                              Content="Activate Windows and Office"
                              ToolTip="Runs KMS.cmd to activate Windows and Office."/>
                    <CheckBox x:Name="DodSecureChoice"
                              Content="Apply DOD Secure Defaults"
                              ToolTip="Applies DOD/STIG-oriented hardening. This can disable Windows services, protocols, remote access, and application features."/>
                    <CheckBox x:Name="SysprepChoice"
                              Content="Reseal for cloning (Sysprep/OOBE)"
                              ToolTip="Generalizes the installation and shuts down. The next boot asks for a user name and password."/>
                    <CheckBox x:Name="RestartChoice" Content="Restart automatically when finished"/>
                    <Border Background="#EDF5FD" CornerRadius="6" Padding="8" Margin="0,8,0,0">
                        <TextBlock Text="You can minimize this window while setup continues. Detailed logs are written to C:\RTD\log."
                                   Foreground="#334D65" TextWrapping="Wrap" FontSize="12"/>
                    </Border>
                </StackPanel>
                </ScrollViewer>
            </Border>

            <Border Grid.Column="2" Background="White" BorderBrush="#D6E1EB" BorderThickness="1" CornerRadius="12" Padding="16,14">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <TextBlock Text="Configuration progress" FontSize="18" FontWeight="SemiBold"/>
                    <TextBlock x:Name="CurrentStatus" TextWrapping="Wrap" Grid.Row="1" Text="Ready to configure this system."
                               Foreground="#50697E" FontSize="12" Margin="0,3,0,9"/>
                    <StackPanel Grid.Row="2">
                        <Grid Margin="0,0,0,8">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                            <Ellipse x:Name="InitializeDot" Width="13" Height="13" Fill="#CBD9E6"/>
                            <TextBlock x:Name="InitializeText" Grid.Column="1" Text="Preparing the environment" Foreground="#50697E"/>
                        </Grid>
                        <Grid Margin="0,0,0,8">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                            <Ellipse x:Name="TuningDot" Width="13" Height="13" Fill="#CBD9E6"/>
                            <TextBlock x:Name="TuningText" Grid.Column="1" Text="Applying Windows configuration" Foreground="#50697E"/>
                        </Grid>
                        <Grid Margin="0,0,0,8">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                            <Ellipse x:Name="SoftwareDot" Width="13" Height="13" Fill="#CBD9E6"/>
                            <TextBlock x:Name="SoftwareText" Grid.Column="1" Text="Installing guest tools and apps" Foreground="#50697E"/>
                        </Grid>
                        <Grid Margin="0,0,0,10">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                            <Ellipse x:Name="CompleteDot" Width="13" Height="13" Fill="#CBD9E6"/>
                            <TextBlock x:Name="CompleteText" Grid.Column="1" Text="Finalizing setup" Foreground="#50697E"/>
                        </Grid>
                        <ProgressBar x:Name="SetupProgress" Height="8" Minimum="0" Maximum="100" Value="0"
                                     Foreground="#006EC3" Background="#DFE7EF" BorderThickness="0"/>
                    </StackPanel>
                    <Border Grid.Row="3" Background="#F5F8FC" CornerRadius="6" Padding="9" Margin="0,10,0,0">
                        <TextBox x:Name="ActivityOutput" Background="Transparent" BorderThickness="0"
                                 Foreground="#334D65" FontFamily="Consolas" FontSize="12"
                                 IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
                    </Border>
                </Grid>
            </Border>
        </Grid>

        <Border Grid.Row="2" Background="White" CornerRadius="0,0,16,16"
                BorderBrush="#DFE7EF" BorderThickness="0,1,0,0" Padding="24,0">
        <Grid>
            <TextBlock x:Name="FooterStatus" Text="Administrative access ready" Margin="0,0,160,0" TextWrapping="Wrap"
                       VerticalAlignment="Center" Foreground="#50697E" FontSize="12"/>
            <TextBlock x:Name="AutomaticLabel" Visibility="Collapsed" Text="Automatic setup"
                       VerticalAlignment="Center" HorizontalAlignment="Right"
                       FontWeight="SemiBold" Foreground="#0067BC"/>
            <Button x:Name="StartButton" Content="Start setup" HorizontalAlignment="Right"
                    VerticalAlignment="Center" Background="#006EC3" Foreground="White" MinWidth="145"/>
        </Grid>
        </Border>
    </Grid>
    </Border>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$controlNames = @(
    "AutomaticLabel", "Options", "BannerFallback", "BannerImage", "PresetChoice", "PresetDescription", "InstallSoftwareChoice", "GuestToolsChoice", "ActivateChoice",
    "DodSecureChoice", "SysprepChoice", "RestartChoice",
    "CurrentStatus", "InitializeDot", "InitializeText", "TuningDot", "TuningText",
    "SoftwareDot", "SoftwareText", "CompleteDot", "CompleteText", "SetupProgress",
    "ActivityOutput", "FooterStatus", "StartButton"
)

foreach ($controlName in $controlNames) {
    Set-Variable -Name $controlName -Value $window.FindName($controlName) -Scope Script
}

$Script:SetupState = Read-SetupState
if (-not $PSBoundParameters.ContainsKey("Preset") -and [int]$Script:SetupState.Runs -gt 0) {
    $Preset = "LeaveDefaults"
}

if ($Script:ResolvedBanner) {
    try {
        $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
        # Match the wordmark crop in the Linux Software Bundles masthead.
        $bitmap.BeginInit()
        $bitmap.DecodePixelWidth = 306
        $bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bitmap.UriSource = New-Object System.Uri -ArgumentList $Script:ResolvedBanner
        $bitmap.EndInit()
        $crop = New-Object System.Windows.Int32Rect -ArgumentList 28,64,226,64
        $Script:BannerImage.Source = New-Object System.Windows.Media.Imaging.CroppedBitmap -ArgumentList $bitmap,$crop
        $Script:BannerFallback.Visibility = "Collapsed"
    } catch {
        # The text fallback remains visible when the image cannot be decoded.
    }
}

switch ($Preset) {
    "Minimal" { $Script:PresetChoice.SelectedIndex = 1 }
    "LeaveDefaults" { $Script:PresetChoice.SelectedIndex = 2 }
}

$Script:InstallSoftwareChoice.IsChecked = -not $SkipSoftware
$Script:GuestToolsChoice.IsChecked = ($Unattended -or (Test-SetupVirtualMachine)) -and -not $SkipGuestTools
$Script:DodSecureChoice.IsChecked = [bool]$ApplyDodSecureDefaults
$Script:SysprepChoice.IsChecked = (-not $Unattended) -and (-not $SkipSysprep) -and ([int]$Script:SetupState.Runs -eq 0) -and (-not (Test-SetupStateCompleted -Name "sysprep_reseal"))
$Script:RestartChoice.IsChecked = $Restart -and -not $Unattended
if ($Script:SysprepChoice.IsChecked) {
    $Script:RestartChoice.IsChecked = $false
    $Script:RestartChoice.IsEnabled = $false
    $Script:ActivateChoice.IsChecked = $false
    $Script:ActivateChoice.IsEnabled = $false
}

function Update-PresetDescription {
    # Explain the currently selected configuration preset.
    $selectedPreset = [string]$Script:PresetChoice.SelectedItem.Tag

    switch ($selectedPreset) {
        "Minimal" {
            $Script:PresetDescription.Text = "Keeps bundled applications while reducing telemetry, advertising, and background activity."
        }
        "LeaveDefaults" {
            $Script:PresetDescription.Text = "Leaves Windows settings and personalization unchanged. Selected applications and guest tools can still be installed."
        }
        default {
            $Script:PresetDescription.Text = "Removes consumer applications and applies performance-focused VM and VDI defaults."
        }
    }

}

function Set-SetupStep {
    # Reflect the active setup phase in the progress view.
    param(
        [ValidateSet("Initialize", "Tuning", "Software", "Complete")]
        [string]$Step,

        [ValidateSet("Pending", "Active", "Done", "Warning", "Skipped")]
        [string]$State
    )

    $dot = Get-Variable -Name "${Step}Dot" -ValueOnly -Scope Script
    $text = Get-Variable -Name "${Step}Text" -ValueOnly -Scope Script

    switch ($State) {
        "Active" {
            $dot.Fill = "#006EC3"
            $text.Foreground = "#0067BC"
            $text.FontWeight = "SemiBold"
        }
        "Done" {
            $dot.Fill = "#08735D"
            $text.Foreground = "#08735D"
            $text.FontWeight = "Normal"
        }
        "Warning" {
            $dot.Fill = "#AD520F"
            $text.Foreground = "#954709"
            $text.FontWeight = "Normal"
            $Script:CompletedWithWarnings = $true
        }
        "Skipped" {
            $dot.Fill = "#60758B"
            $text.Foreground = "#50697E"
            $text.FontWeight = "Normal"
        }
        default {
            $dot.Fill = "#CBD9E6"
            $text.Foreground = "#50697E"
            $text.FontWeight = "Normal"
        }
    }

}

function Add-SetupOutput {
    # Append worker messages to the visible log.
    param([string]$Line)

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return
    }
    $Script:ActivityOutput.AppendText($Line + [Environment]::NewLine)
    $Script:ActivityOutput.ScrollToEnd()
    try {
        New-Item -Path (Split-Path -Parent $Script:FrontendLog) -ItemType Directory -Force | Out-Null
        Add-Content -LiteralPath $Script:FrontendLog -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $Line) -Encoding UTF8
    } catch {
        # UI output remains available if persistent logging is temporarily unavailable.
    }
}

function Invoke-ConfiguredLicenseActivation {
    # Handle the configured licence activation step.
    $Script:CurrentStatus.Text = "Activating Windows and Office..."
    $Script:FooterStatus.Text = "Running KMS.cmd"
    Add-SetupOutput "Activating Windows and Office..."

    try {
        $output = & $env:ComSpec /d /c 'call "%CORE_DIR%\KMS.cmd" /K-WindowsOffice' 2>&1

        foreach ($line in @($output)) {
            Add-SetupOutput ([string]$line)
        }

        if ($LASTEXITCODE -eq 0) {
            return $true
        }

        Add-SetupOutput "Windows and Office activation failed with exit code $LASTEXITCODE."
        $Script:CompletedWithWarnings = $true
        return $false
    } catch {
        Add-SetupOutput "Windows and Office activation failed: $($_.Exception.Message)"
        $Script:CompletedWithWarnings = $true
        return $false
    }
}

function Invoke-SetupSysprep {
    # Request system preparation for the next boot.
    $sysprep = Join-Path $env:SystemRoot "System32\Sysprep\Sysprep.exe"
    $unattend = "C:\RTD\core\unattend.xml"
    if (-not (Test-Path -LiteralPath $sysprep -PathType Leaf)) {
        Add-SetupOutput "Sysprep was not found at '$sysprep'. The system was not resealed."
        $Script:CompletedWithWarnings = $true
        return $false
    }
    if (-not (Test-Path -LiteralPath $unattend -PathType Leaf)) {
        Add-SetupOutput "Sysprep answer file was not found at '$unattend'. The system was not resealed."
        $Script:CompletedWithWarnings = $true
        return $false
    }
    try {
        $parsedUnattend = [xml](Get-Content -LiteralPath $unattend -Raw -ErrorAction Stop)
        if (-not $parsedUnattend.unattend) {
            throw "The XML does not contain an unattend root element."
        }
    } catch {
        Add-SetupOutput "Sysprep answer file is not valid XML: $($_.Exception.Message)"
        $Script:CompletedWithWarnings = $true
        return $false
    }

    $Script:SysprepInProgress = $true
    $Script:CurrentStatus.Text = "Generalizing Windows and preparing the out-of-box experience..."
    $Script:FooterStatus.Text = "The system will shut down when Sysprep completes"
    Add-SetupOutput "Starting Sysprep with /generalize /oobe /shutdown /unattend:$unattend /quiet."
    try {
        $process = Start-Process -FilePath $sysprep -ArgumentList @("/generalize", "/oobe", "/shutdown", "/unattend:$unattend", "/quiet") -Wait -PassThru
        if ($process.ExitCode -ne 0) {
            throw "Sysprep exited with code $($process.ExitCode)."
        }
        Set-SetupStateCompleted -Name "sysprep_reseal"
        # Sysprep /shutdown cannot finish closing the interactive session while
        # this frontend still reports that resealing is in progress and rejects
        # its own close event.
        $Script:SysprepInProgress = $false
        Add-SetupOutput "Sysprep completed. Closing the setup frontend so Windows can shut down."
        return $true
    } catch {
        $Script:SysprepInProgress = $false
        $Script:CompletedWithWarnings = $true
        Add-SetupOutput "Sysprep failed: $($_.Exception.Message)"
        Add-SetupOutput "Review C:\Windows\System32\Sysprep\Panther\setuperr.log and setupact.log, resolve the reported package or servicing issue, and run Sysprep again."
        return $false
    }
}

function Read-SetupMarker {
    # Read the progress marker emitted by the worker.
    param([string]$Line)

    if ($Line -notmatch '^RTD_STEP:([^:]+):([^:]+)$') {
        return $false
    }

    $step = $Matches[1]
    $state = $Matches[2]

    switch ("$step`:$state") {
        "initialize:start" {
            Set-SetupStep "Initialize" "Active"
            $Script:CurrentStatus.Text = "Preparing folders, logs, and system checks..."
            $Script:SetupProgress.Value = 8
        }
        "initialize:done" {
            Set-SetupStep "Initialize" "Done"
            $Script:SetupProgress.Value = 20
        }
        "tuning:start" {
            Set-SetupStep "Tuning" "Active"
            $Script:CurrentStatus.Text = "Applying Windows configuration..."
            $Script:SetupProgress.Value = 32
        }
        "tuning:done" {
            Set-SetupStep "Tuning" "Done"
            $Script:SetupProgress.Value = 58
        }
        "tuning:skipped" {
            Set-SetupStep "Tuning" "Skipped"
            $Script:TuningText.Text = "Windows configuration left at defaults"
            $Script:SetupProgress.Value = 58
        }
        "software:start" {
            Set-SetupStep "Software" "Active"
            $Script:CurrentStatus.Text = "Installing standard applications and integration tools..."
            $Script:SetupProgress.Value = 66
        }
        "software:done" {
            Set-SetupStep "Software" "Done"
            $Script:SetupProgress.Value = 88
        }
        "software:warning" {
            Set-SetupStep "Software" "Warning"
            $Script:SetupProgress.Value = 88
        }
        "software:skipped" {
            Set-SetupStep "Software" "Skipped"
            $Script:SoftwareText.Text = "Application installation skipped"
            $Script:SetupProgress.Value = 88
        }
        "complete:start" {
            Set-SetupStep "Complete" "Active"
            $Script:CurrentStatus.Text = "Finalizing configuration and logs..."
            $Script:SetupProgress.Value = 94
        }
        "complete:warning" {
            Set-SetupStep "Complete" "Warning"
        }
        "complete:restart-required" {
            Set-SetupStep "Complete" "Done"
            $Script:CurrentStatus.Text = "Configuration complete. Restart Windows before final testing."
            $Script:FooterStatus.Text = "Restart recommended"
            $Script:SetupProgress.Value = 100
        }
        "complete:restart" {
            Set-SetupStep "Complete" "Done"
            $Script:CurrentStatus.Text = "Configuration complete. Windows is restarting..."
            $Script:SetupProgress.Value = 100
        }
        "complete:done" {
            Set-SetupStep "Complete" "Done"
            $Script:SetupProgress.Value = 100
        }
    }

    return $true
}

function Receive-SetupOutput {
    # Drain output from the running installer.
    param([int]$MaximumLines = 80)

    $line = $null
    $linesRead = 0

    while ($linesRead -lt $MaximumLines -and $Script:LineQueue.TryDequeue([ref]$line)) {
        if (-not (Read-SetupMarker $line)) {
            Add-SetupOutput $line
        }
        $line = $null
        $linesRead++
    }

}

function Complete-SetupFrontend {
    # Present the outcome and release frontend resources.
    param([int]$ExitCode)

    $Script:WorkerRunning = $false
    $Script:StartButton.IsEnabled = $true
    $Script:StartButton.Content = "Close"
    $Script:PresetChoice.IsEnabled = $false
    $Script:InstallSoftwareChoice.IsEnabled = $false
    $Script:GuestToolsChoice.IsEnabled = $false
    $Script:ActivateChoice.IsEnabled = $false
    $Script:DodSecureChoice.IsEnabled = $false
    $Script:SysprepChoice.IsEnabled = $false
    $Script:RestartChoice.IsEnabled = $false

    if ($ExitCode -ne 0) {
        Set-SetupStep "Complete" "Warning"
        $Script:CurrentStatus.Text = "Setup stopped with an error. Review the activity output and logs."
        $Script:FooterStatus.Text = "Worker exit code: $ExitCode"
        $Script:StartButton.Background = "#AD520F"
        Add-SetupOutput "Configuration process exited with code $ExitCode."
    } else {
        if ($Script:ActivateChoice.IsChecked) {
            Invoke-ConfiguredLicenseActivation | Out-Null
        }

        if ($Script:SysprepChoice.IsChecked) {
            if (Invoke-SetupSysprep) {
                Set-SetupStep "Complete" "Done"
                $Script:SetupProgress.Value = 100
                $Script:CurrentStatus.Text = "System resealed successfully. Waiting for Windows to shut down."
                $Script:FooterStatus.Text = "Ready to capture or clone after shutdown"
                $Script:StartButton.IsEnabled = $true
                $Script:StartButton.Content = "Close"
                $window.Close()
                return
            }
        }
    }

    if ($ExitCode -eq 0 -and $Script:CompletedWithWarnings) {
        $Script:SetupProgress.Value = 100
        $Script:CurrentStatus.Text = "Setup completed with warnings. Review the log for unresolved items."
        $Script:FooterStatus.Text = "Completed with warnings"
        $Script:StartButton.Background = "#AD520F"
    } elseif ($ExitCode -eq 0) {
        Set-SetupStep "Complete" "Done"
        $Script:SetupProgress.Value = 100
        $Script:CurrentStatus.Text = "Windows setup completed successfully."
        $Script:FooterStatus.Text = "Setup complete"
        $Script:StartButton.Background = "#08735D"
    }

    if ($ExitCode -eq 0 -and $Script:RestartChoice.IsChecked -and $Script:ActivateChoice.IsChecked -and -not $Script:SysprepChoice.IsChecked) {
        try {
            Add-SetupOutput "Activation attempt complete. Windows will restart in 5 seconds."
            $Script:CurrentStatus.Text = "Setup complete. Windows is restarting..."
            $Script:FooterStatus.Text = "Restart scheduled"
            Start-Process -FilePath (Join-Path $env:SystemRoot "System32\shutdown.exe") -ArgumentList @("/r", "/t", "5", "/d", "p:2:4") | Out-Null
        } catch {
            $Script:CompletedWithWarnings = $true
            Add-SetupOutput "Windows could not be restarted automatically: $($_.Exception.Message)"
            $Script:FooterStatus.Text = "Restart Windows manually"
        }
    }
}

function Start-SetupWorker {
    # Start the configuration worker with the selected arguments.
    if ($Script:WorkerRunning) {
        return
    }

    if ($Script:AutoStartTimer) {
        $Script:AutoStartTimer.Stop()
        $Script:AutoStartTimer = $null
    }

    $selectedPreset = [string]$Script:PresetChoice.SelectedItem.Tag
    $selectedPresetDisplay = [string]$Script:PresetChoice.SelectedItem.Content
    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", ('"{0}"' -f $Script:ResolvedWorker),
        "-Preset", $selectedPreset,
        "-SkipSysprep"
    )
    if (-not $Script:InstallSoftwareChoice.IsChecked) {
        $arguments += "-SkipSoftware"
    }
    if (-not $Script:GuestToolsChoice.IsChecked) {
        $arguments += "-SkipGuestTools"
    }
    if ($Script:DodSecureChoice.IsChecked) {
        $arguments += "-ApplyDodSecureDefaults"
    }
    if ($Script:RestartChoice.IsChecked -and -not $Script:ActivateChoice.IsChecked -and -not $Script:SysprepChoice.IsChecked) {
        $arguments += "-Restart"
    }

    $processInfo = New-Object System.Diagnostics.ProcessStartInfo
    $processInfo.FileName = Join-Path $PSHOME "powershell.exe"
    $processInfo.Arguments = $arguments -join " "
    $processInfo.WorkingDirectory = Split-Path -Parent $Script:ResolvedWorker
    $processInfo.UseShellExecute = $false
    $processInfo.CreateNoWindow = $true
    $processInfo.RedirectStandardOutput = $true
    $processInfo.RedirectStandardError = $true

    $Script:WorkerProcess = New-Object System.Diagnostics.Process
    $Script:WorkerProcess.StartInfo = $processInfo
    [SetupOutputBridge]::Attach($Script:WorkerProcess, $Script:LineQueue)

    try {
        if (-not $Script:WorkerProcess.Start()) {
            throw "The configuration process did not start."
        }
        $Script:WorkerProcess.BeginOutputReadLine()
        $Script:WorkerProcess.BeginErrorReadLine()
        $Script:WorkerRunning = $true
        $Script:CompletedWithWarnings = $false
        $Script:PresetChoice.IsEnabled = $false
        $Script:InstallSoftwareChoice.IsEnabled = $false
        $Script:GuestToolsChoice.IsEnabled = $false
        $Script:ActivateChoice.IsEnabled = $false
        $Script:DodSecureChoice.IsEnabled = $false
        $Script:SysprepChoice.IsEnabled = $false
        $Script:RestartChoice.IsEnabled = $false
        $Script:StartButton.IsEnabled = $false
        $Script:StartButton.Content = "Setup running"
        $Script:FooterStatus.Text = "Do not turn off this computer"
        $Script:ActivityOutput.Clear()
        Add-SetupOutput "Starting $selectedPresetDisplay Windows configuration..."
    } catch {
        if ($Unattended) {
            Add-SetupOutput "Could not start the worker: $($_.Exception.Message)"
            $window.Close()
            return
        }
        $Script:CurrentStatus.Text = "The configuration process could not be started."
        $Script:FooterStatus.Text = $_.Exception.Message
        $Script:StartButton.IsEnabled = $true
        $Script:StartButton.Content = "Try again"
        Set-SetupStep "Initialize" "Warning"
    }
}

$Script:PresetChoice.Add_SelectionChanged({ Update-PresetDescription })
$Script:SysprepChoice.Add_Checked({
    $Script:RestartChoice.IsChecked = $false
    $Script:RestartChoice.IsEnabled = $false
    $Script:ActivateChoice.IsChecked = $false
    $Script:ActivateChoice.IsEnabled = $false
})
$Script:SysprepChoice.Add_Unchecked({
    if (-not $Script:WorkerRunning) {
        $Script:RestartChoice.IsEnabled = $true
        $Script:ActivateChoice.IsEnabled = $true
    }
})
$Script:StartButton.Add_Click({
    if ($Script:StartButton.Content -eq "Close") {
        $window.Close()
    } else {
        if ($Script:DodSecureChoice.IsChecked) {
            $confirmation = [System.Windows.MessageBox]::Show(
                "DOD secure defaults apply extensive STIG-oriented hardening. They may disable services, legacy protocols, remote access, or application features and can require additional site-specific configuration.`n`nContinue with DOD secure defaults?",
                "Confirm DOD security hardening",
                [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]::Warning
            )
            if ($confirmation -ne [System.Windows.MessageBoxResult]::Yes) {
                return
            }
        }
        if ($Script:SysprepChoice.IsChecked) {
            $confirmation = [System.Windows.MessageBox]::Show(
                "After setup, Sysprep will generalize this installation and shut down the computer.`n`nThe next boot will start the Windows out-of-box experience and request a new user account. Activation must be performed on the deployed clone after OOBE. Continue?",
                "Confirm system reseal",
                [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]::Warning
            )
            if ($confirmation -ne [System.Windows.MessageBoxResult]::Yes) {
                return
            }
        }
        Start-SetupWorker
    }
})

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(120)
$timer.Add_Tick({
    Receive-SetupOutput

    if ($Script:WorkerRunning -and $Script:WorkerProcess.HasExited) {
        $Script:WorkerProcess.WaitForExit()
        Receive-SetupOutput -MaximumLines 10000
        $Script:WorkerExit = $Script:WorkerProcess.ExitCode
        Complete-SetupFrontend $Script:WorkerExit
        if ($Unattended) { $window.Close() }
    }
})
$timer.Start()

$window.Add_Closing({
    param($sender, $eventArgs)
    if ($Script:WorkerRunning -or $Script:SysprepInProgress) {
        $eventArgs.Cancel = $true
        if ($Unattended) { return }
        [System.Windows.MessageBox]::Show(
            "Windows configuration or system resealing is still running. Minimize this window and allow the current operation to finish.",
            "RunTime Data setup is still running",
            [System.Windows.MessageBoxButton]::OK,
            [System.Windows.MessageBoxImage]::Warning
        ) | Out-Null
    }
})

Update-PresetDescription
if ($Unattended) {
    # The wizard already owns the selections. Do not start a second countdown
    # or ask for confirmation, and never let this frontend seal the builder.
    $Script:Options.IsEnabled = $false
    $Script:AutomaticLabel.Visibility = "Visible"
    $Script:StartButton.Visibility = "Collapsed"
    foreach ($choice in @($Script:ActivateChoice, $Script:SysprepChoice, $Script:RestartChoice)) {
        $choice.Visibility = "Collapsed"
    }
    if (-not $ApplyDodSecureDefaults) { $Script:DodSecureChoice.Visibility = "Collapsed" }
    $Script:StartButton.IsEnabled = $false
    $window.Add_ContentRendered({
        if (-not $Script:WorkerProcess) { Start-SetupWorker }
    })
} elseif ($AutoStart) {
    $window.Add_ContentRendered({
        if ($Script:AutoStartTimer) {
            return
        }

        $Script:FooterStatus.Text = "Setup starts automatically in 05:00"
        $Script:AutoStartTimer = New-Object System.Windows.Threading.DispatcherTimer
        $Script:AutoStartTimer.Interval = [TimeSpan]::FromSeconds(1)
        $Script:AutoStartTimer.Add_Tick({
            if ($Script:WorkerRunning) {
                $Script:AutoStartTimer.Stop()
                $Script:AutoStartTimer = $null
                return
            }

            $Script:AutoStartRemainingSeconds--
            if ($Script:AutoStartRemainingSeconds -le 0) {
                $Script:AutoStartTimer.Stop()
                $Script:AutoStartTimer = $null
                Start-SetupWorker
                return
            }

            $minutes = [Math]::Floor($Script:AutoStartRemainingSeconds / 60)
            $seconds = $Script:AutoStartRemainingSeconds % 60
            $Script:FooterStatus.Text = "Setup starts automatically in {0:00}:{1:00}" -f $minutes, $seconds
        })
        $Script:AutoStartTimer.Start()
    })
}
$window.ShowDialog() | Out-Null
$timer.Stop()
if ($Unattended) { exit $Script:WorkerExit }
