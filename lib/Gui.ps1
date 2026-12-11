# Atelys — interface graphique (WPF, incluse dans Windows)
# L'interface prépare l'intervention puis lance le moteur dans un processus séparé (Atelys.ps1 -Auto)
# dont elle suit le fichier de progression : la fenêtre ne gèle jamais.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:GuiXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Atelys" Width="1220" Height="860" MinWidth="1040" MinHeight="680"
        WindowStartupLocation="CenterScreen" Background="#F7F8FA" FontFamily="Segoe UI" FontSize="13" Foreground="#1D2433">
  <Window.Resources>
    <SolidColorBrush x:Key="Green" Color="#1D9E75"/>
    <SolidColorBrush x:Key="GreenDark" Color="#0F6E56"/>
    <SolidColorBrush x:Key="GreenLight" Color="#E1F5EE"/>
    <SolidColorBrush x:Key="Navy" Color="#0C447C"/>
    <SolidColorBrush x:Key="NavySel" Color="#185FA5"/>
    <SolidColorBrush x:Key="Line" Color="#E4E7EC"/>
    <SolidColorBrush x:Key="Muted" Color="#667085"/>
    <SolidColorBrush x:Key="Ink" Color="#1D2433"/>
    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>

    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="{StaticResource Line}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
      <Setter Property="Padding" Value="16"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#B5D4F4"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" CornerRadius="8" Padding="12,9" Margin="0,1" Background="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#14548F"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="{StaticResource NavySel}"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="NavAction" TargetType="Button">
      <Setter Property="Foreground" Value="#B5D4F4"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="8" Padding="12,9" Margin="0,1" Background="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#14548F"/>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Mode" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="White" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="12" Padding="14,12" Margin="0,0,10,0">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#98A2B3"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Green}"/>
                <Setter TargetName="b" Property="BorderThickness" Value="2"/>
                <Setter TargetName="b" Property="Background" Value="{StaticResource GreenLight}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{StaticResource Green}" CornerRadius="10" Padding="22,11">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="{StaticResource GreenDark}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="b" Property="Opacity" Value="0.45"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Secondary" TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" CornerRadius="8" Padding="14,8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#F2F4F7"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Chip" TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="White" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="8" Padding="11,7">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="{StaticResource GreenLight}"/>
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Green}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Link" TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource NavySel}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <ContentPresenter VerticalAlignment="Center"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Grid Width="38" Height="22" VerticalAlignment="Center">
                <Border x:Name="track" CornerRadius="11" Background="#D0D5DD"/>
                <Ellipse x:Name="thumb" Width="16" Height="16" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0"/>
              </Grid>
              <ContentPresenter Margin="9,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="track" Property="Background" Value="{StaticResource Green}"/>
                <Setter TargetName="thumb" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="thumb" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Field" TargetType="TextBox">
      <Setter Property="Height" Value="36"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="b" Background="White" BorderBrush="#D0D5DD" BorderThickness="1" CornerRadius="8">
              <Grid>
                <ScrollViewer x:Name="PART_ContentHost" Margin="9,0" VerticalAlignment="Center"/>
                <TextBlock x:Name="hint" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Foreground="#98A2B3" Margin="11,0" VerticalAlignment="Center" IsHitTestVisible="False" Visibility="Collapsed"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="Text" Value="">
                <Setter TargetName="hint" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="{StaticResource Green}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
    </Style>
    <Style x:Key="Glyph" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Icons}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="214"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- ================= barre latérale ================= -->
    <Border Background="{StaticResource Navy}">
      <DockPanel Margin="12,18,12,14">
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,0,0,22">
          <Border Width="34" Height="34" CornerRadius="10" Background="{StaticResource Green}">
            <TextBlock Text="&#xE90F;" Style="{StaticResource Glyph}" Foreground="White" FontSize="17" HorizontalAlignment="Center"/>
          </Border>
          <TextBlock Text="Atelys" Foreground="White" FontSize="21" FontWeight="SemiBold" Margin="11,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <Border DockPanel.Dock="Bottom" Background="{StaticResource NavySel}" CornerRadius="8" Padding="12,9" Margin="0,8,0,0">
          <StackPanel>
            <TextBlock x:Name="SideTech" Foreground="White" FontWeight="SemiBold"/>
            <TextBlock x:Name="SideShop" Foreground="#B5D4F4" FontSize="12"/>
          </StackPanel>
        </Border>
        <RadioButton x:Name="NavSettings" DockPanel.Dock="Bottom" GroupName="nav" Style="{StaticResource Nav}">
          <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE713;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Réglages"/></StackPanel>
        </RadioButton>
        <StackPanel>
          <RadioButton x:Name="NavRevision" GroupName="nav" IsChecked="True" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE768;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Révision"/></StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavTools" GroupName="nav" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE90F;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Boîte à outils"/></StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavLive" GroupName="nav" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7F4;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Atelier en direct"/></StackPanel>
          </RadioButton>
          <Border Height="1" Background="#185FA5" Margin="8,12"/>
          <Button x:Name="NavDashboard" Style="{StaticResource NavAction}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE716;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Clients et parc"/></StackPanel>
          </Button>
          <Button x:Name="NavReports" Style="{StaticResource NavAction}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE8A5;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Rapports"/></StackPanel>
          </Button>
          <Button x:Name="NavInvoices" Style="{StaticResource NavAction}">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE825;" Style="{StaticResource Glyph}" Width="28"/><TextBlock Text="Factures"/></StackPanel>
          </Button>
          <Button x:Name="NavChrono" Style="{StaticResource NavAction}" ToolTip="Démarre ou arrête le chronomètre du dernier dossier de prise en charge">
            <StackPanel Orientation="Horizontal"><TextBlock x:Name="ChronoIcon" Text="&#xE916;" Style="{StaticResource Glyph}" Width="28"/><TextBlock x:Name="ChronoText" Text="Chronomètre"/></StackPanel>
          </Button>
          <Button x:Name="NavFollowUps" Style="{StaticResource NavAction}" Visibility="Collapsed" ToolTip="Demandes d'avis, rappels de révision et contrats à renouveler">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE715;" Style="{StaticResource Glyph}" Width="28" Foreground="#FAC775"/><TextBlock x:Name="FollowUpsText" Text="Relances" Foreground="#FAC775"/></StackPanel>
          </Button>
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- ================= page Révision ================= -->
    <ScrollViewer x:Name="PageRevision" Grid.Column="1" VerticalScrollBarVisibility="Auto">
      <Grid Margin="28,22,28,24">

        <!-- préparation -->
        <StackPanel x:Name="PrepPanel">
          <Grid Margin="0,0,0,16">
            <StackPanel>
              <TextBlock Text="Nouvelle intervention" FontSize="24" FontWeight="SemiBold"/>
              <TextBlock Text="Choisissez quoi faire, Atelys s'occupe du reste." Foreground="{StaticResource Muted}" Margin="0,2,0,0"/>
            </StackPanel>
            <Border x:Name="HistoryPill" HorizontalAlignment="Right" VerticalAlignment="Top" Background="#EEF0F3" CornerRadius="12" Padding="12,5" Visibility="Collapsed">
              <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE81C;" Style="{StaticResource Glyph}" Foreground="{StaticResource Muted}" Margin="0,0,6,0"/><TextBlock x:Name="HistoryText" Foreground="{StaticResource Muted}"/></StackPanel>
            </Border>
          </Grid>

          <Border Style="{StaticResource Card}" Margin="0,0,0,18">
            <DockPanel>
              <Border DockPanel.Dock="Left" Width="52" Height="52" CornerRadius="12" Background="#E6F1FB" Margin="0,0,16,0" VerticalAlignment="Top">
                <TextBlock Text="&#xE7F8;" Style="{StaticResource Glyph}" FontSize="24" Foreground="{StaticResource NavySel}" HorizontalAlignment="Center"/>
              </Border>
              <StackPanel>
                <TextBlock x:Name="PcTitle" Text="Analyse rapide du PC…" FontSize="16" FontWeight="SemiBold"/>
                <TextBlock x:Name="PcSpecs" Foreground="{StaticResource Muted}" Margin="0,3,0,10" TextWrapping="Wrap"/>
                <WrapPanel x:Name="PcPills"/>
              </StackPanel>
            </DockPanel>
          </Border>

          <TextBlock Text="Que faut-il faire ?" FontSize="15" FontWeight="SemiBold" Margin="0,0,0,10"/>
          <UniformGrid Columns="5" Margin="0,0,-10,18">
            <RadioButton x:Name="ModeRapide" GroupName="mode" Tag="Rapide" Style="{StaticResource Mode}">
              <StackPanel><TextBlock Text="&#xE945;" Style="{StaticResource Glyph}" FontSize="22" Foreground="#BA7517" HorizontalAlignment="Left"/>
                <TextBlock Text="Rapide" FontWeight="SemiBold" FontSize="14" Margin="0,8,0,0"/><TextBlock Text="30 à 60 min" Foreground="{StaticResource Muted}" FontSize="12"/></StackPanel>
            </RadioButton>
            <RadioButton x:Name="ModeComplet" GroupName="mode" Tag="Complet" Style="{StaticResource Mode}">
              <StackPanel><TextBlock Text="&#xE734;" Style="{StaticResource Glyph}" FontSize="22" Foreground="{StaticResource GreenDark}" HorizontalAlignment="Left"/>
                <TextBlock Text="Complet" FontWeight="SemiBold" FontSize="14" Margin="0,8,0,0"/><TextBlock Text="2 à 4 h" Foreground="{StaticResource Muted}" FontSize="12"/></StackPanel>
            </RadioButton>
            <RadioButton x:Name="ModeAudit" GroupName="mode" Tag="Audit" Style="{StaticResource Mode}">
              <StackPanel><TextBlock Text="&#xE9D9;" Style="{StaticResource Glyph}" FontSize="22" Foreground="{StaticResource NavySel}" HorizontalAlignment="Left"/>
                <TextBlock Text="Audit" FontWeight="SemiBold" FontSize="14" Margin="0,8,0,0"/><TextBlock Text="5 min, sans rien modifier" Foreground="{StaticResource Muted}" FontSize="12"/></StackPanel>
            </RadioButton>
            <RadioButton x:Name="ModeRevente" GroupName="mode" Tag="Revente" Style="{StaticResource Mode}">
              <StackPanel><TextBlock Text="&#xE8EC;" Style="{StaticResource Glyph}" FontSize="22" Foreground="#993556" HorizontalAlignment="Left"/>
                <TextBlock Text="Revente" FontWeight="SemiBold" FontSize="14" Margin="0,8,0,0"/><TextBlock Text="Fiche et effacement" Foreground="{StaticResource Muted}" FontSize="12"/></StackPanel>
            </RadioButton>
            <RadioButton x:Name="ModeNeuf" GroupName="mode" Tag="MiseEnService" Style="{StaticResource Mode}">
              <StackPanel><TextBlock Text="&#xE7F8;" Style="{StaticResource Glyph}" FontSize="22" Foreground="#534AB7" HorizontalAlignment="Left"/>
                <TextBlock Text="PC neuf" FontWeight="SemiBold" FontSize="14" Margin="0,8,0,0"/><TextBlock Text="Prêt à livrer" Foreground="{StaticResource Muted}" FontSize="12"/></StackPanel>
            </RadioButton>
          </UniformGrid>

          <Border Style="{StaticResource Card}" Margin="0,-6,0,18" Padding="16,12">
            <DockPanel>
              <TextBlock DockPanel.Dock="Left" Text="&#xE9CE;" Style="{StaticResource Glyph}" FontSize="20" Foreground="#C2362F" Margin="0,0,12,0" VerticalAlignment="Top"/>
              <StackPanel>
                <DockPanel>
                  <TextBlock DockPanel.Dock="Left" Text="Ou partez de ce que dit le client :" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,12,0"/>
                  <ComboBox x:Name="Symptom" Height="34" VerticalContentAlignment="Center" Padding="10,0"/>
                </DockPanel>
                <TextBlock x:Name="SymptomHint" Foreground="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,8,0,0" Visibility="Collapsed"/>
              </StackPanel>
            </DockPanel>
          </Border>

          <Border Style="{StaticResource Card}" Margin="0,0,0,18">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition/><RowDefinition Height="12"/><RowDefinition/><RowDefinition Height="12"/><RowDefinition/><RowDefinition Height="12"/><RowDefinition/></Grid.RowDefinitions>
              <StackPanel Grid.Row="6" Grid.ColumnSpan="3"><TextBlock Text="Dossier de prise en charge" Style="{StaticResource Label}"/>
                <ComboBox x:Name="DossierPick" Height="36" VerticalContentAlignment="Center" Padding="10,0"/></StackPanel>
              <StackPanel><TextBlock Text="Client" Style="{StaticResource Label}"/><TextBox x:Name="Client" Style="{StaticResource Field}" Tag="Nom du client"/></StackPanel>
              <StackPanel Grid.Column="2"><TextBlock Text="E-mail pour le compte rendu" Style="{StaticResource Label}"/><TextBox x:Name="ClientEmail" Style="{StaticResource Field}" Tag="client@exemple.fr"/></StackPanel>
              <StackPanel Grid.Row="2"><TextBlock Text="Type de client" Style="{StaticResource Label}"/><ComboBox x:Name="ClientType" Height="36" VerticalContentAlignment="Center" Padding="10,0"/></StackPanel>
              <StackPanel Grid.Row="2" Grid.Column="2"><TextBlock Text="Logiciels à installer" Style="{StaticResource Label}"/><ComboBox x:Name="Pack" Height="36" VerticalContentAlignment="Center" Padding="10,0"/></StackPanel>
              <StackPanel Grid.Row="4"><TextBlock Text="Technicien" Style="{StaticResource Label}"/><TextBox x:Name="Technician" Style="{StaticResource Field}"/></StackPanel>
              <StackPanel Grid.Row="4" Grid.Column="2"><TextBlock Text="Sauvegarder d'abord les documents vers (facultatif)" Style="{StaticResource Label}"/>
                <DockPanel><Button x:Name="BackupBrowse" DockPanel.Dock="Right" Style="{StaticResource Secondary}" Content="Parcourir" Margin="8,0,0,0"/><TextBox x:Name="Backup" Style="{StaticResource Field}" Tag="Disque externe, ex. E:\Sauvegardes"/></DockPanel></StackPanel>
            </Grid>
          </Border>

          <Border x:Name="TaskListBox" Style="{StaticResource Card}" Margin="0,0,0,18" Visibility="Collapsed">
            <StackPanel>
              <TextBlock Text="Tâches de l'intervention" FontWeight="SemiBold" Margin="0,0,0,6"/>
              <StackPanel x:Name="TaskPanel"/>
            </StackPanel>
          </Border>

          <DockPanel>
            <Button x:Name="Start" DockPanel.Dock="Right" Style="{StaticResource Primary}">
              <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE768;" Style="{StaticResource Glyph}" Margin="0,0,9,0"/><TextBlock Text="Lancer la révision"/></StackPanel>
            </Button>
            <WrapPanel VerticalAlignment="Center">
              <CheckBox x:Name="AutoReboot" Style="{StaticResource Switch}" IsChecked="True" Content="Redémarrer et reprendre seul" Margin="0,0,24,0"/>
              <CheckBox x:Name="DryRun" Style="{StaticResource Switch}" Content="Simulation" Margin="0,0,24,0"/>
              <Button x:Name="Customize" Style="{StaticResource Link}">
                <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE9E9;" Style="{StaticResource Glyph}" Margin="0,0,6,0"/><TextBlock x:Name="CustomizeText" Text="Personnaliser les tâches"/></StackPanel>
              </Button>
            </WrapPanel>
          </DockPanel>
        </StackPanel>

        <!-- intervention en cours -->
        <StackPanel x:Name="RunPanel" Visibility="Collapsed">
          <DockPanel Margin="0,0,0,18">
            <Grid DockPanel.Dock="Left" Width="84" Height="84" Margin="0,0,18,0">
              <Ellipse Stroke="{StaticResource Line}" StrokeThickness="9"/>
              <Path x:Name="RingArc" Stroke="{StaticResource Green}" StrokeThickness="9" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              <TextBlock x:Name="RingText" Text="0 %" FontSize="17" FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="Stop" Style="{StaticResource Secondary}">
                <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE71A;" Style="{StaticResource Glyph}" Margin="0,0,6,0"/><TextBlock Text="Arrêter"/></StackPanel>
              </Button>
              <StackPanel x:Name="DonePanel" Orientation="Horizontal" Visibility="Collapsed">
                <Button x:Name="NewRun" Style="{StaticResource Secondary}" Content="Nouvelle intervention" Margin="0,0,8,0"/>
                <Button x:Name="NotifyClient" Style="{StaticResource Secondary}" Content="Prévenir le client" Margin="0,0,8,0" Visibility="Collapsed"/>
                <Button x:Name="OpenClientReport" Style="{StaticResource Secondary}" Content="Compte rendu client" Margin="0,0,8,0"/>
                <Button x:Name="OpenReport" Style="{StaticResource Primary}" Content="Ouvrir le rapport"/>
              </StackPanel>
            </StackPanel>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="RunTitle" FontSize="20" FontWeight="SemiBold"/>
              <TextBlock x:Name="RunStatus" Foreground="{StaticResource Muted}" Margin="0,3,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>

          <UniformGrid Columns="4" Margin="0,0,-10,18">
            <Border Background="#EEF0F3" CornerRadius="10" Padding="14,10" Margin="0,0,10,0"><StackPanel><TextBlock Text="Espace libéré" Foreground="{StaticResource Muted}" FontSize="12"/><TextBlock x:Name="TileFreed" Text="0 o" FontSize="22" FontWeight="SemiBold"/></StackPanel></Border>
            <Border Background="#EEF0F3" CornerRadius="10" Padding="14,10" Margin="0,0,10,0"><StackPanel><TextBlock Text="Mises à jour" Foreground="{StaticResource Muted}" FontSize="12"/><TextBlock x:Name="TileUpdates" Text="0" FontSize="22" FontWeight="SemiBold"/></StackPanel></Border>
            <Border Background="#EEF0F3" CornerRadius="10" Padding="14,10" Margin="0,0,10,0"><StackPanel><TextBlock Text="Menaces" Foreground="{StaticResource Muted}" FontSize="12"/><TextBlock x:Name="TileThreats" Text="0" FontSize="22" FontWeight="SemiBold"/></StackPanel></Border>
            <Border Background="#EEF0F3" CornerRadius="10" Padding="14,10" Margin="0,0,10,0"><StackPanel><TextBlock Text="Température max." Foreground="{StaticResource Muted}" FontSize="12"/><TextBlock x:Name="TileTemp" Text="—" FontSize="22" FontWeight="SemiBold"/></StackPanel></Border>
          </UniformGrid>

          <Grid Margin="0,0,0,14">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="1.2*"/></Grid.ColumnDefinitions>
            <Border Style="{StaticResource Card}" VerticalAlignment="Top">
              <StackPanel><TextBlock Text="Étapes" FontWeight="SemiBold" FontSize="14" Margin="0,0,0,8"/><StackPanel x:Name="StepsPanel"/></StackPanel>
            </Border>
            <Border Grid.Column="2" Style="{StaticResource Card}" VerticalAlignment="Top">
              <StackPanel><TextBlock Text="Découvertes" FontWeight="SemiBold" FontSize="14" Margin="0,0,0,8"/>
                <TextBlock x:Name="FindEmpty" Text="Rien à signaler pour l'instant." Foreground="{StaticResource Muted}"/>
                <StackPanel x:Name="FindPanel"/></StackPanel>
            </Border>
          </Grid>

          <Border x:Name="FixCard" Style="{StaticResource Card}" Margin="0,0,0,18" Visibility="Collapsed">
            <StackPanel>
              <DockPanel Margin="0,0,0,10">
                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                  <Button x:Name="FixApply" Style="{StaticResource Secondary}" Content="Appliquer la sélection" Margin="0,0,8,0"/>
                  <Button x:Name="FixAll" Style="{StaticResource Primary}" Content="Tout corriger (corrections sûres)"/>
                </StackPanel>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <TextBlock Text="&#xE90F;" Style="{StaticResource Glyph}" FontSize="18" Foreground="#1D9E75" Margin="0,0,10,0"/>
                  <TextBlock x:Name="FixTitle" Text="Corrections proposées" FontSize="15" FontWeight="SemiBold"/>
                </StackPanel>
              </DockPanel>
              <TextBlock Text="Cochées d'office : les corrections sans risque. Les autres sont à valider avec le client." Foreground="{StaticResource Muted}" FontSize="12" Margin="0,0,0,8"/>
              <StackPanel x:Name="FixList"/>
            </StackPanel>
          </Border>

          <Button x:Name="ToggleLog" Style="{StaticResource Link}" HorizontalAlignment="Left" Margin="0,0,0,8">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#xE756;" Style="{StaticResource Glyph}" Margin="0,0,6,0"/><TextBlock x:Name="ToggleLogText" Text="Afficher le journal détaillé"/></StackPanel>
          </Button>
          <TextBox x:Name="Log" Visibility="Collapsed" Height="280" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap"
                   VerticalScrollBarVisibility="Auto" Background="#101828" Foreground="#E4E7EC" BorderThickness="0" Padding="12"/>
        </StackPanel>
      </Grid>
    </ScrollViewer>

    <!-- ================= page Boîte à outils ================= -->
    <DockPanel x:Name="PageTools" Grid.Column="1" Visibility="Collapsed" Margin="28,22,28,20">
      <Grid DockPanel.Dock="Top" Margin="0,0,0,16">
        <StackPanel>
          <TextBlock Text="Boîte à outils" FontSize="24" FontWeight="SemiBold"/>
          <TextBlock Text="Dépannages à la demande. Survolez un outil pour sa description ; le résultat s'affiche en bas." Foreground="{StaticResource Muted}" Margin="0,2,0,0"/>
        </StackPanel>
        <TextBox x:Name="ToolSearch" Style="{StaticResource Field}" Width="280" HorizontalAlignment="Right" VerticalAlignment="Center" Tag="Rechercher un outil…"/>
      </Grid>
      <Border DockPanel.Dock="Bottom" Background="#101828" CornerRadius="12" Height="220" Margin="0,14,0,0">
        <DockPanel>
          <DockPanel DockPanel.Dock="Top" Margin="14,10,14,4">
            <TextBlock x:Name="ToolStatus" Text="Prêt." Foreground="#E4E7EC" FontWeight="SemiBold"/>
          </DockPanel>
          <TextBox x:Name="ToolLog" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                   Background="#101828" Foreground="#E4E7EC" BorderThickness="0" Padding="12,4,12,10"/>
        </DockPanel>
      </Border>
      <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="ToolPanel"/></ScrollViewer>
    </DockPanel>

    <!-- ================= page Atelier en direct ================= -->
    <DockPanel x:Name="PageLive" Grid.Column="1" Visibility="Collapsed" Margin="28,22,28,20">
      <StackPanel DockPanel.Dock="Top" Margin="0,0,0,16">
        <TextBlock Text="Atelier en direct" FontSize="24" FontWeight="SemiBold"/>
        <TextBlock x:Name="LiveHint" Text="Les PC en cours de révision, mis à jour toutes les 5 secondes." Foreground="{StaticResource Muted}" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
      <ScrollViewer VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="LiveList"/></ScrollViewer>
    </DockPanel>

    <!-- ================= page Réglages ================= -->
    <DockPanel x:Name="PageSettings" Grid.Column="1" Visibility="Collapsed" Margin="28,22,28,20">
      <DockPanel DockPanel.Dock="Top" Margin="0,0,0,16">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="SetTestSms" Style="{StaticResource Secondary}" Content="Tester un SMS" Margin="0,0,8,0"/>
          <Button x:Name="SetTestMail" Style="{StaticResource Secondary}" Content="Tester un e-mail" Margin="0,0,8,0"/>
          <Button x:Name="SetOpenFile" Style="{StaticResource Secondary}" Content="Fichier complet" Margin="0,0,8,0"/>
          <Button x:Name="SetSave" Style="{StaticResource Primary}" Content="Enregistrer"/>
        </StackPanel>
        <StackPanel>
          <TextBlock Text="Réglages" FontSize="24" FontWeight="SemiBold"/>
          <TextBlock x:Name="SetStatus" Text="Enregistrés dans config\profil.json. Survolez un champ pour une aide." Foreground="{StaticResource Muted}" Margin="0,2,0,0"/>
        </StackPanel>
      </DockPanel>
      <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="SettingsForm" Margin="0,0,12,0"/></ScrollViewer>
    </DockPanel>
  </Grid>
