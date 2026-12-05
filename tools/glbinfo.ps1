param([string[]]$Files)
if (-not $Files -or $Files.Count -eq 0) {
  $Files = @(Get-ChildItem "C:\Users\Asus\Downloads\*.glb" | ForEach-Object { $_.Name })
}
foreach ($f in $Files) {
  $p = Join-Path "C:\Users\Asus\Downloads" $f
  if (-not (Test-Path $p)) { Write-Output "### $f MISSING"; continue }
  $b = [System.IO.File]::ReadAllBytes($p)
  $magic = [BitConverter]::ToUInt32($b, 0)
  if ($magic -ne 0x46546C67) { Write-Output "### $f not GLB"; continue }
  $off = 12; $json = $null
  while ($off + 8 -le $b.Length) {
    $len = [BitConverter]::ToUInt32($b, $off)
    $type = [BitConverter]::ToUInt32($b, $off + 4)
    if ($type -eq 0x4E4F534A) { $json = [System.Text.Encoding]::UTF8.GetString($b, $off + 8, $len).TrimEnd([char]0); break }
    $off += 8 + $len
  }
  if (-not $json) { Write-Output "### $f no JSON chunk"; continue }
  $g = $json | ConvertFrom-Json
  Write-Output ""
  Write-Output ("### {0}  meshes={1} images={2} mats={3}" -f $f, @($g.meshes).Count, @($g.images).Count, @($g.materials).Count)
  $i = 0
  foreach ($n in $g.nodes) {
    $sc = ""; if ($n.scale) { $sc = " scale=[" + (($n.scale | ForEach-Object { [math]::Round($_, 3) }) -join ",") + "]" }
    $ch = ""; if ($n.children) { $ch = " children=[" + ($n.children -join ",") + "]" }
    $me = ""; if ($null -ne $n.mesh) { $me = " mesh=" + $n.mesh }
    Write-Output ("  node[$i] name='{0}'{1}{2}{3}" -f $n.name, $me, $sc, $ch)
    $i++
  }
  $mi = 0
  foreach ($m in $g.meshes) {
    foreach ($pr in $m.primitives) {
      $acc = $g.accessors[$pr.attributes.POSITION]
      $span = @()
      for ($k = 0; $k -lt 3; $k++) { $span += [math]::Round($acc.max[$k] - $acc.min[$k], 3) }
      Write-Output ("  mesh[$mi] name='{0}' span(x,y,z)=[{1}] mat={2}" -f $m.name, ($span -join ","), $pr.material)
    }
    $mi++
  }
  $ii = 0
  foreach ($im in $g.images) { Write-Output ("  image[$ii] name='{0}' uri='{1}'" -f $im.name, $im.uri); $ii++ }
  $ti = 0
  foreach ($t in $g.textures) { Write-Output ("  tex[$ti] source={0}" -f $t.source); $ti++ }
}
