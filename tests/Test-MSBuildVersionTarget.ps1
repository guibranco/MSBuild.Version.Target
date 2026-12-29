$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.IO.Compression.FileSystem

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
    if ($cmd) { $msbuildExe = $cmd.Source }
}
if (-not $msbuildExe) {
    throw 'MSBuild.exe was not found on this machine.'
}

$workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("msbuild-version-target-test-" + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $workRoot -Force

try {
    $tasksDir = Join-Path $workRoot 'MSBuildTasks'
    $cachedPkg = Join-Path $HOME '.nuget\packages\msbuildtasks\1.5.0.235'
    if (Test-Path $cachedPkg) {
        Copy-Item -Path $cachedPkg -Destination $tasksDir -Recurse -Force
    }
    else {
        $nupkgZip = Join-Path $workRoot 'MSBuildTasks.1.5.0.235.zip'
        Invoke-WebRequest -Uri 'https://www.nuget.org/api/v2/package/MSBuildTasks/1.5.0.235' -OutFile $nupkgZip
        [System.IO.Compression.ZipFile]::ExtractToDirectory($nupkgZip, $tasksDir)
    }

    $communityTargets = Get-ChildItem -Path $tasksDir -Recurse -Filter 'MSBuild.Community.Tasks.Targets' | Select-Object -First 1
    $communityDll = Get-ChildItem -Path $tasksDir -Recurse -Filter 'MSBuild.Community.Tasks.dll' | Select-Object -First 1
    if (-not $communityTargets -or -not $communityDll) {
        throw 'Failed to locate MSBuild.Community.Tasks in package.'
    }
    $communityToolsDir = $communityDll.DirectoryName

    function Initialize-TestProject {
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
    <MSBuildCommunityTasksPath>$communityToolsDir</MSBuildCommunityTasksPath>
  </PropertyGroup>
  <Import Project="$($communityTargets.FullName)" />
  <Import Project="$targetsPath" />
  <Target Name="BeforeBuild" />
  <Target Name="Build" DependsOnTargets="BeforeBuild" />
</Project>
"@
        $projPath = Join-Path $ProjectDir ("$(Split-Path -Leaf $ProjectDir).csproj")
        [System.IO.File]::WriteAllText($projPath, $projXml)
        return $projPath
    }

    function Initialize-SolutionBuildProject {
        param(
            [string]   $SolutionDir,
            [string[]] $ProjectPaths
        )
        $items = ($ProjectPaths | ForEach-Object { "    <ProjectToBuild Include=`"$_`" />" }) -join "`r`n"
        $buildProj = @"
<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="4.0" DefaultTargets="BuildAll" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <ItemGroup>
$items
  </ItemGroup>
  <Target Name="BuildAll">
    <MSBuild Projects="@(ProjectToBuild)" Properties="SolutionDir=$SolutionDir\;Configuration=`$(Configuration)" />
  </Target>
</Project>
"@
        $slnProjPath = Join-Path $SolutionDir 'SolutionBuild.proj'
        [System.IO.File]::WriteAllText($slnProjPath, $buildProj)
        return $slnProjPath
    }

    function Assert-Contains {
        param([string] $Actual, [string] $Expected, [string] $Context)
        if (-not $Actual.Contains($Expected)) {
            throw "Assertion failed ($Context): expected '$Expected' inside '$Actual'"
        }
    }

    # Test 1: Centralized solution-level 3-part SemVer Version.txt increments once per build across multiple projects and prioritizes over project-level Version.txt
    $sln1 = Join-Path $workRoot 'SolutionCentralized'
    $null = New-Item -ItemType Directory -Path $sln1 -Force
    [System.IO.File]::WriteAllText((Join-Path $sln1 'Version.txt'), '2.4.0')
    $projA = Initialize-TestProject -ProjectDir (Join-Path $sln1 'ProjectA') -ProjectVersionText '1.0.0.0'
    $projB = Initialize-TestProject -ProjectDir (Join-Path $sln1 'ProjectB') -ProjectVersionText ''
    $slnProj1 = Initialize-SolutionBuildProject -SolutionDir $sln1 -ProjectPaths @($projA, $projB)

    $msbuildOut = & $msbuildExe $slnProj1 /nologo /p:Configuration=Debug
    if ($LASTEXITCODE -ne 0) { throw ("MSBuild failed on SolutionCentralized Debug build #1:`n" + ($msbuildOut -join "`n")) }

    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'Version.txt')).Trim()) -Expected '2.4.1' -Context 'Solution Version.txt after Debug build #1'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'ProjectA\Properties\AssemblyInfo.cs'))) -Expected '2.4.1.0' -Context 'ProjectA AssemblyInfo after Debug build #1'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'ProjectB\Properties\AssemblyInfo.cs'))) -Expected '2.4.1.0' -Context 'ProjectB AssemblyInfo after Debug build #1'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'ProjectA\Properties\Version.txt')).Trim()) -Expected '1.0.0.0' -Context 'ProjectA local Version.txt untouched when solution Version.txt exists'

    # Second Debug build increments to 2.4.2 across both projects
    & $msbuildExe $slnProj1 /nologo /p:Configuration=Debug | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'MSBuild failed on SolutionCentralized Debug build #2' }

    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'Version.txt')).Trim()) -Expected '2.4.2' -Context 'Solution Version.txt after Debug build #2'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'ProjectA\Properties\AssemblyInfo.cs'))) -Expected '2.4.2.0' -Context 'ProjectA AssemblyInfo after Debug build #2'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'ProjectB\Properties\AssemblyInfo.cs'))) -Expected '2.4.2.0' -Context 'ProjectB AssemblyInfo after Debug build #2'

    # Release build does not increment
    & $msbuildExe $slnProj1 /nologo /p:Configuration=Release | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'MSBuild failed on SolutionCentralized Release build' }

    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln1 'Version.txt')).Trim()) -Expected '2.4.2' -Context 'Solution Version.txt unchanged after Release build'

    # Test 2: Backwards compatibility — per-project Properties/Version.txt when no solution-level Version.txt exists
    $sln2 = Join-Path $workRoot 'SolutionPerProject'
    $null = New-Item -ItemType Directory -Path $sln2 -Force
    $projC = Initialize-TestProject -ProjectDir (Join-Path $sln2 'ProjectC') -ProjectVersionText '1.0.0.0'
    $projD = Initialize-TestProject -ProjectDir (Join-Path $sln2 'ProjectD') -ProjectVersionText '3.5.0.0'
    $slnProj2 = Initialize-SolutionBuildProject -SolutionDir $sln2 -ProjectPaths @($projC, $projD)

    & $msbuildExe $slnProj2 /nologo /p:Configuration=Debug | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'MSBuild failed on SolutionPerProject Debug build' }

    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln2 'ProjectC\Properties\Version.txt')).Trim()) -Expected '1.0.1.0' -Context 'ProjectC Version.txt incremented independently'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln2 'ProjectC\Properties\AssemblyInfo.cs'))) -Expected '1.0.1.0' -Context 'ProjectC AssemblyInfo incremented'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln2 'ProjectD\Properties\Version.txt')).Trim()) -Expected '3.5.1.0' -Context 'ProjectD Version.txt incremented independently'
    Assert-Contains -Actual ([System.IO.File]::ReadAllText((Join-Path $sln2 'ProjectD\Properties\AssemblyInfo.cs'))) -Expected '3.5.1.0' -Context 'ProjectD AssemblyInfo incremented'

    # Release build on fresh 3-part SemVer Version.txt does not mutate Version.txt on disk
    $slnRelease3Part = Join-Path $workRoot 'SolutionRelease3Part'
    $null = New-Item -ItemType Directory -Path $slnRelease3Part -Force
    [System.IO.File]::WriteAllText((Join-Path $slnRelease3Part 'Version.txt'), '1.2.3')
    $projRel = Initialize-TestProject -ProjectDir (Join-Path $slnRelease3Part 'ProjectRel') -ProjectVersionText ''
    $slnProjRel = Initialize-SolutionBuildProject -SolutionDir $slnRelease3Part -ProjectPaths @($projRel)
    $relOut = & $msbuildExe $slnProjRel /nologo /p:Configuration=Release
    if ($LASTEXITCODE -ne 0) { throw ("MSBuild failed on fresh 3-part Release build:`n" + ($relOut -join "`n")) }
    if ([System.IO.File]::ReadAllText((Join-Path $slnRelease3Part 'Version.txt')).Trim() -ne '1.2.3') {
        throw 'Fresh 3-part Version.txt was unexpectedly modified during Release build'
    }

    # Test 3: Verify RoslynCodeTaskFactory compilation and execution under modern dotnet msbuild when available
    $dotnetCmd = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if ($dotnetCmd) {
        $roslynDir = Join-Path $workRoot 'RoslynTaskCheck'
        $null = New-Item -ItemType Directory -Path $roslynDir -Force
        $roslynVersionFile = Join-Path $roslynDir 'Version.txt'
        [System.IO.File]::WriteAllText($roslynVersionFile, '1.0.0')
        $roslynProj = Join-Path $roslynDir 'RoslynCheck.proj'
        $roslynXml = @"
<Project DefaultTargets="VerifyTask" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <SolutionDir>$roslynDir\</SolutionDir>
  </PropertyGroup>
  <Import Project="$targetsPath" />
  <Target Name="VerifyTask">
    <ResolveVersionIncrementState VersionFile="`$(VersionFile)" IsSolutionVersionFile="`$(_IsSolutionVersionFile)" IsRelease="false">
      <Output TaskParameter="ShouldIncrement" PropertyName="FirstIncrement" />
    </ResolveVersionIncrementState>
    <ResolveVersionIncrementState VersionFile="`$(VersionFile)" IsSolutionVersionFile="`$(_IsSolutionVersionFile)" IsRelease="false">
      <Output TaskParameter="ShouldIncrement" PropertyName="SecondIncrement" />
    </ResolveVersionIncrementState>
    <Error Condition="'`$(FirstIncrement)' != 'True' or '`$(SecondIncrement)' != 'False'" Text="Unexpected Roslyn task state: First=`$(FirstIncrement) Second=`$(SecondIncrement)" />
  </Target>
</Project>
"@
        [System.IO.File]::WriteAllText($roslynProj, $roslynXml)
        $roslynOut = & $dotnetCmd.Source msbuild $roslynProj /nologo
        if ($LASTEXITCODE -ne 0) { throw ("dotnet msbuild RoslynCodeTaskFactory verification failed:`n" + ($roslynOut -join "`n")) }
        Assert-Contains -Actual ([System.IO.File]::ReadAllText($roslynVersionFile).Trim()) -Expected '1.0.0.0' -Context 'Roslyn 3-part SemVer normalization'
    }

    Write-Output 'ALL MSBuild.Version.Target TESTS PASSED!'
}
finally {
    if (Test-Path $workRoot) {
        Remove-Item -Path $workRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
