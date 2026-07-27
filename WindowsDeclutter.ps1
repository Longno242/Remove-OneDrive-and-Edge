#Requires -Version 5.1
<#
.SYNOPSIS
  Windows Declutter - polished GUI to wipe OneDrive and/or remove Microsoft Edge.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

# Elevate
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
    IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-STA -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

# WPF needs STA
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    Start-Process powershell.exe -ArgumentList "-STA -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Xaml

$script:Sync = [hashtable]::Synchronized(@{
    DoOneDrive = $true
    DoEdge     = $true
    Running    = $false
})

function Write-UiLog {
    param([string]$Message, [string]$Level = 'info')
    $ts = Get-Date -Format 'HH:mm:ss'
    $color = switch ($Level) {
        'ok'    { '#6CCB8A' }
        'warn'  { '#FCE100' }
        'error' { '#FF99A4' }
        'step'  { '#60CDFF' }
        default { '#9A9A9A' }
    }
    $prefix = switch ($Level) {
        'ok'    { 'OK' }
        'warn'  { '!!' }
        'error' { 'XX' }
        'step'  { '..' }
        default { '  ' }
    }
    $line = "[$ts] [$prefix] $Message"
    if ($script:Window) {
        $script:Window.Dispatcher.Invoke([action]{
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = $line
            $tb.FontFamily = New-Object System.Windows.Media.FontFamily('Cascadia Mono, Consolas')
            $tb.FontSize = 12
            $tb.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
            $tb.TextWrapping = 'Wrap'
            $tb.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString($color)
            [void]$script:LogPanel.Children.Add($tb)
            $script:LogScroll.ScrollToEnd()
            $script:StatusText.Text = $Message
        })
    }
}

function Remove-PathForce {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        Takeown /F $Path /R /D Y 2>$null | Out-Null
        icacls $Path /grant Administrators:F /T /C /Q 2>$null | Out-Null
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
        Write-UiLog "Deleted: $Path" 'step'
        return $true
    } catch {
        # Retry after attribute strip
        try {
            Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
                ForEach-Object { $_.Attributes = 'Normal' }
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-UiLog "Deleted: $Path" 'step'
            return $true
        } catch {
            Write-UiLog "Could not fully delete: $Path ($($_.Exception.Message))" 'warn'
            return $false
        }
    }
}

function Move-FolderContents {
    param([string]$Source, [string]$Dest)
    if (-not (Test-Path -LiteralPath $Source)) { return }
    if (-not (Test-Path -LiteralPath $Dest)) {
        New-Item -ItemType Directory -Path $Dest -Force | Out-Null
    }
    Get-ChildItem -LiteralPath $Source -Force -ErrorAction SilentlyContinue | ForEach-Object {
        $item = $_
        $target = Join-Path $Dest $item.Name
        try {
            if (Test-Path -LiteralPath $target) {
                if ($item.PSIsContainer) {
                    Move-FolderContents -Source $item.FullName -Dest $target
                } else {
                    $base = [IO.Path]::GetFileNameWithoutExtension($item.Name)
                    $ext = $item.Extension
                    $i = 1
                    while (Test-Path -LiteralPath $target) {
                        $target = Join-Path $Dest "$base ($i)$ext"
                        $i++
                    }
                    Move-Item -LiteralPath $item.FullName -Destination $target -Force -ErrorAction Stop
                }
            } else {
                Move-Item -LiteralPath $item.FullName -Destination $target -Force -ErrorAction Stop
            }
        } catch {
            Write-UiLog "Move failed $($item.Name): $($_.Exception.Message)" 'warn'
        }
    }
}