</Window>
'@

# ======================================================================== utilitaires d'affichage
function New-GuiBrush { param([string]$Hex) (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Hex) }

function New-GuiText {
    param([string]$Text, [string]$Color = '#1D2433', [double]$Size = 13, [switch]$Bold, [switch]$Glyph, [switch]$Wrap)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text
    $t.Foreground = New-GuiBrush $Color
    $t.FontSize = $Size
    if ($Bold) { $t.FontWeight = 'SemiBold' }
    if ($Glyph) { $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe Fluent Icons, Segoe MDL2 Assets' }
    if ($Wrap) { $t.TextWrapping = 'Wrap' }
    $t.VerticalAlignment = 'Center'
    return $t
}

function New-GuiPill {
    param([string]$Text, [ValidateSet('ok', 'warn', 'bad', 'info')] [string]$Kind = 'info')
    $c = @{ ok = @('#E1F5EE', '#0F6E56'); warn = @('#FAEEDA', '#854F0B'); bad = @('#FCEBEB', '#A32D2D'); info = @('#E6F1FB', '#185FA5') }[$Kind]
    $b = New-Object System.Windows.Controls.Border
    $b.Background = New-GuiBrush $c[0]
    $b.CornerRadius = '11'
    $b.Padding = '10,3'
    $b.Margin = '0,0,8,6'
    $b.Child = New-GuiText -Text $Text -Color $c[1] -Size 12
    return $b
}

function Set-GuiRing {
    param([double]$Percent)
    $ui = $script:Gui.Ui
    $p = [Math]::Max(0, [Math]::Min(100, $Percent))
    $ui.RingText.Text = "{0:N0} %" -f $p
    $r = 37.5; $cx = 42; $cy = 42
    if ($p -ge 99.9) {
        $ui.RingArc.Data = [System.Windows.Media.Geometry]::Parse("M $cx,$($cy - $r) A $r,$r 0 1 1 $($cx - 0.01),$($cy - $r)")
        return
    }
    if ($p -le 0.1) { $ui.RingArc.Data = $null; return }
    $a = $p / 100 * 2 * [Math]::PI
    $x = $cx + $r * [Math]::Sin($a)
    $y = $cy - $r * [Math]::Cos($a)
    $large = if ($p -gt 50) { 1 } else { 0 }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $ui.RingArc.Data = [System.Windows.Media.Geometry]::Parse(("M {0},{1} A {2},{2} 0 {3} 1 {4},{5}" -f $cx.ToString($inv), ($cy - $r).ToString($inv), $r.ToString($inv), $large, $x.ToString($inv), $y.ToString($inv)))
}

function Get-QuickHealth {
    <# Coup d'œil sur le PC pour la carte d'accueil (quelques secondes, lecture seule). #>
    $res = @{ Title = $env:COMPUTERNAME; Specs = ''; Pills = @() }
    try {
        $cs = Get-CimInstance Win32_ComputerSystem
        $os = Get-CimInstance Win32_OperatingSystem
        $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name -replace '\(R\)|\(TM\)|CPU|@.*$', '' -replace '\s+', ' '
        $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $ver = if ($cv.PSObject.Properties['DisplayVersion']) { $cv.DisplayVersion } else { '' }
        $sysDisk = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
        $res.Title = "$($cs.Manufacturer) $($cs.Model) · $env:COMPUTERNAME".Trim()
        $res.Specs = "$($os.Caption -replace 'Microsoft ', '') $ver · $($cpu.Trim()) · $(Format-Size $cs.TotalPhysicalMemory) de mémoire · $(Format-Size $sysDisk.Free) libres sur $($env:SystemDrive)"
        $bad = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object HealthStatus -ne 'Healthy')
        if ($bad.Count) { $res.Pills += @{ T = 'Disque à surveiller'; K = 'bad' } } else { $res.Pills += @{ T = 'Disque sain'; K = 'ok' } }
        $total = $sysDisk.Free + $sysDisk.Used
        if ($total -gt 0 -and $sysDisk.Free / $total -lt 0.1) { $res.Pills += @{ T = 'Disque presque plein'; K = 'warn' } }
        if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) {
            $full = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
            $design = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($full -and $design -and $design.DesignedCapacity -gt 0) {
                $h = [Math]::Round(100 * $full.FullChargedCapacity / $design.DesignedCapacity)
                $res.Pills += @{ T = "Batterie $h %"; K = $(if ($h -lt 70) { 'warn' } else { 'ok' }) }
            }
        }
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            if ($mp.RealTimeProtectionEnabled) { $res.Pills += @{ T = 'Protégé'; K = 'ok' } } else { $res.Pills += @{ T = 'Protection coupée'; K = 'bad' } }
        } catch { }
        $bs = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1001; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 20 -ErrorAction SilentlyContinue).Count
        if ($bs) { $res.Pills += @{ T = "$bs écran(s) bleu(s) en 30 j"; K = 'bad' } }
        if ([int]$cv.CurrentBuild -lt 22000) { $res.Pills += @{ T = 'Windows 10 : fin de support'; K = 'warn' } }
    }
    catch { }
    return $res
}

