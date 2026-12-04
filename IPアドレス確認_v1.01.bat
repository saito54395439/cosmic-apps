<# : batch part (ASCII only)
@echo off
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$f='%~f0'; & ([scriptblock]::Create((Get-Content -LiteralPath $f -Encoding UTF8 -Raw))) $f '%~1'"
exit /b
#>
#  IPアドレス確認  (株式会社コスミック)
$ErrorActionPreference = 'Stop'
trap {
  try { Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show("エラーが出ました。`n$($_.Exception.Message)", 'IPアドレス確認', 'OK', 'Error') } catch {}
  break
}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$AppVersion = 'v1.01'
$AppHours   = '約1.5時間'

# 起動のしかた:  $args[0] = このファイルの場所, $args[1] = '/register' なら登録だけして終わる
$BatPath = $null
if ($args.Count -ge 1 -and $args[0]) { $BatPath = [string]$args[0] }
$Mode = ''
if ($args.Count -ge 2 -and $args[1]) { $Mode = ([string]$args[1]).Trim().ToLower() }
$BaseDir = if ($BatPath) { Split-Path -Parent $BatPath } else { (Get-Location).Path }
$SettingsPath = Join-Path $BaseDir 'IPアドレス確認_設定.json'
$StartupCmd = Join-Path ([Environment]::GetFolderPath('Startup')) 'COSMIC_IPアドレス登録.cmd'

# ---------------- このパソコンの情報 ----------------
function Get-LocalInfo {
  $rows = New-Object System.Collections.ArrayList
  foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
    if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
    if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
    $props = $ni.GetIPProperties()
    $v4 = @($props.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' })
    if ($v4.Count -eq 0) { continue }

    $gw  = @($props.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' } | ForEach-Object { $_.Address.ToString() }) -join ', '
    $dns = @($props.DnsAddresses | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.ToString() }) -join ', '
    $how = '-'
    try { if ($props.GetIPv4Properties().IsDhcpEnabled) { $how = '自動(DHCP)' } else { $how = '固定' } } catch {}
    $type = [string]$ni.NetworkInterfaceType
    if ($type -eq 'Wireless80211') { $type = '無線(Wi-Fi)' }
    elseif ($type -like 'Ethernet*') { $type = '有線(LANケーブル)' }
    $virtual = ($ni.Description + ' ' + $ni.Name) -match 'Virtual|Hyper-V|VMware|VirtualBox|vEthernet|TAP-|Bluetooth|WSL'
    if ($virtual) { $type = $type + '・仮想' }
    $mac = (($ni.GetPhysicalAddress().GetAddressBytes() | ForEach-Object { $_.ToString('X2') }) -join '-')

    foreach ($u in $v4) {
      $ip = $u.Address.ToString()
      $mask = ''
      try { $mask = $u.IPv4Mask.ToString() } catch {}
      $note = ''
      if ($ip -like '169.254.*') { $note = '要確認:IPが取れていません(ルーターにつながっていない可能性)' }
      elseif (-not $gw) { $note = 'ゲートウェイなし' }
      [void]$rows.Add([pscustomobject]@{
        Name = $ni.Name; Type = $type; IP = $ip; Mask = $mask; Gateway = $gw; Dns = $dns
        Mac = $mac; How = $how; Note = $note; Virtual = [bool]$virtual
      })
    }
  }
  return ,$rows
}

function Get-MainRow($rows) {
  $best = @($rows | Where-Object { -not $_.Virtual -and $_.IP -notlike '169.254.*' -and $_.Gateway }) | Select-Object -First 1
  if (-not $best) { $best = @($rows | Where-Object { $_.IP -notlike '169.254.*' }) | Select-Object -First 1 }
  if (-not $best) { $best = @($rows) | Select-Object -First 1 }
  return $best
}

# ---------------- 設定と共有フォルダ ----------------
function Load-Settings {
  $o = [pscustomobject]@{ SharedFolder = '' }
  if (Test-Path -LiteralPath $SettingsPath) {
    try { $j = Get-Content -LiteralPath $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json; if ($j.SharedFolder) { $o.SharedFolder = [string]$j.SharedFolder } } catch {}
  }
  return $o
}
function Save-Settings($o) {
  ($o | ConvertTo-Json) | Set-Content -LiteralPath $SettingsPath -Encoding UTF8
}
function Get-ListDir($shared) { return (Join-Path $shared '社内PC一覧') }

# このパソコンの情報を共有フォルダに書く(1台1ファイル:パソコン名.json)
function Register-ThisPc($shared) {
  if (-not $shared) { throw '共有フォルダが決まっていません。' }
  if (-not (Test-Path -LiteralPath $shared)) { throw "共有フォルダが見つかりません:$shared" }
  $dir = Get-ListDir $shared
  if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir) }
  $rows = Get-LocalInfo
  $main = Get-MainRow $rows
  $all = @($rows | Where-Object { -not $_.Virtual -and $_.IP -notlike '169.254.*' } | ForEach-Object { $_.IP }) -join ', '
  $info = [ordered]@{
    pcName  = $env:COMPUTERNAME
    ip      = $(if ($main) { $main.IP } else { '' })
    allIps  = $all
    mac     = $(if ($main) { $main.Mac } else { '' })
    type    = $(if ($main) { $main.Type } else { '' })
    how     = $(if ($main) { $main.How } else { '' })
    user    = $env:USERNAME
    updated = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    app     = "IPアドレス確認 $AppVersion"
  }
  $path = Join-Path $dir ($env:COMPUTERNAME + '.json')
  ([pscustomobject]$info | ConvertTo-Json) | Set-Content -LiteralPath $path -Encoding UTF8
  return $path
}

