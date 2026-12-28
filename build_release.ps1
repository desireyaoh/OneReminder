#Requires -Version 5.1
[CmdletBinding()]
param([switch]$NoOpen)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-ShikeRuntimeDirectory {
    # 使用本次 CMake 构建所选的 Visual Studio，避免依赖固定安装路径。
    $cache = Get-Content -LiteralPath 'build/windows/x64/CMakeCache.txt'
    $instance = $cache | Where-Object { $_ -match '^CMAKE_GENERATOR_INSTANCE:[^=]+=.+' } |
        Select-Object -First 1
    if (!$instance) { throw '无法从 CMake 缓存定位 Visual Studio。' }
    $redist = Join-Path ($instance -split '=', 2)[1] 'VC/Redist/MSVC'
    $versions = Get-ChildItem -LiteralPath $redist -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending
    foreach ($version in $versions) {
        $crt = Get-ChildItem -Path "$($version.FullName)/x64/Microsoft.VC*.CRT" -Directory |
            Select-Object -First 1
        if ($crt) { return $crt.FullName }
    }
    throw "找不到 x64 VC++ 运行库，请检查 $redist"
}

Push-Location -LiteralPath $PSScriptRoot
try {
    $manifest = Get-Content -LiteralPath 'pubspec.yaml' -Encoding UTF8 -Raw
    if ($manifest -notmatch '(?m)^version:[ \t]*([0-9]+\.[0-9]+\.[0-9]+(?:-[\w.-]+)?)(?:\+(\d+))?[ \t]*\r?$') {
        throw '无法读取 pubspec.yaml 中的版本号。'
    }
    $version = $Matches[1]
    $buildNumber = $Matches[2]
    if ($version -match '^1\.([0-9])\.([0-9])(?:-|$)') {
        $expected = 10 * [int]$Matches[1] + [int]$Matches[2]
        if ($buildNumber -ne "$expected") {
            throw "请将 pubspec.yaml 中的版本号改为 $version+$expected。"
        }
    }
    $readme = Get-Content -LiteralPath 'README.md' -Encoding UTF8 -Raw
    if ($readme -notmatch '(?ms)^## 使用\s+(.+?)(?=^## )') {
        throw 'README.md 缺少使用说明。'
    }
    $usage = $Matches[1].Trim() -replace '(?m)^### ', '' -replace '`', ''

    Write-Host "[1/3] 构建ONE提醒 $version Windows x64 Release"
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw '请在 Windows x64 环境中打包。' }
    & flutter.bat build windows --release
    if ($LASTEXITCODE -ne 0) { throw "Flutter 构建失败，退出码 $LASTEXITCODE" }

    Write-Host '[2/3] 收集程序、资源和 VC++ 运行库'
    $release = Join-Path $PSScriptRoot 'build/windows/x64/runner/Release'
    foreach ($file in 'shike.exe', 'shike_ui.exe', 'flutter_windows.dll', 'data/app.so',
        'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin') {
        if (!(Test-Path -LiteralPath (Join-Path $release $file) -PathType Leaf)) {
            throw "Release 缺少 $file"
        }
    }
    $crt = Get-ShikeRuntimeDirectory
    $dist = Join-Path $PSScriptRoot 'dist'
    [void][IO.Directory]::CreateDirectory($dist)
    $name = "ONE提醒-$version-windows-x64"
    if ((Test-Path -LiteralPath "$dist/$name") -or (Test-Path -LiteralPath "$dist/$name.zip")) {
        $name += '-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    }

    # 先在 build 下完成压缩，再发布到 dist，移动时不覆盖历史产物。
    $stage = Join-Path $PSScriptRoot "build/package-$([guid]::NewGuid().ToString('N'))"
    [void][IO.Directory]::CreateDirectory($stage)
    $package = Join-Path $stage $name
    Copy-Item -LiteralPath $release -Destination $package -Recurse
    foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
        Copy-Item -LiteralPath (Join-Path $crt $dll) -Destination $package -Force
    }
    "ONE提醒    $version  |  Windows x64`r`n`r`n$usage" |
        Set-Content -LiteralPath "$package/使用说明.txt" -Encoding UTF8

    Write-Host '[3/3] 生成 ZIP'
    [IO.Compression.ZipFile]::CreateFromDirectory($package, "$package.zip",
        [IO.Compression.CompressionLevel]::Optimal, $true, [Text.Encoding]::UTF8)
    [IO.Directory]::Move($package, "$dist/$name")
    [IO.File]::Move("$package.zip", "$dist/$name.zip")
    [IO.Directory]::Delete($stage)
    Write-Host "打包完成：$dist\$name.zip"
    if (!$NoOpen) { Start-Process -FilePath 'explorer.exe' -ArgumentList "/select,`"$dist\$name.zip`"" }
}
finally {
    Pop-Location
}