# ======================================================================== fenêtre
function Show-AtelysGui {
    param([string]$Root, [string]$Technician)

    $reader = New-Object System.Xml.XmlNodeReader ([xml](Convert-XamlLanguage $script:GuiXaml))
    $win = [Windows.Markup.XamlReader]::Load($reader)
    $ui = @{}
    foreach ($m in [regex]::Matches($script:GuiXaml, 'x:Name="([A-Za-z]+)"')) {
        $n = $m.Groups[1].Value
        if (-not $ui.ContainsKey($n)) { $el = $win.FindName($n); if ($el) { $ui[$n] = $el } }
    }
    $script:Gui = @{
        Ui = $ui; Win = $win; Root = $Root; Boxes = @{}; FixBoxes = @(); DossierNum = ''; DossierList = @(); Proc = $null; ProgressFile = ''; Offset = [int64]0
        Report = ''; Applying = $false; Done = $false; RunKind = ''; Steps = [ordered]@{}; CurrentStage = ''; StageStart = $null
    }
    $shop = [string]$script:Ctx.Config.Atelier.Nom
    $ui.SideTech.Text = $Technician
    $ui.SideShop.Text = if ($shop) { $shop } else { 'Atelys' }
    $ui.Technician.Text = $Technician
    $ui.Technician.Add_TextChanged({ $script:Gui.Ui.SideTech.Text = $script:Gui.Ui.Technician.Text })

    # ---- historique de ce PC
    try {
        $h = Get-HistoryPath
        if (Test-Path $h) {
            $last = @(Get-Content $h -Raw -Encoding UTF8 | ConvertFrom-Json) | Select-Object -Last 1
            if ($last) {
                $ui.HistoryText.Text = "Déjà vu le $(([datetime]$last.Date).ToString('dd/MM/yyyy'))" + $(if ($last.Client) { " · $($last.Client)" } else { '' })
                $ui.HistoryPill.Visibility = 'Visible'
                if ($last.Client) { $ui.Client.Text = [string]$last.Client }
            }
        }
    } catch { }

    # ---- liste des tâches (repliée, pour personnaliser)
    $stage = -1; $panel = $null
    foreach ($t in Get-AtelysTasks) {
        if ($t.Stage -ne $stage) {
            $stage = $t.Stage
            $exp = New-Object System.Windows.Controls.Expander
            $exp.Header = "$($t.Stage). $(L $t.StageName)"
            $exp.IsExpanded = $false
            $exp.FontWeight = 'SemiBold'
            $exp.Margin = '0,3'
            $panel = New-Object System.Windows.Controls.WrapPanel
            $panel.Margin = '22,4,0,4'
            $exp.Content = $panel
            [void]$ui.TaskPanel.Children.Add($exp)
        }
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = if ($t.ReadOnly) { "$(L $t.Name) ($(L 'lecture seule'))" } else { L $t.Name }
        $cb.ToolTip = L $t.Description
        $cb.Tag = $t.Id
        $cb.FontWeight = 'Normal'
        $cb.Margin = '0,3,18,3'
        $cb.Width = 300
        $cb.Add_Click({ Update-GuiSelection -FromUser $true })
        [void]$panel.Children.Add($cb)
        $script:Gui.Boxes[$t.Id] = $cb
    }

    # ---- listes déroulantes
    foreach ($p in @('Standard') + @(Get-ClientProfiles)) { [void]$ui.ClientType.Items.Add($p) }
    foreach ($p in @('Aucun') + @($script:Ctx.Config.Packs.PSObject.Properties.Name)) { [void]$ui.Pack.Items.Add($p) }
    $ui.ClientType.SelectedIndex = 0
    $ui.Pack.SelectedIndex = 0
    [void]$ui.Symptom.Items.Add((L '— Choisir un symptôme —'))
    foreach ($s in Get-Symptoms) { [void]$ui.Symptom.Items.Add((L ([string]$s.Nom))) }
    $ui.Symptom.SelectedIndex = 0
    $script:Gui.Symptom = ''
    $ui.Symptom.Add_SelectionChanged({ if (-not $script:Gui.Applying) { Set-GuiSymptom } })

    # ---- boîte à outils en cartes
    Build-GuiToolCards

    # ---- événements
    foreach ($m in 'ModeRapide', 'ModeComplet', 'ModeAudit', 'ModeRevente', 'ModeNeuf') {
        $ui[$m].Add_Checked({ if (-not $script:Gui.Applying) { Set-GuiPreset } })
    }
    $ui.ClientType.Add_SelectionChanged({
        $def = (Get-ProfileTaskEdits ([string]$script:Gui.Ui.ClientType.SelectedItem)).Pack
        if ($def -and $script:Gui.Ui.Pack.Items.Contains($def)) { $script:Gui.Ui.Pack.SelectedItem = $def }
        Set-GuiPreset
    })
    $ui.Pack.Add_SelectionChanged({
        if ($script:Gui.Boxes.ContainsKey('install.pack')) {
            $script:Gui.Applying = $true
            $script:Gui.Boxes['install.pack'].IsChecked = ($script:Gui.Ui.Pack.SelectedIndex -gt 0)
            $script:Gui.Applying = $false
            Update-GuiSelection
        }
    })
    $ui.Customize.Add_Click({
        $b = $script:Gui.Ui.TaskListBox
        $b.Visibility = if ($b.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }
    })
    $ui.BackupBrowse.Add_Click({
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Où copier les documents du client avant l''intervention ?'
        if ($dlg.ShowDialog() -eq 'OK') { $script:Gui.Ui.Backup.Text = $dlg.SelectedPath }
    })
    $ui.Start.Add_Click({ Start-GuiRun })
    $ui.Stop.Add_Click({ Stop-GuiRun })
    $ui.NewRun.Add_Click({ $script:Gui.Ui.RunPanel.Visibility = 'Collapsed'; $script:Gui.Ui.PrepPanel.Visibility = 'Visible'; Update-GuiDossiers })
    $ui.OpenReport.Add_Click({ if ($script:Gui.Report) { Start-Process $script:Gui.Report } })
    $ui.OpenClientReport.Add_Click({
        if ($script:Gui.Report) {
            $c = Join-Path (Split-Path $script:Gui.Report) 'rapport-client.html'
            if (Test-Path $c) { Start-Process $c }
        }
    })
    $ui.ToggleLog.Add_Click({
        $l = $script:Gui.Ui.Log
        if ($l.Visibility -eq 'Visible') { $l.Visibility = 'Collapsed'; $script:Gui.Ui.ToggleLogText.Text = L 'Afficher le journal détaillé' }
        else { $l.Visibility = 'Visible'; $script:Gui.Ui.ToggleLogText.Text = L 'Masquer le journal détaillé'; $l.ScrollToEnd() }
    })
    $ui.NavRevision.Add_Checked({ Show-GuiPage 'PageRevision' })
    $ui.NavTools.Add_Checked({ Show-GuiPage 'PageTools' })
    $ui.NavLive.Add_Checked({ Show-GuiPage 'PageLive'; Update-GuiLive })
    $ui.NavSettings.Add_Checked({ Show-GuiPage 'PageSettings'; Build-GuiSettings })
    $ui.SetSave.Add_Click({ Save-GuiSettings })
    $ui.SetOpenFile.Add_Click({ Start-Process notepad.exe (Join-Path $script:Gui.Root 'config\profil.json') })
    $ui.SetTestSms.Add_Click({ Test-GuiSms })
    $ui.SetTestMail.Add_Click({ Test-GuiMail })
    $ui.NavDashboard.Add_Click({ Start-Process (New-Dashboard) })
    $ui.NavReports.Add_Click({ $d = Get-ReportRoot; New-Item -ItemType Directory -Force -Path $d | Out-Null; Start-Process explorer.exe $d })
    $ui.NavInvoices.Add_Click({ $d = Join-Path (Get-ReportRoot) 'factures'; New-Item -ItemType Directory -Force -Path $d | Out-Null; Start-Process explorer.exe $d })
    $ui.NavChrono.Add_Click({ Switch-GuiChrono })
    Update-GuiDossiers
    try {
        $fu = @(Get-FollowUps).Count
        if ($fu) { $ui.FollowUpsText.Text = (L 'Relances ({0})') -f $fu; $ui.NavFollowUps.Visibility = 'Visible' }
    } catch { }
    $ui.NavFollowUps.Add_Click({ $script:Gui.Ui.NavTools.IsChecked = $true; Start-GuiTool -Id 'ate.relances' })
    $ui.DossierPick.Add_SelectionChanged({ if (-not $script:Gui.Applying) { Set-GuiDossier } })
    $ui.NotifyClient.Add_Click({ if ($script:Gui.DossierNum) { Start-GuiTool -Id 'ate.pret' -Defaults @{ Dossier = $script:Gui.DossierNum } } })
    $ui.FixAll.Add_Click({
        foreach ($cb in $script:Gui.FixBoxes) { $cb.IsChecked = ($cb.Uid -eq 'Sur') }
        Start-GuiFixRun
    })
    $ui.FixApply.Add_Click({ Start-GuiFixRun })
    $lic = Get-AtelysLicence
    if ($lic.Mode -ne 'Libre' -and $lic.Mode -ne 'Valide') { $ui.SideShop.Text = "$($ui.SideShop.Text) · $(L $lic.Texte)" }
    $script:Gui.ChronoDossier = Get-Dossier ''
    $script:Gui.ChronoTick = 0
    Update-GuiChrono
    $ui.ToolSearch.Add_TextChanged({ Update-GuiToolFilter })

    $script:Gui.Applying = $true
    $ui.ModeRapide.IsChecked = $true
    $script:Gui.Applying = $false
    Set-GuiPreset

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(500)
    $timer.Add_Tick({
        Read-GuiProgress
        $script:Gui.ChronoTick++
        if ($script:Gui.ChronoTick % 10 -eq 0) { Update-GuiChrono; if ($script:Gui.Ui.PageLive.Visibility -eq 'Visible') { Update-GuiLive } }
    })
    $timer.Start()

    # La carte du PC se remplit une fois la fenêtre affichée (elle reste réactive)
    $win.Add_ContentRendered({
        $hlth = Get-QuickHealth
        $u = $script:Gui.Ui
        $u.PcTitle.Text = $hlth.Title
        $u.PcSpecs.Text = $hlth.Specs
        $u.PcPills.Children.Clear()
        foreach ($p in $hlth.Pills) { [void]$u.PcPills.Children.Add((New-GuiPill -Text $p.T -Kind $p.K)) }
    })
    $win.Add_Closing({
        param($s, $e)
        if ($script:Gui.Proc -and -not $script:Gui.Proc.HasExited) {
            $r = [System.Windows.MessageBox]::Show('Une opération est en cours. Elle continuera en arrière-plan si vous fermez cette fenêtre. Fermer quand même ?',
                'Atelys', 'YesNo', 'Warning')
            if ($r -ne 'Yes') { $e.Cancel = $true }
        }
    })
    [void]$win.ShowDialog()
    $timer.Stop()
}