function Read-SharedList($shared) {
  $dir = Get-ListDir $shared
  if (-not (Test-Path -LiteralPath $dir)) { return @() }
  $out = foreach ($f in Get-ChildItem -LiteralPath $dir -Filter '*.json' -File) {
    try {
      $j = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
      $note = ''
      $age = $null
      try { $age = (Get-Date) - [datetime]::ParseExact([string]$j.updated, 'yyyy-MM-dd HH:mm:ss', $null) } catch {}
      if ($age -and $age.TotalDays -ge 7) { $note = "要確認:$([int]$age.TotalDays)日間 更新がありません" }
      if (-not $j.ip) { $note = '要確認:IPが取れていません' }
      [pscustomobject]@{
        PcName = [string]$j.pcName; IP = [string]$j.ip; AllIps = [string]$j.allIps; Mac = [string]$j.mac
        Type = [string]$j.type; How = [string]$j.how; User = [string]$j.user; Updated = [string]$j.updated
        Status = '確認中…'; Note = $note; Self = ([string]$j.pcName -eq $env:COMPUTERNAME)
      }
    } catch {
      [pscustomobject]@{ PcName = $f.BaseName; IP = ''; AllIps=''; Mac=''; Type=''; How=''; User=''; Updated=''; Status='-'; Note = '要確認:ファイルが読めません'; Self = $false }
    }
  }
  return @($out | Sort-Object PcName)
}