function Invoke-OneDriveWipe {
    Write-UiLog 'OneDrive wipe starting...' 'ok'
    $userProfile = $env:USERPROFILE

    Write-UiLog 'Stopping OneDrive processes...'
    @('OneDrive','OneDriveSetup','FileCoAuth','OneDriveStandaloneUpdater') | ForEach-Object {
        Get-Process -Name $_ -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 800

    # Collect every OneDrive root before uninstall
    $odRoots = @(Get-ChildItem -Path $userProfile -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'OneDrive*' } |
        Select-Object -ExpandProperty FullName)

    $folderNames = @('Desktop','Documents','Pictures','Music','Videos','Downloads','3D Objects','Templates','Camera Roll','Screenshots')

    Write-UiLog 'Saving known folders to local profile (so Desktop/Docs are not lost)...'
    foreach ($name in $folderNames) {
        $local = Join-Path $userProfile $name
        if (-not (Test-Path $local)) { New-Item -ItemType Directory -Path $local -Force | Out-Null }
        foreach ($root in $odRoots) {
            $src = Join-Path $root $name
            if (Test-Path -LiteralPath $src) {
                Write-UiLog "Recovering OneDrive\$name -> $name" 'step'
                Move-FolderContents -Source $src -Dest $local
            }
        }
    }

    # Shell folder redirects
    Write-UiLog 'Pointing Windows folders at local paths...'
    $shellFolders = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $shellFolders2 = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'
    $map = @{
        'Desktop'   = 'Desktop'
        'Personal'  = 'Documents'
        'My Pictures' = 'Pictures'
        'My Music'  = 'Music'
        'My Video'  = 'Videos'
        '{374DE290-123F-4565-9164-39C4925E467B}' = 'Downloads'
        '{F42EE2D3-909F-4907-8871-4C2FCAB5953E}' = 'Documents'
        '{0DDD015D-B06C-45D5-8C4C-F59713854639}' = 'Pictures'
        '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}' = 'Desktop'
        '{4BD8D571-6D19-48D3-BE97-422220080E43}' = 'Music'
        '{18989B1D-99B5-455B-841C-AB7C74E4DDFC}' = 'Videos'
    }
    foreach ($key in $map.Keys) {
        $folder = $map[$key]
        $expand = "%USERPROFILE%\$folder"
        $absolute = Join-Path $userProfile $folder
        New-ItemProperty -Path $shellFolders -Name $key -PropertyType ExpandString -Value $expand -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $shellFolders2 -Name $key -Value $absolute -ErrorAction SilentlyContinue
    }

    # Policies
    Write-UiLog 'Blocking OneDrive sync permanently...'
    foreach ($policy in @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive',
        'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'
    )) {
        if (-not (Test-Path $policy)) { New-Item -Path $policy -Force | Out-Null }
    }
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC' -PropertyType DWord -Value 1 -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSync' -PropertyType DWord -Value 1 -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive' -Name 'KFMBlockOptIn' -PropertyType DWord -Value 1 -Force | Out-Null
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive' -Name 'DisablePersonalSync' -PropertyType DWord -Value 1 -Force -ErrorAction SilentlyContinue | Out-Null

    Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'OneDrive' -ErrorAction SilentlyContinue

    $clsid = 'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
    if (-not (Test-Path $clsid)) { New-Item -Path $clsid -Force | Out-Null }
    New-ItemProperty -Path $clsid -Name 'System.IsPinnedToNameSpaceTree' -PropertyType DWord -Value 0 -Force | Out-Null

    # Uninstall OneDrive
    Write-UiLog 'Uninstalling OneDrive...'
    foreach ($setup in @(
        "$env:SystemRoot\System32\OneDriveSetup.exe",
        "$env:SystemRoot\SysWOW64\OneDriveSetup.exe"
    )) {
        if (Test-Path $setup) {
            Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -ErrorAction SilentlyContinue
            Write-UiLog "Ran uninstall: $setup" 'step'
            break
        }
    }
    Get-AppxPackage -Name '*OneDrive*' -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue
    Get-AppxPackage -AllUsers -Name '*OneDrive*' -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue

    Start-Sleep -Seconds 1
    @('OneDrive','OneDriveSetup','FileCoAuth') | ForEach-Object {
        Get-Process -Name $_ -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    # WIPE all OneDrive files/folders from the machine
    Write-UiLog 'Deleting all OneDrive files and leftover folders...' 'ok'
    $wipeList = New-Object System.Collections.Generic.List[string]
    foreach ($r in $odRoots) { [void]$wipeList.Add($r) }

    # Re-scan in case uninstall left paths
    Get-ChildItem -Path $userProfile -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'OneDrive*' } |
        ForEach-Object { [void]$wipeList.Add($_.FullName) }

    @(
        (Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive'),
        (Join-Path $env:LOCALAPPDATA 'OneDrive'),
        (Join-Path $env:APPDATA 'Microsoft\OneDrive'),
        (Join-Path $env:ProgramData 'Microsoft OneDrive'),
        (Join-Path $env:ProgramData 'Microsoft\OneDrive'),
        (Join-Path ${env:ProgramFiles} 'Microsoft OneDrive'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft OneDrive'),
        (Join-Path $env:USERPROFILE 'AppData\Local\Microsoft\OneDrive')
    ) | ForEach-Object { if ($_ -and (Test-Path $_)) { [void]$wipeList.Add($_) } }

    # Common alternate locations
    @('C:\OneDriveTemp', "$env:SystemDrive\OneDriveTemp") | ForEach-Object {
        if (Test-Path $_) { [void]$wipeList.Add($_) }
    }

    $wipeList | Select-Object -Unique | ForEach-Object {
        Remove-PathForce -Path $_
    }

    # Scheduled tasks
    Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskName -match 'OneDrive' } |
        ForEach-Object {
            Unregister-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
            Write-UiLog "Removed task: $($_.TaskName)" 'step'
        }

    Write-UiLog 'Restarting Explorer...'
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Start-Process explorer.exe

    Write-UiLog 'OneDrive fully wiped from this PC' 'ok'
}