# ======================================================================== chronomètre
function Update-GuiChrono {
    $d = $script:Gui.ChronoDossier
    $t = $script:Gui.Ui.ChronoText
    if (-not $d) { $t.Text = L 'Chronomètre'; return }
    $run = Test-DossierChronoRunning $d
    $name = [string]$d.Client
    if ($name.Length -gt 14) { $name = $name.Substring(0, 13) + '…' }
    $t.Text = "$(Format-Minutes (Get-DossierMinutes $d)) · $name"
    $t.Foreground = if ($run) { [Windows.Media.Brushes]::LightGreen } else { [Windows.Media.Brushes]::White }
    $script:Gui.Ui.ChronoIcon.Text = if ($run) { [string][char]0xE769 } else { [string][char]0xE768 }
}

function Switch-GuiChrono {
    $d = Get-Dossier ''
    if (-not $d) {
        [System.Windows.MessageBox]::Show((L 'Aucun dossier : créez d''abord une fiche de prise en charge (Boîte à outils › Atelier).'), 'Atelys') | Out-Null
        return
    }
    if (Test-DossierChronoRunning $d) { [void](Stop-DossierChrono $d) } else { [void](Start-DossierChrono $d) }
    $script:Gui.ChronoDossier = Get-Dossier $d.Numero
    Update-GuiChrono
}

# ======================================================================== préparation
function Get-GuiPresetName {
    foreach ($m in 'ModeRapide', 'ModeComplet', 'ModeAudit', 'ModeRevente', 'ModeNeuf') {
        if ($script:Gui.Ui[$m].IsChecked) { return [string]$script:Gui.Ui[$m].Tag }
    }
    return 'Personnalisé'
}

function Set-GuiSymptom {
    $ui = $script:Gui.Ui
    $i = $ui.Symptom.SelectedIndex
    if ($i -le 0) { $script:Gui.Symptom = ''; $ui.SymptomHint.Visibility = 'Collapsed'; return }
    $s = @(Get-Symptoms)[$i - 1]
    $script:Gui.Symptom = [string]$s.Nom
    $script:Gui.Applying = $true
    foreach ($m in 'ModeRapide', 'ModeComplet', 'ModeAudit', 'ModeRevente', 'ModeNeuf') { $ui[$m].IsChecked = $false }
    $ids = @(Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Ids @($s.Taches)) -Profile ([string]$ui.ClientType.SelectedItem) | ForEach-Object { $_.Id })
    foreach ($id in $script:Gui.Boxes.Keys) { $script:Gui.Boxes[$id].IsChecked = ($ids -contains $id) }
    $script:Gui.Applying = $false
    ($ui.Start.Content.Children | Select-Object -Last 1).Text = L 'Lancer le dépannage'
    $tools = @(@($s.Outils) | ForEach-Object { $t = Get-Tools -Id $_ | Select-Object -First 1; if ($t) { L $t.Name } })
    $hint = ((L '{0} tâches ciblées.') -f $ids.Count)
    if ($tools.Count) { $hint += ' ' + (L 'Outils utiles ensuite :') + ' ' + ($tools -join ' · ') + '.' }
    if (@($s.Pistes).Count) { $hint += "`n" + (L 'Pistes :') + "`n• " + ((@($s.Pistes) | ForEach-Object { L $_ }) -join "`n• ") }
    $ui.SymptomHint.Text = $hint
    $ui.SymptomHint.Visibility = 'Visible'
    Update-GuiSelection
}

function Set-GuiPreset {
    $name = Get-GuiPresetName
    if ($name -eq 'Personnalisé') { Update-GuiSelection; return }
    if ($script:Gui.Ui.Symptom.SelectedIndex -gt 0) {
        $script:Gui.Applying = $true
        $script:Gui.Ui.Symptom.SelectedIndex = 0
        $script:Gui.Applying = $false
        $script:Gui.Symptom = ''
        $script:Gui.Ui.SymptomHint.Visibility = 'Collapsed'
    }
    $script:Gui.Applying = $true
    $ids = @(Edit-TaskListForProfile -TaskList (Get-AtelysTasks -Preset $name) -Profile ([string]$script:Gui.Ui.ClientType.SelectedItem) | ForEach-Object { $_.Id })
    if ($script:Gui.Ui.Pack.SelectedIndex -gt 0) { $ids += 'install.pack' }
    foreach ($id in $script:Gui.Boxes.Keys) { $script:Gui.Boxes[$id].IsChecked = ($ids -contains $id) }
    $script:Gui.Applying = $false
    $label = @{ Rapide = 'Lancer la révision'; Complet = 'Lancer la révision'; Audit = 'Lancer l''audit'; Revente = 'Préparer la revente'; MiseEnService = 'Préparer le PC' }[$name]
    ($script:Gui.Ui.Start.Content.Children | Select-Object -Last 1).Text = L $label
    Update-GuiSelection
}

function Update-GuiSelection {
    param([bool]$FromUser = $false)
    if ($FromUser -and -not $script:Gui.Applying) {
        # Une modification manuelle = intervention personnalisée
        $script:Gui.Applying = $true
        foreach ($m in 'ModeRapide', 'ModeComplet', 'ModeAudit', 'ModeRevente', 'ModeNeuf') { $script:Gui.Ui[$m].IsChecked = $false }
        $script:Gui.Applying = $false
    }
    $n = @($script:Gui.Boxes.Values | Where-Object { $_.IsChecked }).Count
    $script:Gui.Ui.CustomizeText.Text = (L 'Personnaliser les {0} tâches') -f $n
}

# ======================================================================== intervention en cours
function Add-GuiLog {
    param([string]$Text)
    $box = if ($script:Gui.RunKind -eq 'tool' -or $script:Gui.Ui.PageTools.Visibility -eq 'Visible') { $script:Gui.Ui.ToolLog } else { $script:Gui.Ui.Log }
    $box.AppendText($Text + "`r`n")
    $box.ScrollToEnd()
}