# パソコン起動時の自動登録(スタートアップに小さな起動ファイルを置く)
function Set-AutoRegister([bool]$on) {
  if ($on) {
    if (-not $BatPath) { throw 'このファイルの場所がわかりません。' }
    $txt = "@echo off`r`ncall `"$BatPath`" /register`r`n"
    # cmd が日本語のフォルダ名を読めるように、Windowsの標準の文字コード(Shift-JIS)で書く
    [System.IO.File]::WriteAllText($StartupCmd, $txt, [System.Text.Encoding]::Default)
  } elseif (Test-Path -LiteralPath $StartupCmd) {
    Remove-Item -LiteralPath $StartupCmd
  }
}

# ---------------- 登録だけモード(画面を出さない) ----------------
if ($Mode -eq '/register') {
  $st = Load-Settings
  if ($st.SharedFolder) {
    # 起動直後はネットワークがまだつながっていないことがあるので、少し待ちながら数回ためす
    for ($i = 0; $i -lt 6; $i++) {
      try { [void](Register-ThisPc $st.SharedFolder); break } catch { Start-Sleep -Seconds 10 }
    }
  }
  return
}

# ---------------- 社内LANを探す(裏で動かす) ----------------
$ScanScript = {
  param([string]$prefix, [string]$selfIp, [string]$gateway)
  $ips = 1..254 | ForEach-Object { "$prefix.$_" }

  # 1) ping をいっせいに送る
  $tasks = @{}
  foreach ($ip in $ips) {
    try { $p = New-Object System.Net.NetworkInformation.Ping; $tasks[$ip] = $p.SendPingAsync($ip, 800) } catch {}
  }
  try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($tasks.Values), 6000) } catch {}
  $alive = @{}
  foreach ($k in $tasks.Keys) {
    $t = $tasks[$k]
    if ($t.IsCompleted -and -not $t.IsFaulted -and $t.Result.Status -eq 'Success') { $alive[$k] = $true }
  }

  # 2) ARP表(pingに返事をしないパソコンも、ここに出ることが多い)
  $macs = @{}
  try {
    $arp = & arp.exe -a 2>$null
    foreach ($line in $arp) {
      if ($line -match '^\s*(\d+\.\d+\.\d+\.\d+)\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})') {
        $aip = $matches[1]; $amac = $matches[2].ToUpper()
        if ($amac -eq 'FF-FF-FF-FF-FF-FF' -or $amac -like '01-00-5E-*') { continue }
        if ($aip.StartsWith("$prefix.")) { $macs[$aip] = $amac }
      }
    }
  } catch {}

  $found = @($alive.Keys) + @($macs.Keys) + @($selfIp) | Where-Object { $_ } | Sort-Object -Unique

  # 3) 名前を調べる
  $nameTasks = @{}
  foreach ($ip in $found) { try { $nameTasks[$ip] = [System.Net.Dns]::GetHostEntryAsync($ip) } catch {} }
  try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($nameTasks.Values), 5000) } catch {}

  $out = foreach ($ip in $found) {
    $name = ''
    $t = $nameTasks[$ip]
    if ($t -and $t.IsCompleted -and -not $t.IsFaulted) { $name = $t.Result.HostName }
    if ($name -eq $ip) { $name = '' }
    $note = ''
    if ($ip -eq $selfIp) { $note = 'このパソコン'; if (-not $name) { $name = $env:COMPUTERNAME } }
    elseif ($gateway -and $ip -eq $gateway) { $note = 'ルーター(インターネットの出口)' }
    [pscustomobject]@{
      Sort = [int]($ip.Split('.')[3])
      IP   = $ip
      Name = $(if ($name) { $name } else { '(名前がわかりません)' })
      Mac  = $(if ($macs[$ip]) { $macs[$ip] } else { '-' })
      Ping = $(if ($alive[$ip] -or $ip -eq $selfIp) { '応答あり' } else { '応答なし(つながってはいます)' })
      Note = $note
    }
  }
  $out | Sort-Object Sort
}

# ---------------- 画面 ----------------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="IPアドレス確認 - COSMIC" Width="1060" Height="800" MinWidth="820" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="#F4F8FF"
        FontFamily="BIZ UDPGothic, BIZ UDPゴシック, Yu Gothic UI" FontSize="14" Foreground="#0E1A3A">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#1E4FD8"/>
      <Setter Property="BorderBrush" Value="#C9D8F5"/>
      <Setter Property="Padding" Value="16,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#EAF1FF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="BorderBrush" Value="#2F6BFF"/>
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#2F6BFF" Offset="0"/><GradientStop Color="#5B8CFF" Offset="1"/></LinearGradientBrush>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="Padding" Value="22"/>
      <Setter Property="Margin" Value="0,0,0,18"/>
      <Setter Property="BorderBrush" Value="#E3EBFA"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Effect"><Setter.Value><DropShadowEffect Color="#1E3A8A" Opacity="0.08" BlurRadius="18" ShadowDepth="3" Direction="270"/></Setter.Value></Setter>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#EEF2FA"/>
      <Setter Property="BorderBrush" Value="#E3EBFA"/>
      <Setter Property="Background" Value="White"/>
      <Setter Property="RowBackground" Value="White"/>
      <Setter Property="AlternatingRowBackground" Value="#F8FAFF"/>
      <Setter Property="RowHeight" Value="34"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="SelectionUnit" Value="FullRow"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#F1F5FD"/>
      <Setter Property="Foreground" Value="#4A5878"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Padding" Value="10,8"/>
      <Setter Property="BorderBrush" Value="#E3EBFA"/>
      <Setter Property="BorderThickness" Value="0,0,0,1"/>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="Padding" Value="10,0"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="DataGridCell">
            <Border Padding="{TemplateBinding Padding}" Background="{TemplateBinding Background}">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#E4EDFF"/><Setter Property="Foreground" Value="#0E1A3A"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="RedNote" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#D93025"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
  </Window.Resources>

  <DockPanel>
    <!-- ヘッダー -->
    <Border DockPanel.Dock="Top" Background="White" BorderBrush="#E3EBFA" BorderThickness="0,0,0,1" Padding="26,14">
      <DockPanel>
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Left">
          <Viewbox Width="46" Height="46">
            <Canvas Width="64" Height="64">
              <Rectangle Width="64" Height="64" RadiusX="14" RadiusY="14" Fill="#0E1A3A"/>
              <Canvas>
                <Canvas.RenderTransform><MatrixTransform Matrix="0.7,0,0,0.7,9.6,9.6"/></Canvas.RenderTransform>
                <Ellipse Canvas.Left="7.4"  Canvas.Top="7.4"  Width="7.2"  Height="7.2"  Fill="#FFFFFF"/>
                <Ellipse Canvas.Left="27.4" Canvas.Top="6.4"  Width="9.2"  Height="9.2"  Fill="#FFFFFF"/>
                <Ellipse Canvas.Left="47.4" Canvas.Top="5.4"  Width="11.2" Height="11.2" Fill="#FFFFFF"/>
                <Ellipse Canvas.Left="46.4" Canvas.Top="25.4" Width="13.2" Height="13.2" Fill="#8FB0FF"/>
                <Ellipse Canvas.Left="45.4" Canvas.Top="45.4" Width="15.2" Height="15.2" Fill="#8FB0FF"/>
                <Ellipse Canvas.Left="23.6" Canvas.Top="44.6" Width="16.8" Height="16.8" Fill="#8FB0FF"/>
                <Ellipse Canvas.Left="8"    Canvas.Top="50"   Width="6"    Height="6"    Fill="#FFFFFF"/>
                <Ellipse Canvas.Left="7.7"  Canvas.Top="28.7" Width="6.6"  Height="6.6"  Fill="#FFFFFF"/>
                <Ellipse Canvas.Left="23.6" Canvas.Top="23.6" Width="16.8" Height="16.8" Fill="#FF8A3D"/>
              </Canvas>
            </Canvas>
          </Viewbox>
          <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="IPアドレス確認" FontSize="22" FontWeight="Bold"/>
            <TextBlock Text="COSMIC ・ 社内LAN" FontSize="11" Foreground="#6B7A99"/>
          </StackPanel>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="VerText" Foreground="#6B7A99" FontSize="12" VerticalAlignment="Center"/>
          <TextBlock Text="  工事中" Foreground="#D93025" FontWeight="Bold" FontSize="12" VerticalAlignment="Center"/>
        </StackPanel>
      </DockPanel>
    </Border>

    <ScrollViewer VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="26,22,26,10">

        <!-- 社内パソコン一覧(共有) -->
        <Border Style="{StaticResource Card}">
          <StackPanel>
            <DockPanel Margin="0,0,0,4">
              <TextBlock x:Name="SharedCount" DockPanel.Dock="Right" FontSize="13" Foreground="#4A5878" VerticalAlignment="Center"/>
              <TextBlock Text="社内パソコン一覧(共有)" FontSize="18" FontWeight="Bold" VerticalAlignment="Center"/>
            </DockPanel>
            <TextBlock Text="各パソコンでこのアプリを開くと、パソコンの名前とIPアドレスが共有フォルダに登録され、全員が同じ一覧を見られます。" Foreground="#6B7A99" FontSize="12" Margin="0,0,0,14" TextWrapping="Wrap"/>
            <DockPanel Margin="0,0,0,10">
              <TextBlock Text="共有フォルダ" DockPanel.Dock="Left" VerticalAlignment="Center" Margin="0,0,10,0" Foreground="#4A5878"/>
              <Button x:Name="BtnSaveFolder" Content="この場所にする" DockPanel.Dock="Right" Style="{StaticResource Primary}" Margin="8,0,0,0"/>
              <Button x:Name="BtnPickFolder" Content="フォルダを選ぶ" DockPanel.Dock="Right" Margin="8,0,0,0"/>
              <TextBox x:Name="TxtFolder" Padding="8,7" VerticalContentAlignment="Center" BorderBrush="#C9D8F5"/>
            </DockPanel>
            <WrapPanel>
              <Button x:Name="BtnRegister" Content="このパソコンを登録" Margin="0,0,12,0"/>
              <Button x:Name="BtnRefresh" Content="一覧を新しくする" Margin="0,0,12,0"/>
              <Button x:Name="BtnCopyShared" Content="一覧をコピー" Margin="0,0,16,0"/>
              <CheckBox x:Name="ChkAuto" Content="パソコンを起動したら自動で登録する" VerticalAlignment="Center" VerticalContentAlignment="Center"/>
            </WrapPanel>
            <TextBlock x:Name="SharedStatus" Margin="0,10,0,10" TextWrapping="Wrap" Foreground="#4A5878"/>
            <DataGrid x:Name="GridShared" MinHeight="120" MaxHeight="420">
              <DataGrid.Columns>
                <DataGridTextColumn Header="パソコンの名前" Binding="{Binding PcName}" Width="1.3*" FontWeight="Bold"/>
                <DataGridTextColumn Header="IPアドレス" Binding="{Binding IP}" Width="1.1*" FontWeight="Bold"/>
                <DataGridTextColumn Header="使っている人" Binding="{Binding User}" Width="1*"/>
                <DataGridTextColumn Header="接続" Binding="{Binding Type}" Width="1*"/>
                <DataGridTextColumn Header="最後に登録" Binding="{Binding Updated}" Width="1.2*"/>
                <DataGridTextColumn Header="いまの状態" Binding="{Binding Status}" Width="1*"/>
                <DataGridTextColumn Header="注意" Binding="{Binding Note}" Width="1.5*" ElementStyle="{StaticResource RedNote}"/>
              </DataGrid.Columns>
            </DataGrid>
          </StackPanel>
        </Border>

        <!-- このパソコン -->
        <Border Style="{StaticResource Card}">
          <StackPanel>
            <DockPanel Margin="0,0,0,14">
              <Button x:Name="BtnReload" Content="もう一度調べる" DockPanel.Dock="Right"/>
              <TextBlock Text="このパソコン" FontSize="18" FontWeight="Bold" VerticalAlignment="Center"/>
            </DockPanel>

            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="1.3*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="1*"/></Grid.ColumnDefinitions>
              <Border CornerRadius="14" Padding="22,18">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#2F6BFF" Offset="0"/><GradientStop Color="#6A98FF" Offset="1"/></LinearGradientBrush>
                </Border.Background>
                <DockPanel>
                  <Button x:Name="BtnCopyMain" Content="コピー" DockPanel.Dock="Right" VerticalAlignment="Center"/>
                  <StackPanel>
                    <TextBlock Text="社内LANのIPアドレス" Foreground="#DCE7FF" FontSize="13"/>
                    <TextBlock x:Name="MainIp" Text="-" Foreground="White" FontSize="38" FontWeight="Bold" Margin="0,4,0,2"/>
                    <TextBlock x:Name="MainSub" Foreground="#E8EFFF" FontSize="12" TextWrapping="Wrap"/>
                  </StackPanel>
                </DockPanel>
              </Border>
              <Border Grid.Column="2" CornerRadius="14" Padding="20,16" Background="#F6F9FF" BorderBrush="#E3EBFA" BorderThickness="1">
                <StackPanel>
                  <TextBlock Text="パソコンの名前" Foreground="#6B7A99" FontSize="12"/>
                  <TextBlock x:Name="PcName" FontSize="20" FontWeight="Bold" Margin="0,2,0,12"/>
                  <TextBlock Text="グローバルIP(インターネット側)" Foreground="#6B7A99" FontSize="12"/>
                  <DockPanel Margin="0,4,0,0">
                    <Button x:Name="BtnGlobal" Content="調べる" DockPanel.Dock="Right" Padding="12,5"/>
                    <TextBlock x:Name="GlobalIp" Text="(ボタンで調べます)" FontSize="16" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  </DockPanel>
                </StackPanel>
              </Border>
            </Grid>

            <TextBlock x:Name="LocalWarn" Style="{StaticResource RedNote}" Margin="0,12,0,0" TextWrapping="Wrap" Visibility="Collapsed"/>

            <TextBlock Text="接続の詳しい情報" FontWeight="Bold" Foreground="#4A5878" Margin="0,18,0,8"/>
            <DataGrid x:Name="GridLocal" MaxHeight="220">
              <DataGrid.Columns>
                <DataGridTextColumn Header="接続の名前" Binding="{Binding Name}" Width="1.2*"/>
                <DataGridTextColumn Header="種類" Binding="{Binding Type}" Width="1.1*"/>
                <DataGridTextColumn Header="IPアドレス" Binding="{Binding IP}" Width="1.1*" FontWeight="Bold"/>
                <DataGridTextColumn Header="サブネット" Binding="{Binding Mask}" Width="1*"/>
                <DataGridTextColumn Header="ゲートウェイ" Binding="{Binding Gateway}" Width="1*"/>
                <DataGridTextColumn Header="MACアドレス" Binding="{Binding Mac}" Width="1.2*"/>
                <DataGridTextColumn Header="IPの決め方" Binding="{Binding How}" Width="0.9*"/>
                <DataGridTextColumn Header="注意" Binding="{Binding Note}" Width="1.6*" ElementStyle="{StaticResource RedNote}"/>
              </DataGrid.Columns>
            </DataGrid>
          </StackPanel>
        </Border>

        <!-- 社内LAN -->
        <Border Style="{StaticResource Card}">
          <StackPanel>
            <TextBlock Text="社内LANのパソコン・機器を探す" FontSize="18" FontWeight="Bold"/>
            <TextBlock Text="同じLANにつながっているパソコン・プリンター・ルーターなどの一覧を出します(30秒ほどかかります)。" Foreground="#6B7A99" FontSize="12" Margin="0,4,0,14" TextWrapping="Wrap"/>
            <WrapPanel>
              <TextBlock Text="調べる範囲" VerticalAlignment="Center" Margin="0,0,10,0" Foreground="#4A5878"/>
              <ComboBox x:Name="CmbRange" MinWidth="260" Padding="8,6" VerticalContentAlignment="Center" Margin="0,0,12,0"/>
              <Button x:Name="BtnScan" Content="探す" Style="{StaticResource Primary}" MinWidth="110" Margin="0,0,12,0"/>
              <Button x:Name="BtnCopyList" Content="一覧をコピー" Margin="0,0,12,0" IsEnabled="False"/>
              <Button x:Name="BtnSave" Content="一覧を保存(CSV)" IsEnabled="False"/>
            </WrapPanel>
            <ProgressBar x:Name="Prog" Height="6" Margin="0,14,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="#2F6BFF" Background="#E8EEFB" BorderThickness="0"/>
            <TextBlock x:Name="ScanStatus" Margin="0,10,0,10" Foreground="#4A5878" TextWrapping="Wrap"/>
            <DataGrid x:Name="GridLan" MinHeight="120" MaxHeight="420">
              <DataGrid.Columns>
                <DataGridTextColumn Header="IPアドレス" Binding="{Binding IP}" Width="1*" FontWeight="Bold"/>
                <DataGridTextColumn Header="名前" Binding="{Binding Name}" Width="1.6*"/>
                <DataGridTextColumn Header="MACアドレス" Binding="{Binding Mac}" Width="1.2*"/>
                <DataGridTextColumn Header="ping" Binding="{Binding Ping}" Width="1.3*"/>
                <DataGridTextColumn Header="メモ" Binding="{Binding Note}" Width="1.4*"/>
              </DataGrid.Columns>
            </DataGrid>
          </StackPanel>
        </Border>

        <TextBlock Foreground="#8A97B3" FontSize="12" TextWrapping="Wrap" Margin="2,0,2,16"
          Text="※「応答なし(つながってはいます)」は、パソコン側の設定でpingに返事をしないだけで、LANにはつながっています。名前が出ない機器は、プリンターやルーターなどのことが多いです。"/>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win = [Windows.Markup.XamlReader]::Load($reader)
$ui = @{}
foreach ($n in 'VerText','BtnReload','BtnCopyMain','MainIp','MainSub','PcName','BtnGlobal','GlobalIp','LocalWarn','GridLocal','CmbRange','BtnScan','BtnCopyList','BtnSave','Prog','ScanStatus','GridLan','SharedCount','TxtFolder','BtnPickFolder','BtnSaveFolder','BtnRegister','BtnRefresh','BtnCopyShared','ChkAuto','SharedStatus','GridShared') {
  $ui[$n] = $win.FindName($n)
}
$ui.VerText.Text = "$AppVersion ・ 作成時間 $AppHours"
$script:LanRows = @()
$script:Main = $null

function Show-Message($text, $icon = 'Information') {
  [void][System.Windows.MessageBox]::Show($win, $text, 'IPアドレス確認', 'OK', $icon)
}

function Load-Local {
  $rows = Get-LocalInfo
  $ui.GridLocal.ItemsSource = @($rows)
  $ui.PcName.Text = $env:COMPUTERNAME
  $main = Get-MainRow $rows
  $script:Main = $main
  $ui.CmbRange.Items.Clear()
  if ($main) {
    $ui.MainIp.Text  = $main.IP
    $ui.MainSub.Text = "$($main.Type) ・ $($main.Name) ・ IPの決め方:$($main.How)"
    $ui.BtnCopyMain.IsEnabled = $true
  } else {
    $ui.MainIp.Text  = '見つかりません'
    $ui.MainSub.Text = 'LANケーブルかWi-Fiがつながっているか確認してください'
    $ui.BtnCopyMain.IsEnabled = $false
  }
  $warn = @($rows | Where-Object { $_.Note -like '要確認*' })
  if (-not $main) {
    $ui.LocalWarn.Text = '要確認:ネットワークにつながっていません。LANケーブル・Wi-Fiを確認してください。'
    $ui.LocalWarn.Visibility = 'Visible'
  } elseif ($warn.Count -gt 0) {
    $ui.LocalWarn.Text = '要確認:IPアドレスが正しく取れていない接続があります(169.254.で始まるもの)。'
    $ui.LocalWarn.Visibility = 'Visible'
  } else {
    $ui.LocalWarn.Visibility = 'Collapsed'
  }
  # 調べる範囲(/24)
  $seen = @{}
  foreach ($r in (@($main) + @($rows))) {
    if (-not $r -or $r.IP -like '169.254.*') { continue }
    $p = ($r.IP.Split('.')[0..2]) -join '.'
    if ($seen[$p]) { continue }
    $seen[$p] = $true
    $item = New-Object System.Windows.Controls.ComboBoxItem
    $item.Content = "$p.1 〜 $p.254   ($($r.Name))"
    $item.Tag = [pscustomobject]@{ Prefix = $p; Self = $r.IP; Gateway = (($r.Gateway -split ',\s*')[0]) }
    [void]$ui.CmbRange.Items.Add($item)
  }
  if ($ui.CmbRange.Items.Count -gt 0) { $ui.CmbRange.SelectedIndex = 0; $ui.BtnScan.IsEnabled = $true }
  else { $ui.BtnScan.IsEnabled = $false }
}

$ui.BtnReload.Add_Click({ Load-Local })

$ui.BtnCopyMain.Add_Click({
  if ($script:Main) {
    [System.Windows.Clipboard]::SetText($script:Main.IP)
    $ui.BtnCopyMain.Content = 'コピーしました'
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(1.5)
    $t.Add_Tick({ $ui.BtnCopyMain.Content = 'コピー'; $this.Stop() })
    $t.Start()
  }
})

$ui.BtnGlobal.Add_Click({
  $ui.GlobalIp.Text = '調べています…'
  $ui.GlobalIp.Foreground = '#0E1A3A'
  $win.Cursor = [System.Windows.Input.Cursors]::Wait
  $win.Dispatcher.Invoke([action]{}, 'Render')
  try {
    $g = (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 6 -UseBasicParsing)
    $ui.GlobalIp.Text = ([string]$g).Trim()
  } catch {
    $ui.GlobalIp.Text = '要確認:調べられませんでした(インターネットにつながっていない可能性)'
    $ui.GlobalIp.Foreground = '#D93025'
  }
  $win.Cursor = $null
})

# 探す(裏で動かして、画面は固まらないようにする)
$script:ScanPs = $null; $script:ScanHandle = $null; $script:ScanStart = $null
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
  if (-not $script:ScanHandle) { return }
  $sec = [int]((Get-Date) - $script:ScanStart).TotalSeconds
  if (-not $script:ScanHandle.IsCompleted) { $ui.ScanStatus.Text = "探しています… ($sec 秒)"; return }
  $timer.Stop()
  try {
    $res = @($script:ScanPs.EndInvoke($script:ScanHandle))
    $script:LanRows = $res
    $ui.GridLan.ItemsSource = $res
    $ui.ScanStatus.Text = "見つかった台数:$($res.Count) 台  ($(Get-Date -Format 'HH:mm') に調べました)"
    $ui.ScanStatus.Foreground = '#4A5878'
    $ui.BtnSave.IsEnabled = ($res.Count -gt 0)
    $ui.BtnCopyList.IsEnabled = ($res.Count -gt 0)
  } catch {
    $ui.ScanStatus.Text = "要確認:探している途中でエラーが出ました($($_.Exception.Message))"
    $ui.ScanStatus.Foreground = '#D93025'
  }
  $script:ScanPs.Dispose(); $script:ScanPs = $null; $script:ScanHandle = $null
  $ui.Prog.Visibility = 'Collapsed'
  $ui.BtnScan.IsEnabled = $true; $ui.BtnScan.Content = '探す'
  $ui.BtnReload.IsEnabled = $true
})

$ui.BtnScan.Add_Click({
  $sel = $ui.CmbRange.SelectedItem
  if (-not $sel) { return }
  $tag = $sel.Tag
  $ui.BtnScan.IsEnabled = $false; $ui.BtnScan.Content = '探しています…'
  $ui.BtnReload.IsEnabled = $false; $ui.BtnSave.IsEnabled = $false; $ui.BtnCopyList.IsEnabled = $false
  $ui.Prog.Visibility = 'Visible'
  $ui.ScanStatus.Foreground = '#4A5878'
  $ui.ScanStatus.Text = '探しています…'
  $ui.GridLan.ItemsSource = $null
  $ps = [powershell]::Create()
  [void]$ps.AddScript($ScanScript.ToString()).AddArgument($tag.Prefix).AddArgument($tag.Self).AddArgument($tag.Gateway)
  $script:ScanPs = $ps
  $script:ScanStart = Get-Date
  $script:ScanHandle = $ps.BeginInvoke()
  $timer.Start()
})

function Get-ListText {
  $lines = @("IPアドレス`t名前`tMACアドレス`tping`tメモ")
  foreach ($r in $script:LanRows) { $lines += "$($r.IP)`t$($r.Name)`t$($r.Mac)`t$($r.Ping)`t$($r.Note)" }
  return ($lines -join "`r`n")
}

$ui.BtnCopyList.Add_Click({
  [System.Windows.Clipboard]::SetText((Get-ListText))
  Show-Message 'Excelなどに貼り付けできる形でコピーしました。'
})

$ui.BtnSave.Add_Click({
  $dlg = New-Object Microsoft.Win32.SaveFileDialog
  $dlg.Title = '保存する場所(フォルダー)を選んでください'
  $dlg.Filter = 'CSVファイル (*.csv)|*.csv'
  $dlg.FileName = "社内LAN一覧_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
  if (Test-Path 'D:\') { $dlg.InitialDirectory = 'D:\' }
  if ($dlg.ShowDialog($win)) {
    try {
      $script:LanRows | Select-Object @{n='IPアドレス';e={$_.IP}}, @{n='名前';e={$_.Name}}, @{n='MACアドレス';e={$_.Mac}}, @{n='ping';e={$_.Ping}}, @{n='メモ';e={$_.Note}} |
        Export-Csv -LiteralPath $dlg.FileName -NoTypeInformation -Encoding UTF8
      Show-Message "保存しました。`n$($dlg.FileName)"
    } catch {
      Show-Message "保存できませんでした。`n$($_.Exception.Message)" 'Error'
    }
  }
})