function Invoke-EdgeRemoval {
    Write-UiLog 'Edge removal starting...' 'ok'
    Write-UiLog 'WebView2 is kept (other apps need it)' 'warn'

    @('msedge','msedgewebview2','MicrosoftEdgeUpdate','MicrosoftEdge') | ForEach-Object {
        Get-Process -Name $_ -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    $setups = @()
    foreach ($base in @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application",
        "$env:ProgramFiles\Microsoft\Edge\Application"
    )) {
        if (Test-Path $base) {
            Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                $s = Join-Path $_.FullName 'Installer\setup.exe'
                if (Test-Path $s) { $setups += $s }
            }
        }
    }

    foreach ($setup in ($setups | Select-Object -Unique)) {
        Write-UiLog "Uninstalling Edge via setup.exe..." 'step'
        Start-Process -FilePath $setup -ArgumentList '--uninstall','--system-level','--verbose-logging','--force-uninstall' -Wait -ErrorAction SilentlyContinue
    }

    Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'Microsoft\.MicrosoftEdge(\.Stable)?$' } |
        ForEach-Object { Remove-AppxPackage -Package $_.PackageFullName -ErrorAction SilentlyContinue }

    foreach ($svc in @('edgeupdate','edgeupdatem','MicrosoftEdgeElevationService')) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if ($s) {
            Stop-Service $svc -Force -ErrorAction SilentlyContinue
            Set-Service $svc -StartupType Disabled -ErrorAction SilentlyContinue
            Write-UiLog "Disabled service: $svc" 'step'
        }
    }

    Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskName -match 'MicrosoftEdge|EdgeUpdate' } |
        ForEach-Object {
            Disable-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -ErrorAction SilentlyContinue | Out-Null
        }

    $update = 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate'
    if (-not (Test-Path $update)) { New-Item -Path $update -Force | Out-Null }
    New-ItemProperty -Path $update -Name 'DoNotUpdateToEdgeWithChromium' -PropertyType DWord -Value 1 -Force | Out-Null

    $edgePolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate'
    if (-not (Test-Path $edgePolicy)) { New-Item -Path $edgePolicy -Force | Out-Null }
    New-ItemProperty -Path $edgePolicy -Name 'UpdateDefault' -PropertyType DWord -Value 0 -Force | Out-Null
    New-ItemProperty -Path $edgePolicy -Name 'InstallDefault' -PropertyType DWord -Value 0 -Force | Out-Null

    @(
        "$env:Public\Desktop\Microsoft Edge.lnk",
        "$env:USERPROFILE\Desktop\Microsoft Edge.lnk",
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk",
        "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk"
    ) | ForEach-Object { if (Test-Path $_) { Remove-Item $_ -Force -ErrorAction SilentlyContinue } }

    foreach ($dir in @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge",
        "$env:ProgramFiles\Microsoft\Edge",
        "${env:ProgramFiles(x86)}\Microsoft\EdgeUpdate",
        "$env:ProgramFiles\Microsoft\EdgeUpdate"
    )) {
        Remove-PathForce -Path $dir | Out-Null
    }

    Write-UiLog 'Edge removal complete' 'ok'
}