function Set-GuiSteps {
    param([string[]]$Stages)
    $p = $script:Gui.Ui.StepsPanel
    $p.Children.Clear()
    $script:Gui.Steps = [ordered]@{}
    foreach ($s in $Stages) {
        $g = New-Object System.Windows.Controls.DockPanel
        $g.Margin = '0,4'
        $dot = New-Object System.Windows.Controls.Border
        $dot.Width = 24; $dot.Height = 24; $dot.CornerRadius = '12'; $dot.Margin = '0,0,10,0'
        $dot.BorderThickness = '1.5'; $dot.BorderBrush = New-GuiBrush '#D0D5DD'
        $glyph = New-GuiText -Text '' -Color '#FFFFFF' -Size 11 -Glyph
        $glyph.HorizontalAlignment = 'Center'
        $dot.Child = $glyph
        [System.Windows.Controls.DockPanel]::SetDock($dot, 'Left')
        $right = New-GuiText -Text '' -Color '#667085' -Size 12
        [System.Windows.Controls.DockPanel]::SetDock($right, 'Right')
        $name = New-GuiText -Text $s -Color '#667085'
        [void]$g.Children.Add($dot); [void]$g.Children.Add($right); [void]$g.Children.Add($name)
        [void]$p.Children.Add($g)
        $script:Gui.Steps[$s] = @{ Dot = $dot; Glyph = $glyph; Name = $name; Right = $right }
    }
}

function Set-GuiStepState {
    param([string]$Stage, [ValidateSet('pending', 'current', 'done')] [string]$State, [string]$Right = '')
    $s = $script:Gui.Steps[$Stage]
    if (-not $s) { return }
    switch ($State) {
        'current' {
            $s.Dot.Background = New-GuiBrush '#E1F5EE'; $s.Dot.BorderBrush = New-GuiBrush '#1D9E75'; $s.Dot.BorderThickness = '2'
            $s.Glyph.Text = ''; $s.Name.Foreground = New-GuiBrush '#1D2433'; $s.Name.FontWeight = 'SemiBold'
            $s.Right.Text = 'en cours'; $s.Right.Foreground = New-GuiBrush '#0F6E56'
        }
        'done' {
            $s.Dot.Background = New-GuiBrush '#1D9E75'; $s.Dot.BorderBrush = New-GuiBrush '#1D9E75'
            $s.Glyph.Text = [string][char]0xE73E; $s.Name.Foreground = New-GuiBrush '#1D2433'; $s.Name.FontWeight = 'Normal'
            $s.Right.Text = $Right; $s.Right.Foreground = New-GuiBrush '#667085'
        }
    }
}

function Add-GuiFinding {
    param([string]$Severity, [string]$Title, [string]$Sub)
    $u = $script:Gui.Ui
    $u.FindEmpty.Visibility = 'Collapsed'
    $look = @{ Critique = @([char]0xEA39, '#B42318'); Attention = @([char]0xE7BA, '#B54708'); Info = @([char]0xE946, '#185FA5') }[$Severity]
    if (-not $look) { $look = @([char]0xE946, '#185FA5') }
    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = '0,5'
    $ic = New-GuiText -Text ([string]$look[0]) -Color $look[1] -Size 17 -Glyph
    $ic.VerticalAlignment = 'Top'; $ic.Margin = '0,1,10,0'
    [System.Windows.Controls.DockPanel]::SetDock($ic, 'Left')
    $st = New-Object System.Windows.Controls.StackPanel
    [void]$st.Children.Add((New-GuiText -Text $Title -Bold -Wrap))
    if ($Sub) { [void]$st.Children.Add((New-GuiText -Text $Sub -Color '#667085' -Size 12 -Wrap)) }
    [void]$row.Children.Add($ic); [void]$row.Children.Add($st)
    if ($Severity -eq 'Info') { [void]$u.FindPanel.Children.Add($row) } else { $u.FindPanel.Children.Insert(0, $row) }
}