# ---------------- 社内パソコン一覧(共有)の操作 ----------------
$script:Settings = Load-Settings
$script:SharedRows = @()
$script:PingPs = $null; $script:PingHandle = $null

function Set-SharedStatus($text, [bool]$isError = $false) {
  $ui.SharedStatus.Text = $text
  $ui.SharedStatus.Foreground = $(if ($isError) { '#D93025' } else { '#4A5878' })
  $ui.SharedStatus.FontWeight = $(if ($isError) { 'Bold' } else { 'Normal' })
}

$pingTimer = New-Object System.Windows.Threading.DispatcherTimer
$pingTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$pingTimer.Add_Tick({
  if (-not $script:PingHandle -or -not $script:PingHandle.IsCompleted) { return }
  $pingTimer.Stop()
  try {
    $res = @{}
    foreach ($r in $script:PingPs.EndInvoke($script:PingHandle)) { $res[[string]$r.IP] = [bool]$r.Ok }
    foreach ($row in $script:SharedRows) {
      if (-not $row.IP) { $row.Status = '-' }
      elseif ($row.Self -or $res[$row.IP]) { $row.Status = 'つながっています' }
      else { $row.Status = '応答なし' }
    }
    $ui.GridShared.Items.Refresh()
  } catch {}
  $script:PingPs.Dispose(); $script:PingPs = $null; $script:PingHandle = $null
})