# ─── WPF UI ──────────────────────────────────────────────────────────────────
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Windows Declutter"
        Height="640" Width="720"
        MinHeight="560" MinWidth="640"
        WindowStartupLocation="CenterScreen"
        Background="#1C1C1C"
        FontFamily="Segoe UI Variable Text, Segoe UI">

  <Window.Resources>
    <SolidColorBrush x:Key="Accent" Color="#60CDFF"/>
    <SolidColorBrush x:Key="TextPrimary" Color="#FFFFFF"/>
    <SolidColorBrush x:Key="TextSecondary" Color="#9A9A9A"/>
    <SolidColorBrush x:Key="Surface" Color="#2B2B2B"/>
    <SolidColorBrush x:Key="SurfaceAlt" Color="#242424"/>
    <SolidColorBrush x:Key="Stroke" Color="#3A3A3A"/>

    <Style x:Key="RowBtn" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="16,10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}"
                    CornerRadius="6" Padding="{TemplateBinding Padding}"
                    BorderBrush="#3A3A3A" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#333333"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="RunBtn" TargetType="Button">
      <Setter Property="Background" Value="#60CDFF"/>
      <Setter Property="Foreground" Value="#000000"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="28,12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}"
                    CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#7AD7FF"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid Margin="0">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Padding="28,22,28,18" BorderBrush="#2F2F2F" BorderThickness="0,0,0,1">
      <DockPanel>
        <StackPanel>
          <TextBlock Text="Declutter" FontSize="26" FontWeight="SemiBold" Foreground="#FFFFFF"/>
          <TextBlock Text="Remove OneDrive and Edge from this PC" FontSize="13"
                     Foreground="#9A9A9A" Margin="0,4,0,0"/>
        </StackPanel>
        <Border DockPanel.Dock="Right" Background="#1F3D2A" CornerRadius="4"
                Padding="10,4" VerticalAlignment="Center" HorizontalAlignment="Right">
          <TextBlock Text="Administrator" FontSize="11" Foreground="#6CCB8A"/>
        </Border>
      </DockPanel>
    </Border>

    <!-- Options - settings-list style, not fat cards -->
    <StackPanel Grid.Row="1" Margin="28,20,28,8">
      <TextBlock Text="Choose what to remove" FontSize="12" FontWeight="SemiBold"
                 Foreground="#9A9A9A" Margin="0,0,0,10"/>

      <Border Background="#2B2B2B" CornerRadius="8" BorderBrush="#3A3A3A" BorderThickness="1">
        <StackPanel>
          <!-- OneDrive row -->
          <Border Name="CardOneDrive" Background="Transparent" Cursor="Hand" Padding="18,16">
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <StackPanel Margin="0,0,24,0">
                <TextBlock Text="OneDrive" FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                <TextBlock TextWrapping="Wrap" Margin="0,4,0,0" FontSize="12" Foreground="#9A9A9A"
                           Text="Move known folders local, uninstall OneDrive, then delete every OneDrive file left on disk."/>
              </StackPanel>
              <Border Grid.Column="1" Name="ToggleOdTrack" Width="44" Height="24" CornerRadius="12"
                      Background="#60CDFF" VerticalAlignment="Center">
                <Ellipse Name="ToggleOdThumb" Width="18" Height="18" Fill="#000000"
                         HorizontalAlignment="Right" Margin="3"/>
              </Border>
            </Grid>
          </Border>

          <Rectangle Height="1" Fill="#3A3A3A"/>

          <!-- Edge row -->
          <Border Name="CardEdge" Background="Transparent" Cursor="Hand" Padding="18,16">
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <StackPanel Margin="0,0,24,0">
                <TextBlock Text="Microsoft Edge" FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                <TextBlock TextWrapping="Wrap" Margin="0,4,0,0" FontSize="12" Foreground="#9A9A9A"
                           Text="Uninstall Edge, disable Edge Update, remove shortcuts. WebView2 is kept."/>
              </StackPanel>
              <Border Grid.Column="1" Name="ToggleEdgeTrack" Width="44" Height="24" CornerRadius="12"
                      Background="#60CDFF" VerticalAlignment="Center">
                <Ellipse Name="ToggleEdgeThumb" Width="18" Height="18" Fill="#000000"
                         HorizontalAlignment="Right" Margin="3"/>
              </Border>
            </Grid>
          </Border>
        </StackPanel>
      </Border>

      <StackPanel Orientation="Horizontal" Margin="0,10,0,0">
        <Button Name="BtnBoth" Style="{StaticResource RowBtn}" Content="Select both" Margin="0,0,8,0"/>
        <Button Name="BtnNone" Style="{StaticResource RowBtn}" Content="Select none"/>
      </StackPanel>
    </StackPanel>

    <!-- Log fills middle -->
    <Grid Grid.Row="2" Margin="28,8,28,12">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>
      <DockPanel Grid.Row="0" Margin="0,0,0,8">
        <TextBlock Text="Activity" FontSize="12" FontWeight="SemiBold" Foreground="#9A9A9A"/>
        <TextBlock Name="StatusText" DockPanel.Dock="Right" HorizontalAlignment="Right"
                   Text="Ready" FontSize="12" Foreground="#60CDFF"/>
      </DockPanel>
      <Border Grid.Row="1" Background="#242424" CornerRadius="8"
              BorderBrush="#3A3A3A" BorderThickness="1" Padding="14">
        <ScrollViewer Name="LogScroll" VerticalScrollBarVisibility="Auto"
                      HorizontalScrollBarVisibility="Disabled">
          <StackPanel Name="LogPanel"/>
        </ScrollViewer>
      </Border>
    </Grid>

    <!-- Footer actions - fixed height bar -->
    <Border Grid.Row="3" Background="#242424" BorderBrush="#2F2F2F" BorderThickness="0,1,0,0" Padding="28,16">
      <DockPanel>
        <Button Name="BtnClose" Style="{StaticResource RowBtn}" Content="Close" DockPanel.Dock="Left"/>
        <Button Name="BtnRun" Style="{StaticResource RunBtn}" Content="Run selected"
                DockPanel.Dock="Right" HorizontalAlignment="Right" MinWidth="150"/>
      </DockPanel>
    </Border>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$script:Window = [Windows.Markup.XamlReader]::Load($reader)