function Start-GuiRun {
    $ui = $script:Gui.Ui
    if ($script:Gui.Proc -and -not $script:Gui.Proc.HasExited) {
        [System.Windows.MessageBox]::Show('Une opération est déjà en cours.', 'Atelys') | Out-Null
        return
    }
    $tasks = @(Get-AtelysTasks | Where-Object { $script:Gui.Boxes[$_.Id].IsChecked })
    $ids = @($tasks | ForEach-Object { $_.Id })
    if (-not $ids.Count) { [System.Windows.MessageBox]::Show('Choisissez un mode ou cochez au moins une tâche.', 'Atelys') | Out-Null; return }
    $preset = Get-GuiPresetName
    $modeTxt = if ($preset -eq 'Personnalisé' -and $script:Gui.Symptom) { Get-SymptomLabel $script:Gui.Symptom } else { Get-ModeLabel $preset }
    $msg = (L 'Lancer {0} tâche(s) en mode {1}') -f $ids.Count, (L $modeTxt)
    if ($ui.DryRun.IsChecked) { $msg += ' ' + (L '(simulation, rien ne sera modifié)') }
    $msg += " ?`n`n" + (L 'Branchez le portable sur secteur et fermez les navigateurs du client.')
    if ([System.Windows.MessageBox]::Show($msg, 'Atelys', 'YesNo', 'Question') -ne 'Yes') { return }

    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $script:Gui.Root 'Atelys.ps1')`"",
        '-Auto', '-Taches', ($ids -join ','), '-Technicien', "`"$($ui.Technician.Text)`"")
    if ($preset -ne 'Personnalisé') { $argList += @('-Mode', $preset) }
    elseif ($script:Gui.Symptom) { $argList += @('-Symptome', "`"$($script:Gui.Symptom)`"") }
    if ($script:Gui.DossierNum) { $argList += @('-Dossier', $script:Gui.DossierNum) }
    if ($ui.DryRun.IsChecked) { $argList += '-Simulation' }
    if (-not $ui.AutoReboot.IsChecked) { $argList += '-SansRedemarrage' }
    if ($ui.Client.Text.Trim()) { $argList += @('-Client', "`"$($ui.Client.Text.Trim())`"") }
    if ($ui.Backup.Text.Trim()) { $argList += @('-Sauvegarde', "`"$($ui.Backup.Text.Trim())`"") }
    if ($ui.ClientEmail.Text.Trim()) { $argList += @('-EmailClient', "`"$($ui.ClientEmail.Text.Trim())`"") }
    if ($ui.ClientType.SelectedIndex -gt 0) { $argList += @('-Profil', "`"$($ui.ClientType.SelectedItem)`"") }
    if ($ui.Pack.SelectedIndex -gt 0) { $argList += @('-Pack', "`"$($ui.Pack.SelectedItem)`"") }
    if ($preset -eq 'MiseEnService') {
        Add-Type -AssemblyName Microsoft.VisualBasic
        $nm = [Microsoft.VisualBasic.Interaction]::InputBox('Nouveau nom du PC (vide = garder le nom actuel) :', 'PC neuf', '')
        $acc = [Microsoft.VisualBasic.Interaction]::InputBox('Compte local à créer pour le client (vide = aucun) :', 'PC neuf', '')
        if ($nm) { $argList += @('-NomPC', "`"$nm`"") }
        if ($acc) {
            $argList += @('-CompteClient', "`"$acc`"")
            $pw = [Microsoft.VisualBasic.Interaction]::InputBox("Mot de passe du compte $acc (vide = aucun) :", 'PC neuf', '')
            if ($pw) { $argList += @('-MotDePasseClient', "`"$pw`"") }
        }
    }
    $script:Gui.ProgressFile = Join-Path $env:TEMP ("atelys-{0}.jsonl" -f (Get-Date -Format 'yyyyMMddHHmmss'))
    New-Item -ItemType File -Force -Path $script:Gui.ProgressFile | Out-Null
    $argList += @('-FichierProgression', "`"$($script:Gui.ProgressFile)`"")
    $script:Gui.Offset = [int64]0
    $script:Gui.Report = ''
    $script:Gui.Done = $false
    $script:Gui.RunKind = 'revision'
    $script:Gui.CurrentStage = ''

    # Bascule sur l'écran de suivi
    $ui.Log.Clear()
    $ui.FindPanel.Children.Clear()
    $ui.FindEmpty.Visibility = 'Visible'
    $ui.FixCard.Visibility = 'Collapsed'
    foreach ($t in 'TileFreed', 'TileUpdates', 'TileThreats') { $ui[$t].Text = '0' }
    $ui.TileFreed.Text = '0 o'; $ui.TileTemp.Text = '—'
    Set-GuiSteps -Stages @($tasks | ForEach-Object { $_.StageName } | Select-Object -Unique)
    Set-GuiRing 0
    $who = if ($ui.Client.Text.Trim()) { " · $($ui.Client.Text.Trim())" } else { '' }
    $runLabel = if ($preset -eq 'Personnalisé' -and $script:Gui.Symptom) { L (Get-SymptomLabel $script:Gui.Symptom) } else { L (Get-ModeLabel $preset) }
    $ui.RunTitle.Text = "$runLabel$who" + $(if ($ui.DryRun.IsChecked) { ' (simulation)' } else { '' })
    $ui.RunStatus.Text = L 'Démarrage…'
    $ui.Stop.Visibility = 'Visible'
    $ui.DonePanel.Visibility = 'Collapsed'
    $ui.PrepPanel.Visibility = 'Collapsed'
    $ui.RunPanel.Visibility = 'Visible'

    $exe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $exe)) { $exe = (Get-Process -Id $PID).Path }
    $script:Gui.Proc = Start-Process -FilePath $exe -ArgumentList $argList -WindowStyle Hidden -PassThru
}

function Stop-GuiRun {
    $p = $script:Gui.Proc
    if (-not $p -or $p.HasExited) { return }
    $r = [System.Windows.MessageBox]::Show(
        'Arrêter maintenant ? La tâche en cours sera interrompue (un service arrêté peut rester arrêté jusqu''au prochain redémarrage).',
        'Atelys', 'YesNo', 'Warning')
    if ($r -ne 'Yes') { return }
    & taskkill.exe /PID $p.Id /T /F | Out-Null
    Add-GuiLog '— Arrêt demandé par le technicien —'
    Reset-GuiControls
    if ($script:Gui.RunKind -eq 'tool') { $script:Gui.Ui.ToolStatus.Text = L 'Arrêté.' } else { $script:Gui.Ui.RunStatus.Text = L 'Arrêté par le technicien.' }
}

function Reset-GuiControls {
    $ui = $script:Gui.Ui
    $ui.Stop.Visibility = 'Collapsed'
    $ui.DonePanel.Visibility = 'Visible'
}

# ======================================================================== pages
function Show-GuiPage {
    param([string]$Name)
    foreach ($p in 'PageRevision', 'PageTools', 'PageLive', 'PageSettings') {
        $script:Gui.Ui[$p].Visibility = if ($p -eq $Name) { 'Visible' } else { 'Collapsed' }
    }
}

# ---------------------------------------------------------------- atelier en direct
function Update-GuiLive {
    $ui = $script:Gui.Ui
    $ui.LiveList.Children.Clear()
    if (-not (Get-LiveFolder)) {
        $ui.LiveHint.Text = L 'Indiquez un dossier partagé (NAS, partage réseau) dans Réglages › Votre atelier › Dossier partagé : chaque PC en révision y publiera son avancement.'
        return
    }
    $items = @(Get-LiveStatuses)
    $ui.LiveHint.Text = (L '{0} PC suivi(s) — mis à jour toutes les 5 secondes.') -f $items.Count
    foreach ($s in $items) {
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $script:Gui.Win.FindResource('Card'); $card.Width = 300; $card.Margin = '0,0,14,14'
        $st = New-Object System.Windows.Controls.StackPanel
        $color = switch ($s.Etat) { 'Terminé' { '#0F6E56' } 'Redémarrage' { '#9A5B07' } default { '#0C447C' } }
        $age = [int]((Get-Date) - [datetime]$s.MisAJour).TotalMinutes
        $stale = ($s.Etat -ne 'Terminé' -and $age -ge 15)
        [void]$st.Children.Add((New-GuiText -Text ([string]$s.Ordinateur) -Size 15 -Bold))
        $who = @([string]$s.Client, [string]$s.Dossier) | Where-Object { $_ }
        if ($who) { [void]$st.Children.Add((New-GuiText -Text ($who -join ' · ') -Color '#475467' -Size 12.5)) }
        $etat = if ($stale) { (L 'Sans nouvelles depuis {0} min') -f $age } else { L ([string]$s.Etat) }
        [void]$st.Children.Add((New-GuiText -Text ("$etat · $(L ([string]$s.Mode))") -Color $(if ($stale) { '#C2362F' } else { $color }) -Size 12.5 -Bold))
        $pb = New-Object System.Windows.Controls.ProgressBar
        $pb.Height = 8; $pb.Margin = '0,8,0,6'; $pb.Maximum = [Math]::Max(1, [int]$s.Total); $pb.Value = [int]$s.Index
        $pb.Foreground = New-GuiBrush '#1D9E75'
        [void]$st.Children.Add($pb)
        if ($s.Tache) { $t = New-GuiText -Text ("$(L ([string]$s.Tache)) ($($s.Index)/$($s.Total))") -Color '#667085' -Size 12; $t.TextWrapping = 'Wrap'; [void]$st.Children.Add($t) }
        $pts = @()
        if ([int]$s.Critiques) { $pts += (L '{0} critique(s)') -f $s.Critiques }
        if ([int]$s.Attention) { $pts += (L '{0} à surveiller') -f $s.Attention }
        if ($pts.Count) { [void]$st.Children.Add((New-GuiText -Text ($pts -join ' · ') -Color $(if ([int]$s.Critiques) { '#C2362F' } else { '#9A5B07' }) -Size 12)) }
        [void]$st.Children.Add((New-GuiText -Text ((L 'Commencé à {0}, technicien : {1}') -f ([datetime]$s.Debut).ToString('HH:mm'), $s.Technicien) -Color '#98A2B3' -Size 11.5))
        if ($s.Etat -eq 'Terminé' -and $s.Rapport) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $script:Gui.Win.FindResource('Link'); $b.Content = L 'Ouvrir le rapport'; $b.Tag = [string]$s.Rapport; $b.HorizontalAlignment = 'Left'
            $b.Add_Click({ param($src, $ea) if (Test-Path ([string]$src.Tag)) { Start-Process ([string]$src.Tag) } })
            [void]$st.Children.Add($b)
        }
        $card.Child = $st
        [void]$ui.LiveList.Children.Add($card)
    }
}

# ---------------------------------------------------------------- réglages
$script:SettingsFields = @(
    @{ S = 'Votre atelier' },
    @{ K = 'Atelier.Nom'; L = 'Nom de l''atelier' }, @{ K = 'Atelier.Telephone'; L = 'Téléphone' }, @{ K = 'Atelier.Email'; L = 'E-mail' },
    @{ K = 'Atelier.Site'; L = 'Site web' }, @{ K = 'Atelier.Horaires'; L = 'Horaires (repris dans les SMS)' },
    @{ K = 'Atelier.Logo'; L = 'Logo (PNG, JPG ou SVG)'; T = 'file' },
    @{ K = 'Atelier.LienAvis'; L = 'Lien pour laisser un avis (QR code du compte rendu)'; H = 'Google : fiche d''établissement › Demander des avis' },
    @{ K = 'Atelier.FormatEtiquette'; L = 'Format des étiquettes (mm)'; T = 'choice'; C = @('62x29', '89x36', '54x25', '102x51') },
    @{ K = 'Atelier.DossierPartage'; L = 'Dossier partagé pour « Atelier en direct »'; T = 'folder'; H = 'Ex. \\NAS\Atelys : chaque PC en révision y publie son avancement' },
    @{ K = 'Atelier.ChronoAuto'; L = 'Démarrer le chronomètre du dossier au lancement d''une révision'; T = 'bool' },
    @{ K = 'Atelier.Conseils'; L = 'Conseils au client (un par ligne, 3 au plus)'; T = 'list' },
    @{ K = 'Atelier.ConditionsDepot'; L = 'Conditions du bon de dépôt (vide = texte par défaut)'; T = 'multi' },
    @{ S = 'Entreprise et facturation' },
    @{ K = 'Entreprise.RaisonSociale'; L = 'Raison sociale' }, @{ K = 'Entreprise.Adresse'; L = 'Adresse' }, @{ K = 'Entreprise.SIRET'; L = 'SIRET' },
    @{ K = 'Entreprise.TVAIntracom'; L = 'N° de TVA intracommunautaire' }, @{ K = 'Entreprise.FranchiseTVA'; L = 'Franchise en base de TVA (micro-entreprise)'; T = 'bool' },
    @{ K = 'Entreprise.IBAN'; L = 'IBAN (sur les factures)' }, @{ K = 'Entreprise.PrefixeFacture'; L = 'Préfixe des factures' },
    @{ K = 'Entreprise.Mentions'; L = 'Mentions légales des factures'; T = 'multi' },
    @{ K = 'Devis.TVA'; L = 'Taux de TVA (%)'; T = 'number' }, @{ K = 'Devis.Devise'; L = 'Devise' },
    @{ K = 'Devis.TauxHoraire'; L = 'Taux horaire HT (main d''œuvre au temps passé ; 0 = non facturée)'; T = 'number' },
    @{ K = 'Devis.ArrondiMinutes'; L = 'Arrondi du temps facturé (minutes)'; T = 'number' },
    @{ S = 'E-mail (envoi des comptes rendus)' },
    @{ K = 'Email.Serveur'; L = 'Serveur SMTP'; H = 'Ex. smtp.gmail.com, ssl0.ovh.net, smtp.office365.com' }, @{ K = 'Email.Port'; L = 'Port'; T = 'number' },
    @{ K = 'Email.Ssl'; L = 'Connexion chiffrée (SSL/TLS)'; T = 'bool' }, @{ K = 'Email.Utilisateur'; L = 'Identifiant' },
    @{ K = 'Email.MotDePasse'; L = 'Mot de passe (Gmail : mot de passe d''application)'; T = 'password' },
    @{ K = 'Email.Expediteur'; L = 'Adresse de l''expéditeur' }, @{ K = 'Email.Objet'; L = 'Objet des comptes rendus' },
    @{ S = 'SMS' },
    @{ K = 'Sms.Url'; L = 'Adresse de l''API de votre fournisseur'; H = 'Variables : {numero} {numero_plus} {message} {expediteur}. Exemples dans « Fichier complet ».' },
    @{ K = 'Sms.Methode'; L = 'Méthode'; T = 'choice'; C = @('POST', 'GET') }, @{ K = 'Sms.Entetes'; L = 'En-têtes (JSON, ex. {"api-key": "…"})'; T = 'json' },
    @{ K = 'Sms.Corps'; L = 'Corps de la requête'; T = 'multi' }, @{ K = 'Sms.Expediteur'; L = 'Nom de l''expéditeur' }, @{ K = 'Sms.Indicatif'; L = 'Indicatif du pays' },
    @{ K = 'Sms.MessagePret'; L = 'Message « c''est prêt »'; T = 'multi'; H = 'Variables : {client} {materiel} {dossier} {montant} {atelier} {horaires} {telephone}' },
    @{ K = 'Sms.MessageAvis'; L = 'Message de demande d''avis (3 jours après)'; T = 'multi'; H = '{lienavis} = votre lien d''avis' },
    @{ K = 'Sms.MessageRevision'; L = 'Message de rappel de révision (12 mois après)'; T = 'multi' },
    @{ S = 'Général' },
    @{ K = 'Langue'; L = 'Langue de l''interface et du compte rendu client'; T = 'choice'; C = @('fr', 'en') },
    @{ K = 'Mesures.Ressenti'; L = 'Test de ressenti avant / après (30 s au début et à la fin)'; T = 'bool' },
    @{ K = 'Ia.Cle'; L = 'Clé d''API Anthropic (avis de l''IA sur les cas difficiles)'; T = 'password' },
    @{ K = 'Ia.Modele'; L = 'Modèle'; T = 'choice'; C = @('claude-sonnet-5-5', 'claude-opus-5-5', 'claude-haiku-5-5') }
)

function Get-ConfigValue {
    param($Obj, [string]$Path)
    $cur = $Obj
    foreach ($part in $Path -split '\.') {
        if ($null -eq $cur -or -not $cur.PSObject.Properties[$part]) { return $null }
        $cur = $cur.$part
    }
    return $cur
}

function Set-ConfigValue {
    param($Obj, [string]$Path, $Value)
    $parts = $Path -split '\.'
    $cur = $Obj
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        if (-not $cur.PSObject.Properties[$parts[$i]]) { $cur | Add-Member -NotePropertyName $parts[$i] -NotePropertyValue ([pscustomobject]@{}) }
        $cur = $cur.($parts[$i])
    }
    $cur | Add-Member -NotePropertyName $parts[-1] -NotePropertyValue $Value -Force
}

function Build-GuiSettings {
    $ui = $script:Gui.Ui
    $ui.SettingsForm.Children.Clear()
    $script:Gui.SetCtl = @{}
    $cfg = $script:Ctx.Config
    $card = $null; $grid = $null
    foreach ($f in $script:SettingsFields) {
        if ($f.ContainsKey('S')) {
            $card = New-Object System.Windows.Controls.Border
            $card.Style = $script:Gui.Win.FindResource('Card'); $card.Margin = '0,0,0,16'
            $grid = New-Object System.Windows.Controls.StackPanel
            [void]$grid.Children.Add((New-GuiText -Text (L $f.S) -Size 15 -Bold))
            $card.Child = $grid
            [void]$ui.SettingsForm.Children.Add($card)
            continue
        }
        $v = Get-ConfigValue $cfg $f.K
        $type = if ($f.ContainsKey('T')) { $f.T } else { 'text' }
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Margin = '0,10,0,0'
        if ($f.ContainsKey('H')) { $row.ToolTip = L $f.H }
        if ($type -ne 'bool') { [void]$row.Children.Add((New-GuiText -Text (L $f.L) -Color '#475467' -Size 12.5)) }
        $ctl = $null
        switch ($type) {
            'bool' { $ctl = New-Object System.Windows.Controls.CheckBox; $ctl.Content = L $f.L; $ctl.IsChecked = [bool]$v }
            'choice' {
                $ctl = New-Object System.Windows.Controls.ComboBox; $ctl.IsEditable = $true; $ctl.Height = 34
                foreach ($c in $f.C) { [void]$ctl.Items.Add($c) }
                $ctl.Text = [string]$v
            }
            'password' { $ctl = New-Object System.Windows.Controls.PasswordBox; $ctl.Password = [string]$v; $ctl.Height = 34; $ctl.Padding = '8,6' }
            default {
                $ctl = New-Object System.Windows.Controls.TextBox
                $ctl.Style = $script:Gui.Win.FindResource('Field')
                if ($type -eq 'list') { $ctl.Text = (@($v) | Where-Object { $_ }) -join "`r`n" }
                elseif ($type -eq 'json') { $ctl.Text = if ($null -ne $v) { ConvertTo-Json $v -Compress -Depth 5 } else { '' } }
                else { $ctl.Text = [string]$v }
                if ($type -in 'multi', 'list', 'json') { $ctl.AcceptsReturn = $true; $ctl.TextWrapping = 'Wrap'; $ctl.Height = 64; $ctl.VerticalContentAlignment = 'Top' }
            }
        }
        if ($type -in 'file', 'folder') {
            $dp = New-Object System.Windows.Controls.DockPanel
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $script:Gui.Win.FindResource('Secondary'); $b.Content = L 'Parcourir'; $b.Margin = '8,0,0,0'; $b.Tag = $type
            [System.Windows.Controls.DockPanel]::SetDock($b, 'Right')
            $target = $ctl
            $b.Add_Click({
                param($src, $ea)
                Add-Type -AssemblyName System.Windows.Forms
                $tb = $src.Parent.Children | Where-Object { $_ -is [System.Windows.Controls.TextBox] } | Select-Object -First 1
                if ([string]$src.Tag -eq 'file') {
                    $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Filter = 'Images|*.png;*.jpg;*.jpeg;*.svg'
                    if ($d.ShowDialog() -eq 'OK') { $tb.Text = $d.FileName }
                } else {
                    $d = New-Object System.Windows.Forms.FolderBrowserDialog
                    if ($d.ShowDialog() -eq 'OK') { $tb.Text = $d.SelectedPath }
                }
            }.GetNewClosure())
            [void]$dp.Children.Add($b); [void]$dp.Children.Add($ctl)
            [void]$row.Children.Add($dp)
        }
        else { [void]$row.Children.Add($ctl) }
        $script:Gui.SetCtl[$f.K] = @{ Ctl = $ctl; T = $type }
        [void]$grid.Children.Add($row)
    }
    $ui.SetStatus.Text = L 'Enregistrés dans config\profil.json. Survolez un champ pour une aide.'
}

function Save-GuiSettings {
    $ui = $script:Gui.Ui
    $root = $script:Gui.Root
    $pf = Join-Path $root 'config\profil.json'
    $prof = if (Test-Path $pf) { Get-Content $pf -Raw -Encoding UTF8 | ConvertFrom-Json } else { [pscustomobject]@{} }
    $def = Get-Content (Join-Path $root 'config\defaut.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $errors = @()
    foreach ($k in $script:Gui.SetCtl.Keys) {
        $e = $script:Gui.SetCtl[$k]; $c = $e.Ctl
        $val = switch ($e.T) {
            'bool' { [bool]$c.IsChecked }
            'password' { $c.Password }
            'choice' { $c.Text }
            'number' {
                $n = 0.0
                if ([double]::TryParse(($c.Text -replace ',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $n } else { $errors += $k; $null }
            }
            'list' { @($c.Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            'json' { if ($c.Text.Trim()) { try { $c.Text | ConvertFrom-Json } catch { $errors += $k; $null } } else { [pscustomobject]@{} } }
            default { $c.Text }
        }
        if ($errors -contains $k) { continue }
        $old = Get-ConfigValue $prof $k
        $dv = Get-ConfigValue $def $k
        $same = (ConvertTo-Json $val -Compress -Depth 5) -eq (ConvertTo-Json $dv -Compress -Depth 5)
        # Valeur identique au réglage livré et absente du profil : inutile de la recopier
        if ($same -and $null -eq $old) { continue }
        Set-ConfigValue $prof $k $val
    }
    if ($errors.Count) { [System.Windows.MessageBox]::Show(((L 'Valeur incorrecte : {0}') -f ($errors -join ', ')), 'Atelys') | Out-Null; return }
    try {
        if (Test-Path $pf) { Copy-Item $pf "$pf.bak" -Force }
        [System.IO.File]::WriteAllText($pf, (ConvertTo-Json $prof -Depth 10), (New-Object System.Text.UTF8Encoding $false))
        Initialize-Atelys -Root $root
        $ui.SetStatus.Text = (L 'Enregistré à {0}. Copie de l''ancien fichier : profil.json.bak') -f (Get-Date -Format 'HH:mm')
    }
    catch { [System.Windows.MessageBox]::Show(((L 'Enregistrement impossible : {0}') -f $_.Exception.Message), 'Atelys') | Out-Null }
}

function Test-GuiSms {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $n = [Microsoft.VisualBasic.Interaction]::InputBox((L 'Numéro de téléphone pour le SMS de test (enregistrez d''abord vos réglages) :'), 'Atelys', '')
    if (-not $n) { return }
    try { $r = Send-Sms -To $n -Message ((L 'Test Atelys : les SMS de {0} fonctionnent.') -f [string]$script:Ctx.Config.Atelier.Nom); [System.Windows.MessageBox]::Show($r, 'Atelys') | Out-Null }
    catch { [System.Windows.MessageBox]::Show(((L 'Échec : {0}') -f $_.Exception.Message), 'Atelys', 'OK', 'Warning') | Out-Null }
}

function Test-GuiMail {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $to = [Microsoft.VisualBasic.Interaction]::InputBox((L 'Adresse pour l''e-mail de test (enregistrez d''abord vos réglages) :'), 'Atelys', [string]$script:Ctx.Config.Atelier.Email)
    if (-not $to) { return }
    try {
        $ok = Send-Mail -To $to -Subject (L 'Test Atelys') -Body (L 'Les e-mails d''Atelys fonctionnent.')
        [System.Windows.MessageBox]::Show($(if ($ok) { L 'E-mail envoyé.' } else { L 'Réglages SMTP incomplets.' }), 'Atelys') | Out-Null
    }
    catch { [System.Windows.MessageBox]::Show(((L 'Échec : {0}') -f $_.Exception.Message), 'Atelys', 'OK', 'Warning') | Out-Null }
}

# ======================================================================== corrections proposées
function Show-GuiFixes {
    param([string]$ReportDir)
    $ui = $script:Gui.Ui
    $script:Gui.FixBoxes = @()
    $ui.FixList.Children.Clear()
    $all = @(Read-FixProposals $ReportDir)
    if (-not $all.Count) { $ui.FixCard.Visibility = 'Collapsed'; return }
    $tags = @{ Sur = @('sûre', '#E1F5EE', '#0F6E56'); AValider = @('à valider', '#FEF3E2', '#9A5B07'); Manuel = @('saisie requise', '#E6F1FB', '#0C447C'); Conseil = @('conseil', '#F2F4F7', '#475467') }
    $order = @{ Sur = 0; AValider = 1; Manuel = 2; Conseil = 3 }
    foreach ($p in @($all | Sort-Object { $order[[string]$_.Genre] })) {
        $t = $tags[[string]$p.Genre]
        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,4,0,6'
        $head = New-Object System.Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'
        $name = New-GuiText -Text (L $p.Nom) -Size 13.5 -Bold
        $badge = New-Object System.Windows.Controls.Border
        $badge.Background = New-GuiBrush $t[1]; $badge.CornerRadius = '9'; $badge.Padding = '8,1'; $badge.Margin = '8,0,0,0'
        $badge.Child = New-GuiText -Text (L $t[0]) -Color $t[2] -Size 11
        [void]$head.Children.Add($name); [void]$head.Children.Add($badge)
        $body = New-Object System.Windows.Controls.StackPanel
        [void]$body.Children.Add($head)
        $why = (@($p.Constats) | Select-Object -First 3 | ForEach-Object { L $_ }) -join ' · '
        if ($p.PSObject.Properties['Memoire'] -and $p.Memoire) { $why += "  —  $(L $p.Memoire)" }
        $sub = New-GuiText -Text $why -Color '#667085' -Size 12
        $sub.TextWrapping = 'Wrap'
        [void]$body.Children.Add($sub)
        if ($p.Explication) { $x = New-GuiText -Text (L $p.Explication) -Color '#98A2B3' -Size 11.5; $x.TextWrapping = 'Wrap'; [void]$body.Children.Add($x) }
        if ($p.Genre -eq 'Sur' -or $p.Genre -eq 'AValider') {
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.IsChecked = ($p.Genre -eq 'Sur'); $cb.Tag = $p.Id; $cb.Uid = [string]$p.Genre
            $cb.VerticalAlignment = 'Top'; $cb.Margin = '0,2,10,0'
            [System.Windows.Controls.DockPanel]::SetDock($cb, 'Left')
            [void]$row.Children.Add($cb)
            $script:Gui.FixBoxes += $cb
        }
        elseif ($p.Genre -eq 'Manuel') {
            $tool = @(@($p.Actions) | ForEach-Object { ConvertFrom-FixAction $_ } | Where-Object Type -eq 'outil')[0]
            if ($tool) {
                $btn = New-Object System.Windows.Controls.Button
                $btn.Style = $script:Gui.Win.FindResource('Secondary'); $btn.Content = L 'Ouvrir l''outil'; $btn.Tag = $tool.Id
                $btn.VerticalAlignment = 'Top'; $btn.Margin = '10,0,0,0'
                [System.Windows.Controls.DockPanel]::SetDock($btn, 'Right')
                $btn.Add_Click({ param($s, $e) $script:Gui.Ui.NavTools.IsChecked = $true; Start-GuiTool -Id ([string]$s.Tag) })
                [void]$row.Children.Add($btn)
            }
            $sp = New-Object System.Windows.Controls.Border; $sp.Width = 26
            [System.Windows.Controls.DockPanel]::SetDock($sp, 'Left'); [void]$row.Children.Add($sp)
        }
        else { $sp = New-Object System.Windows.Controls.Border; $sp.Width = 26; [System.Windows.Controls.DockPanel]::SetDock($sp, 'Left'); [void]$row.Children.Add($sp) }
        [void]$row.Children.Add($body)
        [void]$ui.FixList.Children.Add($row)
    }
    $n = @($all | Where-Object { $_.Genre -ne 'Conseil' }).Count
    $ui.FixTitle.Text = (L 'Corrections proposées ({0})') -f $all.Count
    $ui.FixAll.IsEnabled = [bool](@($all | Where-Object Genre -eq 'Sur').Count)
    $ui.FixApply.IsEnabled = [bool]$script:Gui.FixBoxes.Count
    $ui.FixCard.Visibility = 'Visible'
}

function Start-GuiFixRun {
    $g = $script:Gui; $ui = $g.Ui
    if ($g.Proc -and -not $g.Proc.HasExited) { [System.Windows.MessageBox]::Show((L 'Une opération est déjà en cours.'), 'Atelys') | Out-Null; return }
    $ids = @($g.FixBoxes | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag })
    if (-not $ids.Count) { [System.Windows.MessageBox]::Show((L 'Cochez au moins une correction.'), 'Atelys') | Out-Null; return }
    $plan = Get-FixPlan -Ids $ids
    $lines = @($plan.Names | ForEach-Object { '• ' + (L $_) })
    $msg = ((L 'Appliquer {0} correction(s) ?') -f $ids.Count) + "`n`n" + ($lines -join "`n") + "`n`n" + (L 'Un nouveau rapport « Corrections » sera produit.')
    if ([System.Windows.MessageBox]::Show($msg, 'Atelys', 'YesNo', 'Question') -ne 'Yes') { return }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $g.Root 'Atelys.ps1')`"",
        '-Auto', '-SansMiseAJour', '-Corriger', ($ids -join ','), '-Technicien', "`"$($ui.Technician.Text)`"")
    if ($ui.Client.Text.Trim()) { $argList += @('-Client', "`"$($ui.Client.Text.Trim())`"") }
    if (-not $ui.AutoReboot.IsChecked) { $argList += '-SansRedemarrage' }
    $g.ProgressFile = Join-Path $env:TEMP ("atelys-{0}.jsonl" -f (Get-Date -Format 'yyyyMMddHHmmss'))
    New-Item -ItemType File -Force -Path $g.ProgressFile | Out-Null
    $argList += @('-FichierProgression', "`"$($g.ProgressFile)`"")
    $g.Offset = [int64]0; $g.Report = ''; $g.Done = $false; $g.RunKind = 'revision'; $g.CurrentStage = ''
    $ui.Log.Clear()
    $ui.FindPanel.Children.Clear()
    $ui.FindEmpty.Visibility = 'Visible'
    $ui.FixCard.Visibility = 'Collapsed'
    foreach ($t in 'TileUpdates', 'TileThreats') { $ui[$t].Text = '0' }
    $ui.TileFreed.Text = '0 o'; $ui.TileTemp.Text = '—'
    $stages = @()
    if ($plan.Tools.Count) { $stages += 'Corrections' }
    $stages += @($plan.Tasks | ForEach-Object { $_.StageName } | Select-Object -Unique)
    Set-GuiSteps -Stages $stages
    Set-GuiRing 0
    $who = if ($ui.Client.Text.Trim()) { " · $($ui.Client.Text.Trim())" } else { '' }
    $ui.RunTitle.Text = (L 'Corrections') + $who
    $ui.RunStatus.Text = L 'Démarrage…'
    $ui.Stop.Visibility = 'Visible'
    $ui.DonePanel.Visibility = 'Collapsed'
    $exe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $exe)) { $exe = (Get-Process -Id $PID).Path }
    $g.Proc = Start-Process -FilePath $exe -ArgumentList $argList -WindowStyle Hidden -PassThru
}

# ======================================================================== boîte à outils
function Build-GuiToolCards {
    $ui = $script:Gui.Ui
    $icons = @{ 'Consoles Windows' = 0xE756; 'Système' = 0xE7F8; 'Réseau' = 0xE701; 'Disques et données' = 0xEDA2; 'Réparations Windows' = 0xE90F
                'Comptes et licences' = 0xE77B; 'Sécurité' = 0xEA18; 'Chez le client' = 0xE80F; 'Atelier' = 0xE821 }
    $script:Gui.ToolCards = @()
    foreach ($cat in $script:ToolCategories) {
        $tools = @(Get-Tools -Category $cat)
        if (-not $tools.Count) { continue }
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $script:Gui.Win.FindResource('Card')
        $card.Margin = '0,0,0,12'
        $sp = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'; $head.Margin = '0,0,0,10'
        $g = if ($icons.ContainsKey($cat)) { [string][char]$icons[$cat] } else { [string][char]0xE90F }
        $ic = New-GuiText -Text $g -Color '#1D9E75' -Size 17 -Glyph
        $ic.Margin = '0,0,10,0'
        [void]$head.Children.Add($ic)
        [void]$head.Children.Add((New-GuiText -Text (L $cat) -Size 15 -Bold))
        [void]$head.Children.Add((New-GuiText -Text "  $($tools.Count)" -Color '#98A2B3' -Size 12))
        [void]$sp.Children.Add($head)
        $wrap = New-Object System.Windows.Controls.WrapPanel
        $chips = @()
        foreach ($t in $tools) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $script:Gui.Win.FindResource('Chip')
            $label = L $t.Name
            if ($t.Confirm) { $label += '  ⚠' }
            $b.Content = $label
            $b.Tag = $t.Id
            $b.ToolTip = L $t.Description
            $b.Add_Click({ param($src, $ea) Start-GuiTool -Id ([string]$src.Tag) })
            [void]$wrap.Children.Add($b)
            $chips += @{ Button = $b; Text = ("$($t.Name) $($t.Description) $(L $t.Name)").ToLower() }
        }
        [void]$sp.Children.Add($wrap)
        $card.Child = $sp
        [void]$ui.ToolPanel.Children.Add($card)
        $script:Gui.ToolCards += @{ Card = $card; Chips = $chips }
    }
}

function Update-GuiToolFilter {
    $q = $script:Gui.Ui.ToolSearch.Text.Trim().ToLower()
    foreach ($c in $script:Gui.ToolCards) {
        $visible = 0
        foreach ($chip in $c.Chips) {
            $show = (-not $q) -or $chip.Text.Contains($q)
            $chip.Button.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }
            if ($show) { $visible++ }
        }
        $c.Card.Visibility = if ($visible) { 'Visible' } else { 'Collapsed' }
    }
}

function Update-GuiDossiers {
    $ui = $script:Gui.Ui
    $script:Gui.Applying = $true
    $ui.DossierPick.Items.Clear()
    [void]$ui.DossierPick.Items.Add((L '— Aucun dossier —'))
    $script:Gui.DossierList = @()
    try { $script:Gui.DossierList = @(Get-OpenDossiers) } catch { }
    foreach ($d in $script:Gui.DossierList) { [void]$ui.DossierPick.Items.Add("$($d.Numero) · $($d.Client) · $($d.Materiel) · $(L $d.Statut)") }
    $ui.DossierPick.SelectedIndex = 0
    $script:Gui.Applying = $false
    # PC déjà rattaché à un dossier : on le choisit d'office
    $key = ''
    try { $key = Get-MachineKey } catch { }
    for ($i = 0; $i -lt $script:Gui.DossierList.Count; $i++) {
        $d = $script:Gui.DossierList[$i]
        if ($d.PSObject.Properties['Ordinateur'] -and $d.Ordinateur -eq $key) { $ui.DossierPick.SelectedIndex = $i + 1; break }
    }
}

function Set-GuiDossier {
    $ui = $script:Gui.Ui
    $i = $ui.DossierPick.SelectedIndex
    if ($i -le 0) { $script:Gui.DossierNum = ''; return }
    $d = $script:Gui.DossierList[$i - 1]
    $script:Gui.DossierNum = [string]$d.Numero
    $ui.Client.Text = [string]$d.Client
    if ($d.Email -and -not $ui.ClientEmail.Text.Trim()) { $ui.ClientEmail.Text = [string]$d.Email }
}

function Start-GuiTool {
    param([string]$Id, [hashtable]$Defaults = @{})
    $g = $script:Gui
    if ($g.Proc -and -not $g.Proc.HasExited) {
        [System.Windows.MessageBox]::Show('Une opération est déjà en cours : attendez sa fin ou arrêtez-la.', 'Atelys') | Out-Null
        return
    }
    $tool = Get-Tools -Id $Id | Select-Object -First 1
    if (-not $tool) { return }
    if ($tool.Confirm -and [System.Windows.MessageBox]::Show($tool.Confirm, $tool.Name, 'YesNo', 'Warning') -ne 'Yes') { return }
    $params = @{}
    if ($tool.Inputs.Count) { Add-Type -AssemblyName Microsoft.VisualBasic }
    foreach ($i in $tool.Inputs) {
        $q = [string]$i.Prompt
        if ($i.ContainsKey('Choices') -and $i.Choices) { $q += "`n`nChoix possibles : $($i.Choices -join ' / ')" }
        $def = if ($Defaults.ContainsKey($i.Name)) { [string]$Defaults[$i.Name] } elseif ($i.ContainsKey('Default')) { [string]$i.Default } else { '' }
        $params[$i.Name] = [Microsoft.VisualBasic.Interaction]::InputBox($q, $tool.Name, $def)
    }
    $g.RunKind = 'tool'
    if ($tool.Kind -eq 'Lancer') {
        try { & $tool.Action $params | Out-Null; Add-GuiLog "Ouvert : $($tool.Name)" }
        catch { Add-GuiLog "Erreur : $($_.Exception.Message)" }
        return
    }
    $g.ProgressFile = Join-Path $env:TEMP ("atelys-outil-{0}.jsonl" -f (Get-Date -Format 'yyyyMMddHHmmss'))
    New-Item -ItemType File -Force -Path $g.ProgressFile | Out-Null
    $g.Offset = [int64]0
    $g.Done = $false
    Add-GuiLog ''
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $g.Root 'Atelys.ps1')`"",
        '-Outil', $Id, '-Parametres', (ConvertTo-ToolArgument $params), '-FichierProgression', "`"$($g.ProgressFile)`"")
    $exe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $exe)) { $exe = (Get-Process -Id $PID).Path }
    $g.Proc = Start-Process -FilePath $exe -ArgumentList $argList -WindowStyle Hidden -PassThru
    $g.Ui.ToolStatus.Text = "En cours : $($tool.Name)…"
}

# ======================================================================== lecture de la progression
function Read-GuiProgress {
    $g = $script:Gui
    if (-not $g.ProgressFile -or -not (Test-Path $g.ProgressFile)) { return }
    $chunk = ''
    try {
        $fs = New-Object System.IO.FileStream($g.ProgressFile, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -gt $g.Offset) {
                [void]$fs.Seek($g.Offset, 'Begin')
                $buf = New-Object byte[] ($fs.Length - $g.Offset)
                $read = $fs.Read($buf, 0, $buf.Length)
                $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
                $last = $text.LastIndexOf("`n")
                if ($last -ge 0) {
                    $chunk = $text.Substring(0, $last + 1)
                    $g.Offset += [System.Text.Encoding]::UTF8.GetByteCount($chunk)
                }
            }
        }
        finally { $fs.Dispose() }
    }
    catch { return }

    $ui = $g.Ui
    foreach ($line in ($chunk -split "`r?`n")) {
        if (-not $line.Trim()) { continue }
        try { $ev = $line | ConvertFrom-Json } catch { continue }
        switch ($ev.t) {
            'log' {
                $p = @{ Step = '>> '; OK = 'OK '; Warn = '!! '; Error = 'ERR '; Sim = 'SIM ' }[$ev.level]
                Add-GuiLog ("[{0}] {1}{2}" -f $ev.time, $p, $ev.msg)
            }
            'task' {
                if ($ev.stage -ne $g.CurrentStage) {
                    if ($g.CurrentStage) {
                        $mins = [Math]::Max(1, [int][Math]::Round(((Get-Date) - $g.StageStart).TotalMinutes))
                        Set-GuiStepState -Stage $g.CurrentStage -State done -Right "$mins min"
                    }
                    $g.CurrentStage = [string]$ev.stage
                    $g.StageStart = Get-Date
                    Set-GuiStepState -Stage $g.CurrentStage -State current
                }
                $ui.RunStatus.Text = "$(L $ev.name) — " + ((L 'tâche {0} sur {1}') -f $ev.index, $ev.total)
                Set-GuiRing (100 * ($ev.index - 1) / [Math]::Max(1, $ev.total))
            }
            'stat' {
                $ui.TileFreed.Text = Format-Size ([double]$ev.freed)
                $ui.TileUpdates.Text = [string]$ev.updates
                $ui.TileThreats.Text = [string]$ev.threats
                $ui.TileThreats.Foreground = New-GuiBrush $(if ([int]$ev.threats -gt 0) { '#B42318' } else { '#1D2433' })
                if ($ev.temp) { $ui.TileTemp.Text = "$($ev.temp) °C" }
            }
            'finding' { Add-GuiFinding -Severity $ev.sev -Title $ev.title -Sub $ev.sub }
            'reboot' { $ui.RunStatus.Text = L 'Redémarrage du PC… Atelys reprendra seul après l''ouverture de session.' }
            'done' {
                $g.Done = $true
                $g.Report = $ev.report
                if ($g.CurrentStage) { Set-GuiStepState -Stage $g.CurrentStage -State done -Right 'terminé' }
                Set-GuiRing 100
                $ui.RunStatus.Text = if ($ev.reboot) { L 'Terminé — un redémarrage est nécessaire pour finir les mises à jour.' } else { L 'Terminé. Le rapport et le compte rendu client sont prêts.' }
                Reset-GuiControls
                $g.RunKind = ''
                if ($ev.report) { Show-GuiFixes -ReportDir (Split-Path ([string]$ev.report)) }
                $ui.NotifyClient.Visibility = if ($g.DossierNum -and -not $ui.DryRun.IsChecked) { 'Visible' } else { 'Collapsed' }
            }
            'tooldone' {
                $g.Done = $true
                $ui.ToolStatus.Text = 'Terminé.'
                $g.RunKind = ''
            }
        }
    }
    if ($g.Proc -and $g.Proc.HasExited -and -not $g.Done) {
        $g.Done = $true
        if ($g.RunKind -eq 'tool') { $ui.ToolStatus.Text = "L'outil s'est arrêté (code $($g.Proc.ExitCode))." }
        elseif ($g.RunKind -eq 'revision') {
            Reset-GuiControls
            $ui.RunStatus.Text = "Le moteur s'est arrêté (code $($g.Proc.ExitCode)). Voir le journal détaillé."
        }
        $g.RunKind = ''
    }
}