function Start-PingShared {
  $ips = @($script:SharedRows | Where-Object { $_.IP } | ForEach-Object { $_.IP })
  if ($ips.Count -eq 0 -or $script:PingPs) { return }
  $ps = [powershell]::Create()
  [void]$ps.AddScript({
    param($ips)
    $tasks = @{}
    foreach ($ip in $ips) { try { $tasks[$ip] = (New-Object System.Net.NetworkInformation.Ping).SendPingAsync($ip, 1000) } catch {} }
    try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($tasks.Values), 4000) } catch {}
    foreach ($k in $tasks.Keys) { $t = $tasks[$k]; [pscustomobject]@{ IP = $k; Ok = ($t.IsCompleted -and -not $t.IsFaulted -and $t.Result.Status -eq 'Success') } }
  }.ToString()).AddArgument([string[]]$ips)
  $script:PingPs = $ps
  $script:PingHandle = $ps.BeginInvoke()
  $pingTimer.Start()
}

function Refresh-Shared {
  $folder = $script:Settings.SharedFolder
  if (-not $folder) {
    $ui.GridShared.ItemsSource = $null
    $ui.SharedCount.Text = ''
    Set-SharedStatus '要確認:共有フォルダがまだ決まっていません。「フォルダを選ぶ」から選んで「この場所にする」を押してください。' $true
    return
  }
  if (-not (Test-Path -LiteralPath $folder)) {
    $ui.GridShared.ItemsSource = $null
    Set-SharedStatus "要確認:共有フォルダが見つかりません($folder)。ネットワークや共有の設定を確認してください。" $true
    return
  }
  $script:SharedRows = @(Read-SharedList $folder)
  $ui.GridShared.ItemsSource = $script:SharedRows
  $ui.SharedCount.Text = "登録 $($script:SharedRows.Count) 台"
  Set-SharedStatus "共有フォルダ:$folder   ($(Get-Date -Format 'HH:mm') に読み込みました)"
  Start-PingShared
}

