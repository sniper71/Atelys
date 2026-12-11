# Atelys — langue de l'interface et des documents remis au client
#
# Le texte de référence est le français. Pour une autre langue (réglage « Langue » : "en"), chaque
# texte affiché passe par L : il est cherché dans lang\<code>.json. Les clés peuvent contenir {0}, {1}…
# pour les phrases avec des chiffres : « Usé à {0} % » traduit aussi « Usé à 72 % ».
# Un texte absent du dictionnaire reste en français : on peut compléter le fichier sans rien casser.

$script:LangCode = 'fr'
$script:LangExact = $null
$script:LangPatterns = $null
$script:LangLoaded = ''

function Get-LanguageCode {
    $code = 'fr'
    if ($script:Ctx -and $script:Ctx.Config -and $script:Ctx.Config.PSObject.Properties['Langue'] -and $script:Ctx.Config.Langue) {
        $code = ([string]$script:Ctx.Config.Langue).ToLower()
    }
    return $code
}

function Get-LanguageCulture {
    $map = @{ fr = 'fr-FR'; en = 'en-GB'; de = 'de-DE'; es = 'es-ES'; it = 'it-IT'; nl = 'nl-NL' }
    $code = Get-LanguageCode
    $name = if ($map.ContainsKey($code)) { $map[$code] } else { 'fr-FR' }
    return [Globalization.CultureInfo]::GetCultureInfo($name)
}

function Initialize-Language {
    $code = Get-LanguageCode
    $script:LangCode = $code
    $script:LangLoaded = $code
    $script:LangExact = @{}
    $script:LangPatterns = New-Object System.Collections.ArrayList
    if ($code -eq 'fr') { return }
    $file = Join-Path $script:Ctx.Root "lang\$code.json"
    if (-not (Test-Path $file)) { return }
    $json = Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $json.PSObject.Properties) {
        if ($p.Name -like '_*') { continue }
        $script:LangExact[$p.Name] = [string]$p.Value
        if ($p.Name -match '\{\d\}') {
            $rx = '^' + ([regex]::Escape($p.Name) -replace '\\\{(\d)\}', '(?<g$1>.+?)') + '$'
            [void]$script:LangPatterns.Add(@{ Rx = New-Object regex($rx, 'Compiled'); To = [string]$p.Value })
        }
    }
}

function L {
    <# Traduit un texte français dans la langue réglée (inchangé en français ou s'il n'est pas dans le dictionnaire). #>
    param([Parameter(Position = 0)] [AllowEmptyString()] [AllowNull()] [string]$Text)
    if (-not $Text) { return $Text }
    if ($script:LangLoaded -ne (Get-LanguageCode)) { Initialize-Language }
    if ($script:LangCode -eq 'fr' -or -not $script:LangExact.Count) { return $Text }
    if ($script:LangExact.ContainsKey($Text)) { return $script:LangExact[$Text] }
    $t = $Text.Trim()
    if ($t -ne $Text -and $script:LangExact.ContainsKey($t)) { return $Text.Replace($t, $script:LangExact[$t]) }
    foreach ($p in $script:LangPatterns) {
        $m = $p.Rx.Match($t)
        if (-not $m.Success) { continue }
        $out = $p.To
        for ($i = 0; $i -lt 10; $i++) {
            $g = $m.Groups["g$i"]
            if ($g.Success) { $out = $out.Replace("{$i}", (L $g.Value)) }
        }
        return $Text.Replace($t, $out)
    }
    return $Text
}

function Convert-XamlLanguage {
    <# Traduit les textes fixes d'un XAML (Text, Content, Header, Tag, ToolTip) avant son chargement. #>
    param([Parameter(Mandatory)] [string]$Xaml)
    if ((Get-LanguageCode) -eq 'fr') { return $Xaml }
    return [regex]::Replace($Xaml, '(?<a>\b(?:Text|Content|Header|Tag|ToolTip|Title)=")(?<v>[^"]*)"', {
        param($m)
        $raw = $m.Groups['v'].Value
        if ($raw -match '^&#x') { return $m.Value }
        $plain = $raw.Replace('&apos;', "'").Replace('&quot;', '"').Replace('&lt;', '<').Replace('&gt;', '>').Replace('&amp;', '&')
        $tr = L $plain
        if ($tr -eq $plain) { return $m.Value }
        $enc = $tr.Replace('&', '&amp;').Replace('"', '&quot;').Replace('<', '&lt;').Replace('>', '&gt;')
        return $m.Groups['a'].Value + $enc + '"'
    })
}
