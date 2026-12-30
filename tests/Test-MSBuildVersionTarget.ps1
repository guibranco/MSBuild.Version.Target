$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = Split-Path -Parent $PSScriptRoot
$targetsPath = Join-Path $repoRoot 'build\MSBuild.Version.Target.targets'
if (-not (Test-Path $targetsPath)) {
    throw "Targets file not found at $targetsPath"
}

$msbuildCandidates = @(
    'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\MSBuild.exe',
    'C:\Windows\Microsoft.NET\Framework\v4.0.30319\MSBuild.exe'
)
$msbuildExe = $msbuildCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $msbuildExe) {
    $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        $msbuildExe = $cmd.Source
    }
}
if (-not $msbuildExe) {
    throw 'MSBuild.exe was not found on this machine.'
}

function Assert-Contains {
    param(
        [string] $Actual,
        [string] $Expected,
        [string] $Context
    )
    if (-not $Actual.Contains($Expected)) {
        throw "Assertion failed ($Context): expected '$Expected' inside '$Actual'"
    }
}

function Assert-Equal {
    param(
        [string] $Actual,
        [string] $Expected,
        [string] $Context
    )
    if ($Actual -ne $Expected) {
        throw "Assertion failed ($Context): expected '$Expected', got '$Actual'"
    }
}

function Initialize-ClassicProject {
    param(
        [string] $ProjectDir,
        [string] $ProjectVersionText
    )
    $null = New-Item -ItemType Directory -Path (Join-Path $ProjectDir 'Properties') -Force
    $assemblyInfo = @'
using System.Reflection;
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]
'@
    [System.IO.File]::WriteAllText((Join-Path $ProjectDir 'Properties\AssemblyInfo.cs'), $assemblyInfo)
    if ($ProjectVersionText) {
        [System.IO.File]::WriteAllText((Join-Path $ProjectDir 'Properties\Version.txt'), $ProjectVersionText)
    }

    $projXml = @"
<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="4.0" DefaultTargets="Build" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <Configuration Condition="'`$(Configuration)' == ''">Debug</Configuration>
  </PropertyGroup>
  <Import Project="$targetsPath" />
  <Target Name="BeforeBuild" />
  <Target Name="Build" DependsOnTargets="BeforeBuild" />
</Project>
"@
    $projPath = Join-Path $ProjectDir ("$(Split-Path -Leaf $ProjectDir).csproj")
    [System.IO.File]::WriteAllText($projPath, $projXml)
    return $projPath
}

function Initialize-SolutionFile {
    param(
        [string] $SolutionPath,
        [string] $ProjectAPath,
        [string] $ProjectBPath,
        [string] $ProjectAMixedConfig = 'Debug',
        [string] $ProjectBMixedConfig = 'Debug'
    )
    $slnDir = Split-Path -Parent $SolutionPath
    $relA = $ProjectAPath.Substring($slnDir.Length + 1)
    $relB = $ProjectBPath.Substring($slnDir.Length + 1)
    $nameA = [System.IO.Path]::GetFileNameWithoutExtension($ProjectAPath)
    $nameB = [System.IO.Path]::GetFileNameWithoutExtension($ProjectBPath)
    $slnContent = @"
Microsoft Visual Studio Solution File, Format Version 12.00
Project("{FAE04EC0-301F-11D3-BF4B-00C04F79EFBC}") = "$nameA", "$relA", "{11111111-1111-1111-1111-111111111111}"
EndProject
Project("{FAE04EC0-301F-11D3-BF4B-00C04F79EFBC}") = "$nameB", "$relB", "{22222222-2222-2222-2222-222222222222}"
EndProject
Global
	GlobalSection(SolutionConfigurationPlatforms) = preSolution
		Debug|Any CPU = Debug|Any CPU
		Release|Any CPU = Release|Any CPU
		Mixed|Any CPU = Mixed|Any CPU
	EndGlobalSection
	GlobalSection(ProjectConfigurationPlatforms) = postSolution
		{11111111-1111-1111-1111-111111111111}.Debug|Any CPU.ActiveCfg = Debug|AnyCPU
		{11111111-1111-1111-1111-111111111111}.Debug|Any CPU.Build.0 = Debug|AnyCPU
		{11111111-1111-1111-1111-111111111111}.Release|Any CPU.ActiveCfg = Release|AnyCPU
		{11111111-1111-1111-1111-111111111111}.Release|Any CPU.Build.0 = Release|AnyCPU
		{11111111-1111-1111-1111-111111111111}.Mixed|Any CPU.ActiveCfg = $ProjectAMixedConfig|AnyCPU
		{11111111-1111-1111-1111-111111111111}.Mixed|Any CPU.Build.0 = $ProjectAMixedConfig|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Debug|Any CPU.ActiveCfg = Debug|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Debug|Any CPU.Build.0 = Debug|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Release|Any CPU.ActiveCfg = Release|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Release|Any CPU.Build.0 = Release|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Mixed|Any CPU.ActiveCfg = $ProjectBMixedConfig|AnyCPU
		{22222222-2222-2222-2222-222222222222}.Mixed|Any CPU.Build.0 = $ProjectBMixedConfig|AnyCPU
	EndGlobalSection
EndGlobal
"@
    [System.IO.File]::WriteAllText($SolutionPath, $slnContent)
    return $SolutionPath
}