function Register-AndRefresh([bool]$quiet = $false) {
  try {
    [void](Register-ThisPc $script:Settings.SharedFolder)
    Refresh-Shared
    if (-not $quiet) { Set-SharedStatus "このパソコン($env:COMPUTERNAME)を登録しました。" }
  } catch {
    Refresh-Shared
    Set-SharedStatus "要確認:登録できませんでした。$($_.Exception.Message)" $true
  }
}

$ui.TxtFolder.Text = $script:Settings.SharedFolder
$ui.ChkAuto.IsChecked = (Test-Path -LiteralPath $StartupCmd)

$ui.BtnPickFolder.Add_Click({
  $d = New-Object System.Windows.Forms.FolderBrowserDialog
  $d.Description = '共有フォルダを選んでください(全員が見られる場所)'
  $d.ShowNewFolderButton = $true
  if ($ui.TxtFolder.Text -and (Test-Path -LiteralPath $ui.TxtFolder.Text)) { $d.SelectedPath = $ui.TxtFolder.Text }
  if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $ui.TxtFolder.Text = $d.SelectedPath }
})

$ui.BtnSaveFolder.Add_Click({
  $p = $ui.TxtFolder.Text.Trim().Trim('"')
  if (-not $p) { Set-SharedStatus '要確認:共有フォルダを入れてください。' $true; return }
  if (-not (Test-Path -LiteralPath $p)) { Set-SharedStatus "要確認:そのフォルダが見つかりません($p)" $true; return }
  $script:Settings.SharedFolder = $p
  try { Save-Settings $script:Settings } catch { Set-SharedStatus "要確認:設定を保存できませんでした。$($_.Exception.Message)" $true; return }
  Register-AndRefresh
})

