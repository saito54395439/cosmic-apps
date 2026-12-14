<# : batch part (ASCII only)
@echo off
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$f='%~f0'; & ([scriptblock]::Create((Get-Content -LiteralPath $f -Encoding UTF8 -Raw)))"
exit /b
#>
#  IPを見る  (このパソコンの名前とIPアドレスを表示して、コピーする)
$ErrorActionPreference = 'Stop'
trap {
  try { Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show("エラーが出ました。`n$($_.Exception.Message)", 'IPを見る', 'OK', 'Error') } catch {}
  break
}
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$AppVersion = 'v1.00'
$AppHours   = '約20分'

# このパソコンの社内LANのIPを探す(仮想の接続や 169.254. は後回し)
function Get-MyIp {
  $list = @()
  foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
    if ($ni.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
    if ($ni.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
    $p = $ni.GetIPProperties()
    $gw = @($p.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' }).Count -gt 0
    $virtual = ($ni.Description + ' ' + $ni.Name) -match 'Virtual|Hyper-V|VMware|VirtualBox|vEthernet|TAP-|Bluetooth|WSL'
    $type = [string]$ni.NetworkInterfaceType
    if ($type -eq 'Wireless80211') { $type = '無線(Wi-Fi)' } elseif ($type -like 'Ethernet*') { $type = '有線(LANケーブル)' }
    foreach ($u in $p.UnicastAddresses) {
      if ($u.Address.AddressFamily -ne 'InterNetwork') { continue }
      $ip = $u.Address.ToString()
      $score = 0
      if ($ip -like '169.254.*') { $score -= 100 }
      if ($virtual) { $score -= 10 }
      if ($gw) { $score += 5 }
      $list += [pscustomobject]@{ IP = $ip; Type = $type; Score = $score }
    }
  }
  return @($list | Sort-Object Score -Descending)
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="IPを見る - COSMIC" Width="560" SizeToContent="Height" ResizeMode="CanMinimize"
        WindowStartupLocation="CenterScreen" Background="#F4F8FF"
        FontFamily="BIZ UDPGothic, BIZ UDPゴシック, Yu Gothic UI" FontSize="15" Foreground="#0E1A3A">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="12" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="24,20,24,20">
    <DockPanel Margin="0,0,0,18">
      <Viewbox Width="40" Height="40" DockPanel.Dock="Left">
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
      <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
        <TextBlock Text="IPを見る" FontSize="20" FontWeight="Bold"/>
        <TextBlock x:Name="VerText" FontSize="11" Foreground="#6B7A99"/>
      </StackPanel>
    </DockPanel>

    <Border Background="White" CornerRadius="14" Padding="18,14" BorderBrush="#E3EBFA" BorderThickness="1" Margin="0,0,0,12">
      <StackPanel>
        <TextBlock Text="このパソコンの名前" FontSize="12" Foreground="#6B7A99"/>
        <DockPanel Margin="0,4,0,0">
          <Button x:Name="BtnCopyName" Content="名前をコピー" DockPanel.Dock="Right" Padding="14,7" Background="White" Foreground="#1E4FD8" BorderBrush="#C9D8F5"/>
          <TextBlock x:Name="PcName" FontSize="22" FontWeight="Bold" VerticalAlignment="Center"/>
        </DockPanel>
      </StackPanel>
    </Border>

    <Border CornerRadius="14" Padding="18,16">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#2F6BFF" Offset="0"/><GradientStop Color="#6A98FF" Offset="1"/></LinearGradientBrush>
      </Border.Background>
      <StackPanel>
        <TextBlock Text="このパソコンのIPアドレス" FontSize="12" Foreground="#DCE7FF"/>
        <TextBlock x:Name="MainIp" FontSize="40" FontWeight="Bold" Foreground="White" Margin="0,4,0,4"/>
        <TextBlock x:Name="SubText" FontSize="12" Foreground="#E8EFFF" TextWrapping="Wrap"/>
        <Button x:Name="BtnCopyIp" Content="IPアドレスをコピー" Margin="0,12,0,0" Padding="16,10" Background="White" Foreground="#1E4FD8" BorderBrush="White" FontSize="16"/>
      </StackPanel>
    </Border>

    <TextBlock x:Name="Msg" Margin="2,14,2,0" TextWrapping="Wrap" Foreground="#4A5878" FontSize="13"/>
    <Button x:Name="BtnClose" Content="閉じる" Margin="0,16,0,0" Padding="16,9" HorizontalAlignment="Right" Background="White" Foreground="#4A5878" BorderBrush="#C9D8F5"/>
  </StackPanel>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'VerText','PcName','MainIp','SubText','BtnCopyIp','BtnCopyName','Msg','BtnClose') { $ui[$n] = $win.FindName($n) }
$ui.VerText.Text = "$AppVersion ・ 作成時間 $AppHours"
$ui.PcName.Text = $env:COMPUTERNAME

$ips = Get-MyIp
$main = $ips | Select-Object -First 1
if ($main -and $main.IP -notlike '169.254.*') {
  $ui.MainIp.Text = $main.IP
  $other = @($ips | Select-Object -Skip 1 | Where-Object { $_.IP -notlike '169.254.*' } | ForEach-Object { $_.IP })
  $ui.SubText.Text = $main.Type + $(if ($other.Count) { "  /  ほかのIP:" + ($other -join '、') } else { '' })
  # 開いたらすぐコピーしておく(業務アプリにそのまま貼り付けられる)
  try { [System.Windows.Clipboard]::SetText($main.IP); $ui.Msg.Text = "IPアドレスをコピーしました。業務アプリの「社内パソコン一覧」のIPアドレス欄に、右クリック →「貼り付け」(または Ctrl + V)で入れてください。" } catch {}
} else {
  $ui.MainIp.Text = '見つかりません'
  $ui.BtnCopyIp.IsEnabled = $false
  $ui.Msg.Text = '要確認:ネットワークにつながっていません。LANケーブルかWi-Fiを確認してください。'
  $ui.Msg.Foreground = '#D93025'
  $ui.Msg.FontWeight = 'Bold'
}

$ui.BtnCopyIp.Add_Click({
  [System.Windows.Clipboard]::SetText($ui.MainIp.Text)
  $ui.Msg.Text = "IPアドレス($($ui.MainIp.Text))をコピーしました。"
})
$ui.BtnCopyName.Add_Click({
  [System.Windows.Clipboard]::SetText($ui.PcName.Text)
  $ui.Msg.Text = "パソコンの名前($($ui.PcName.Text))をコピーしました。"
})
$ui.BtnClose.Add_Click({ $win.Close() })

[void]$win.ShowDialog()
