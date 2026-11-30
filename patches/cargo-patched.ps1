[Console]::OutputEncoding = [Text.Encoding]::UTF8
Set-Location -ErrorAction Stop (Split-Path -Parent $PSScriptRoot)

# Crates we carry a build-time patch for; each has a matching patches/<name>-<version>-*.patch.
$crates = 'litehtml-sys', 'iced_widget'

$metadata = cargo metadata --locked --format-version 1 --filter-platform x86_64-pc-windows-msvc
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$packages = ($metadata | ConvertFrom-Json).packages

$config = @()
foreach ($name in $crates) {
    $package = $packages | Where-Object { $_.name -eq $name }
    if (-not $package) { throw "No package $name in the dependency graph" }

    $patch = Get-ChildItem -ErrorAction SilentlyContinue (Join-Path $PSScriptRoot "$name-$($package.version)-*.patch") | Select-Object -First 1
    if (-not $patch) { throw "No patch for $name $($package.version)" }

    $patched = "target/patched/$name"
    if (Test-Path $patched) { Remove-Item -ErrorAction Stop -Recurse -Force $patched }
    New-Item -ErrorAction Stop -ItemType Directory -Force (Split-Path $patched) | Out-Null
    Copy-Item -ErrorAction Stop -Recurse (Split-Path -Parent $package.manifest_path) $patched

    git apply "--directory=$patched" $patch.FullName
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $path = (Resolve-Path -ErrorAction Stop $patched).Path -replace '\\', '/'
    $config += '--config', "patch.crates-io.$name.path='$path'"
}

$lock = [IO.File]::ReadAllBytes("$PWD/Cargo.lock")
try {
    cargo @config @args
} finally {
    [IO.File]::WriteAllBytes("$PWD/Cargo.lock", $lock)
}
exit $LASTEXITCODE