$ui.BtnRegister.Add_Click({
  if (-not $script:Settings.SharedFolder) { Refresh-Shared; return }
  Register-AndRefresh
})
$ui.BtnRefresh.Add_Click({ Refresh-Shared })

$ui.BtnCopyShared.Add_Click({
  if ($script:SharedRows.Count -eq 0) { return }
  $lines = @("パソコンの名前`tIPアドレス`t使っている人`t接続`t最後に登録`tいまの状態")
  foreach ($r in $script:SharedRows) { $lines += "$($r.PcName)`t$($r.IP)`t$($r.User)`t$($r.Type)`t$($r.Updated)`t$($r.Status)" }
  [System.Windows.Clipboard]::SetText(($lines -join "`r`n"))
  Show-Message 'Excelなどに貼り付けできる形でコピーしました。'
})

$ui.ChkAuto.Add_Click({
  try {
    Set-AutoRegister ([bool]$ui.ChkAuto.IsChecked)
    if ($ui.ChkAuto.IsChecked) { Set-SharedStatus 'パソコンを起動したときに、自動で登録するようにしました。' }
    else { Set-SharedStatus '自動で登録するのをやめました。' }
  } catch {
    $ui.ChkAuto.IsChecked = (Test-Path -LiteralPath $StartupCmd)
    Set-SharedStatus "要確認:設定できませんでした。$($_.Exception.Message)" $true
  }
})

# 自動登録がオンなら、起動ファイルをいまのファイルの場所に合わせ直す(新しい版に入れ替えたとき用)
if ((Test-Path -LiteralPath $StartupCmd) -and $BatPath) { try { Set-AutoRegister $true } catch {} }

$win.Add_Closing({ foreach ($p in @($script:ScanPs, $script:PingPs)) { if ($p) { try { $p.Stop() } catch {} } } })

Load-Local
if ($script:Settings.SharedFolder) { Register-AndRefresh $true } else { Refresh-Shared }
[void]$win.ShowDialog()
