# Regenerate only when a new Material Symbol is referenced in app/lib.
# Source: dart pub cache add material_symbols_icons --version 4.2960.0
param([string]$Source)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
if (!$Source){
  $cache=if ($env:PUB_CACHE){$env:PUB_CACHE}else{"$env:LOCALAPPDATA/Pub/Cache"}
  $Source=(Get-ChildItem "$cache/hosted/*/material_symbols_icons-4.2960.0" -Directory | Select-Object -First 1).FullName
}
$font=Join-Path $Source 'lib/fonts/MaterialSymbolsRounded.ttf'
if ((Get-FileHash $font).Hash -ne '0FF80FEDB8AFA8EBA26C58426A569F03DA4DA3597B9CB8806408A568A98DD031'){throw 'Unexpected Material Symbols build'}
$symbols=Get-Content "$Source/lib/symbols.dart" -Raw
$dart=Get-ChildItem "$root/app/lib" -Recurse -Filter '*.dart'
$code=@("// Generated with tools/icons.ps1 from material_symbols_icons 4.2960.0 (Apache-2.0).","// ignore_for_file: constant_identifier_names","import 'package:flutter/widgets.dart';")
foreach ($style in @(
  @{Class='Symbols'; Family='MaterialSymbolsRounded'; Fill=0}
  @{Class='FilledSymbols'; Family='MaterialSymbolsFilled'; Fill=1}
)) {
  $pattern='\b'+$style.Class+'\.(\w+_rounded)\b'
  $names=$dart | Select-String -CaseSensitive -Pattern $pattern -AllMatches | ForEach-Object {$_.Matches} | ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique
  $code+=@("", "abstract final class $($style.Class) {")
  $points=foreach($name in $names){
    if($symbols -notmatch "IconData $name\s*=\s*IconData\((0x[0-9a-f]+),"){throw "Unknown icon $name"}
    $code+="  static const $name = IconData($($Matches[1]), fontFamily: '$($style.Family)');"
    $Matches[1]
  }
  $output="$root/app/assets/fonts/$($style.Family).ttf"
  & uv run --no-project --with fonttools==4.60.1 python "$PSScriptRoot/subset_icons.py" $font $output $style.Fill @points
  if($LASTEXITCODE){throw 'Icon subset failed'}
  $code+='}'
  Write-Output "$($points.Count) $($style.Family) icons"
}
[IO.File]::WriteAllText("$root/app/lib/design/symbols.dart",($code -join "`n")+"`n")