function Initialize-SdkProject {
    param(
        [string] $ProjectDir
    )
    $null = New-Item -ItemType Directory -Path $ProjectDir -Force
    $name = Split-Path -Leaf $ProjectDir
    [System.IO.File]::WriteAllText((Join-Path $ProjectDir 'Sample.cs'), "namespace $name { public class Sample { } }")
    $csproj = @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
  </PropertyGroup>
  <Import Project="$targetsPath" />
</Project>
"@
    $projPath = Join-Path $ProjectDir "$name.csproj"
    [System.IO.File]::WriteAllText($projPath, $csproj)
    return $projPath
}

$workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("msbuild-version-target-test-" + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $workRoot -Force

try {
    # Test 1: Parallel (/m:2) centralized solution-level 3-part SemVer under .NET Framework MSBuild (CodeTaskFactory)
    $sln1Dir = Join-Path $workRoot 'SolutionCentralized'
    $null = New-Item -ItemType Directory -Path $sln1Dir -Force
    [System.IO.File]::WriteAllText((Join-Path $sln1Dir 'Version.txt'), '2.4.0')
    $projA = Initialize-ClassicProject -ProjectDir (Join-Path $sln1Dir 'ProjectA') -ProjectVersionText '1.0.0.0'
    $projB = Initialize-ClassicProject -ProjectDir (Join-Path $sln1Dir 'ProjectB') -ProjectVersionText ''
    $sln1File = Initialize-SolutionFile -SolutionPath (Join-Path $sln1Dir 'Centralized.sln') -ProjectAPath $projA -ProjectBPath $projB

    $fxOut1 = (& $msbuildExe $sln1File /nologo /m:2 /v:detailed /p:Configuration=Debug) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed on SolutionCentralized Debug build #1:`n$fxOut1"
    }

    Assert-Contains -Actual $fxOut1 -Expected 'MSBuild.Version.Target task factory: CodeTaskFactory' -Context 'Framework MSBuild uses CodeTaskFactory'
    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'Version.txt')).Trim()) -Expected '2.4.1' -Context 'Solution Version.txt after parallel Debug build #1'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'ProjectA\Properties\AssemblyInfo.cs'))) -Expected '2.4.1.0' -Context 'ProjectA AssemblyInfo after parallel Debug build #1'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'ProjectB\Properties\AssemblyInfo.cs'))) -Expected '2.4.1.0' -Context 'ProjectB AssemblyInfo after parallel Debug build #1'
    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'ProjectA\Properties\Version.txt')).Trim()) -Expected '1.0.0.0' -Context 'ProjectA local Version.txt untouched when solution Version.txt exists'

    $fxOut2 = (& $msbuildExe $sln1File /nologo /m:2 /p:Configuration=Debug) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed on SolutionCentralized Debug build #2:`n$fxOut2"
    }

    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'Version.txt')).Trim()) -Expected '2.4.2' -Context 'Solution Version.txt after parallel Debug build #2'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'ProjectA\Properties\AssemblyInfo.cs'))) -Expected '2.4.2.0' -Context 'ProjectA AssemblyInfo after parallel Debug build #2'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'ProjectB\Properties\AssemblyInfo.cs'))) -Expected '2.4.2.0' -Context 'ProjectB AssemblyInfo after parallel Debug build #2'

    $fxRelOut = (& $msbuildExe $sln1File /nologo /m:2 /p:Configuration=Release) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed on SolutionCentralized Release build:`n$fxRelOut"
    }

    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1Dir 'Version.txt')).Trim()) -Expected '2.4.2' -Context 'Solution Version.txt unchanged after Release build'

    # Test 2: Mixed solution configuration (ProjectRelease=Release runs alongside ProjectDebug=Debug) receives one shared incremented version
    $slnMixedDir = Join-Path $workRoot 'SolutionMixed'
    $null = New-Item -ItemType Directory -Path $slnMixedDir -Force
    [System.IO.File]::WriteAllText((Join-Path $slnMixedDir 'Version.txt'), '3.1.0')
    $projMixedRel = Initialize-ClassicProject -ProjectDir (Join-Path $slnMixedDir 'ProjectRelease') -ProjectVersionText ''
    $projMixedDbg = Initialize-ClassicProject -ProjectDir (Join-Path $slnMixedDir 'ProjectDebug') -ProjectVersionText ''
    $slnMixedFile = Initialize-SolutionFile -SolutionPath (Join-Path $slnMixedDir 'Mixed.sln') -ProjectAPath $projMixedRel -ProjectBPath $projMixedDbg -ProjectAMixedConfig 'Release' -ProjectBMixedConfig 'Debug'

    $mixedOut = (& $msbuildExe $slnMixedFile /nologo /m:1 /p:Configuration=Mixed) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed on SolutionMixed build:`n$mixedOut"
    }

    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $slnMixedDir 'Version.txt')).Trim()) -Expected '3.1.1' -Context 'Mixed solution Version.txt incremented once'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $slnMixedDir 'ProjectRelease\Properties\AssemblyInfo.cs'))) -Expected '3.1.1.0' -Context 'Release project in mixed solution received shared version'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $slnMixedDir 'ProjectDebug\Properties\AssemblyInfo.cs'))) -Expected '3.1.1.0' -Context 'Debug project in mixed solution received shared version'

    # Test 3: Backwards compatibility — per-project Properties/Version.txt when no solution-level Version.txt exists
    $slnPerProjDir = Join-Path $workRoot 'SolutionPerProject'
    $null = New-Item -ItemType Directory -Path $slnPerProjDir -Force
    $projC = Initialize-ClassicProject -ProjectDir (Join-Path $slnPerProjDir 'ProjectC') -ProjectVersionText '1.0.0.0'
    $projD = Initialize-ClassicProject -ProjectDir (Join-Path $slnPerProjDir 'ProjectD') -ProjectVersionText '3.5.0.0'
    $slnPerProjFile = Initialize-SolutionFile -SolutionPath (Join-Path $slnPerProjDir 'PerProject.sln') -ProjectAPath $projC -ProjectBPath $projD

    $perProjOut = (& $msbuildExe $slnPerProjFile /nologo /m:2 /p:Configuration=Debug) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "MSBuild failed on SolutionPerProject Debug build:`n$perProjOut"
    }

    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $slnPerProjDir 'ProjectC\Properties\Version.txt')).Trim()) -Expected '1.0.1.0' -Context 'ProjectC Version.txt incremented independently'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $slnPerProjDir 'ProjectC\Properties\AssemblyInfo.cs'))) -Expected '1.0.1.0' -Context 'ProjectC AssemblyInfo incremented'
    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $slnPerProjDir 'ProjectD\Properties\Version.txt')).Trim()) -Expected '3.5.1.0' -Context 'ProjectD Version.txt incremented independently'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $slnPerProjDir 'ProjectD\Properties\AssemblyInfo.cs'))) -Expected '3.5.1.0' -Context 'ProjectD AssemblyInfo incremented'

    # Test 4: Full end-to-end parallel SDK-style multi-project build under dotnet build (RoslynCodeTaskFactory + generated assembly metadata)
    $dotnetCmd = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if (-not $dotnetCmd) {
        throw 'dotnet.exe was not found on this machine; cannot verify RoslynCodeTaskFactory end-to-end.'
    }

    $slnSdkDir = Join-Path $workRoot 'SolutionSdkRoslyn'
    $null = New-Item -ItemType Directory -Path $slnSdkDir -Force
    [System.IO.File]::WriteAllText((Join-Path $slnSdkDir 'Version.txt'), '5.0.0')
    $sdkA = Initialize-SdkProject -ProjectDir (Join-Path $slnSdkDir 'SdkProjA')
    $sdkB = Initialize-SdkProject -ProjectDir (Join-Path $slnSdkDir 'SdkProjB')
    $slnSdkFile = Initialize-SolutionFile -SolutionPath (Join-Path $slnSdkDir 'SdkSolution.sln') -ProjectAPath $sdkA -ProjectBPath $sdkB

    $sdkOut1 = (& $dotnetCmd.Source build $slnSdkFile /nologo /m:2 /nr:false /v:detailed /p:Configuration=Debug) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet build failed on SolutionSdkRoslyn Debug build #1:`n$sdkOut1"
    }

    Assert-Contains -Actual $sdkOut1 -Expected 'MSBuild.Version.Target task factory: RoslynCodeTaskFactory' -Context 'dotnet build uses RoslynCodeTaskFactory'
    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $slnSdkDir 'Version.txt')).Trim()) -Expected '5.0.1' -Context 'SDK solution Version.txt after parallel Debug build #1'

    $dllADbg = Join-Path $slnSdkDir 'SdkProjA\bin\Debug\net8.0\SdkProjA.dll'
    $dllBDbg = Join-Path $slnSdkDir 'SdkProjB\bin\Debug\net8.0\SdkProjB.dll'
    Assert-Equal -Actual ([System.Diagnostics.FileVersionInfo]::GetVersionInfo($dllADbg).FileVersion) -Expected '5.0.1.0' -Context 'SdkProjA.dll FileVersion after Debug build #1'
    Assert-Equal -Actual ([System.Diagnostics.FileVersionInfo]::GetVersionInfo($dllBDbg).FileVersion) -Expected '5.0.1.0' -Context 'SdkProjB.dll FileVersion after Debug build #1'
    Assert-Equal -Actual ([System.Reflection.AssemblyName]::GetAssemblyName($dllADbg).Version.ToString()) -Expected '5.0.1.0' -Context 'SdkProjA.dll AssemblyVersion after Debug build #1'
    Assert-Equal -Actual ([System.Reflection.AssemblyName]::GetAssemblyName($dllBDbg).Version.ToString()) -Expected '5.0.1.0' -Context 'SdkProjB.dll AssemblyVersion after Debug build #1'

    $sdkRelOut = (& $dotnetCmd.Source build $slnSdkFile /nologo /m:2 /nr:false /p:Configuration=Release) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet build failed on SolutionSdkRoslyn Release build:`n$sdkRelOut"
    }

    Assert-Equal -Actual ([System.IO.File]::ReadAllText((Join-Path $slnSdkDir 'Version.txt')).Trim()) -Expected '5.0.1' -Context 'SDK solution Version.txt unchanged on Release build'
    $dllARel = Join-Path $slnSdkDir 'SdkProjA\bin\Release\net8.0\SdkProjA.dll'
    $dllBRel = Join-Path $slnSdkDir 'SdkProjB\bin\Release\net8.0\SdkProjB.dll'
    Assert-Equal -Actual ([System.Diagnostics.FileVersionInfo]::GetVersionInfo($dllARel).FileVersion) -Expected '5.0.1.0' -Context 'SdkProjA.dll Release FileVersion matches centralized Version.txt'
    Assert-Equal -Actual ([System.Diagnostics.FileVersionInfo]::GetVersionInfo($dllBRel).FileVersion) -Expected '5.0.1.0' -Context 'SdkProjB.dll Release FileVersion matches centralized Version.txt'

    Write-Output 'ALL MSBuild.Version.Target TESTS PASSED!'
}
finally {
    if (Test-Path $workRoot) {
        Remove-Item -Path $workRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