$script:LogPanel = $script:Window.FindName('LogPanel')
$script:LogScroll = $script:Window.FindName('LogScroll')
$script:StatusText = $script:Window.FindName('StatusText')
$cardOd = $script:Window.FindName('CardOneDrive')
$cardEdge = $script:Window.FindName('CardEdge')
$togOdTrack = $script:Window.FindName('ToggleOdTrack')
$togOdThumb = $script:Window.FindName('ToggleOdThumb')
$togEdgeTrack = $script:Window.FindName('ToggleEdgeTrack')
$togEdgeThumb = $script:Window.FindName('ToggleEdgeThumb')
$btnRun = $script:Window.FindName('BtnRun')
$btnBoth = $script:Window.FindName('BtnBoth')
$btnNone = $script:Window.FindName('BtnNone')
$btnClose = $script:Window.FindName('BtnClose')

$brushOn  = [Windows.Media.BrushConverter]::new().ConvertFromString('#60CDFF')
$brushOff = [Windows.Media.BrushConverter]::new().ConvertFromString('#5A5A5A')
$thumbOn  = [Windows.Media.BrushConverter]::new().ConvertFromString('#000000')
$thumbOff = [Windows.Media.BrushConverter]::new().ConvertFromString('#C8C8C8')

function Update-ToggleVisual {
    param($On, $Track, $Thumb)
    if ($On) {
        $Track.Background = $brushOn
        $Thumb.Fill = $thumbOn
        $Thumb.HorizontalAlignment = 'Right'
    } else {
        $Track.Background = $brushOff
        $Thumb.Fill = $thumbOff
        $Thumb.HorizontalAlignment = 'Left'
    }
}

function Set-OneDriveToggle([bool]$On) {
    $script:Sync.DoOneDrive = $On
    Update-ToggleVisual -On $On -Track $togOdTrack -Thumb $togOdThumb
}

function Set-EdgeToggle([bool]$On) {
    $script:Sync.DoEdge = $On
    Update-ToggleVisual -On $On -Track $togEdgeTrack -Thumb $togEdgeThumb
}

Set-OneDriveToggle $true
Set-EdgeToggle $true

$cardOd.Add_MouseLeftButtonUp({ Set-OneDriveToggle (-not $script:Sync.DoOneDrive) })
$cardEdge.Add_MouseLeftButtonUp({ Set-EdgeToggle (-not $script:Sync.DoEdge) })
$togOdTrack.Add_MouseLeftButtonUp({
    $_.Handled = $true
    Set-OneDriveToggle (-not $script:Sync.DoOneDrive)
})
$togEdgeTrack.Add_MouseLeftButtonUp({
    $_.Handled = $true
    Set-EdgeToggle (-not $script:Sync.DoEdge)
})

$btnBoth.Add_Click({ Set-OneDriveToggle $true; Set-EdgeToggle $true })
$btnNone.Add_Click({ Set-OneDriveToggle $false; Set-EdgeToggle $false })
$btnClose.Add_Click({ $script:Window.Close() })

$btnRun.Add_Click({
    if ($script:Sync.Running) { return }
    if (-not $script:Sync.DoOneDrive -and -not $script:Sync.DoEdge) {
        [Windows.MessageBox]::Show('Turn on at least one option.', 'Nothing selected', 'OK', 'Information') | Out-Null
        return
    }

    $bits = @()
    if ($script:Sync.DoOneDrive) { $bits += 'Wipe all OneDrive files from this PC (after recovering Desktop/Docs/Pictures locally)' }
    if ($script:Sync.DoEdge) { $bits += 'Remove Microsoft Edge' }
    $msg = "This will:`n`n - " + ($bits -join "`n - ") + "`n`nContinue?"
    $r = [Windows.MessageBox]::Show($msg, 'Confirm', 'YesNo', 'Warning')
    if ($r -ne 'Yes') { return }

    $script:Sync.Running = $true
    $btnRun.IsEnabled = $false
    $btnBoth.IsEnabled = $false
    $btnNone.IsEnabled = $false
    $script:LogPanel.Children.Clear()

    $doOd = $script:Sync.DoOneDrive
    $doEdge = $script:Sync.DoEdge

    $script:Window.Cursor = [System.Windows.Input.Cursors]::Wait

    try {
        if ($doOd) { Invoke-OneDriveWipe }
        if ($doEdge) { Invoke-EdgeRemoval }
        Write-UiLog 'All selected tasks finished. Reboot recommended.' 'ok'
        $script:StatusText.Text = 'Done - reboot recommended'
        [Windows.MessageBox]::Show('Finished. Restart your PC for a clean finish.', 'Complete', 'OK', 'Information') | Out-Null
    } catch {
        Write-UiLog $_.Exception.Message 'error'
        [Windows.MessageBox]::Show($_.Exception.Message, 'Error', 'OK', 'Error') | Out-Null
    } finally {
        $script:Window.Cursor = [System.Windows.Input.Cursors]::Arrow
        $script:Sync.Running = $false
        $btnRun.IsEnabled = $true
        $btnBoth.IsEnabled = $true
        $btnNone.IsEnabled = $true
    }
})

Write-UiLog 'Ready. Toggle options, then Run selected.'
[void]$script:Window.ShowDialog()
