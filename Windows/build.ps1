param(
    [ValidateSet("win-x64", "win-arm64")]
    [string]$Runtime = "win-x64",
    [switch]$SkipInstaller
)
$ErrorActionPreference = "Stop"
$project = Join-Path $PSScriptRoot "Click.Windows.csproj"
[xml]$definition = Get-Content $project
$version = $definition.Project.PropertyGroup.Version
$publish = Join-Path $PSScriptRoot "artifacts\$Runtime\publish"
$installer = Join-Path $PSScriptRoot "artifacts\installer"
$env:DOTNET_CLI_TELEMETRY_OPTOUT = "1"
$env:DOTNET_GENERATE_ASPNET_CERTIFICATE = "false"

dotnet publish $project -c Release -r $Runtime --self-contained true -p:PublishSingleFile=true -o $publish
if ($LASTEXITCODE -ne 0) { throw "Windows publish failed." }

if ($Runtime -eq "win-x64" -and [System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Windows)) {
    $marker = Join-Path $publish "model-checks-passed.txt"
    Remove-Item $marker -ErrorAction SilentlyContinue
    $checks = Start-Process -FilePath (Join-Path $publish "Click.exe") -ArgumentList "--self-test" -PassThru -Wait
    if ($checks.ExitCode -ne 0 -or -not (Test-Path $marker)) {
        $failure = Join-Path $publish "model-checks-failed.txt"
        if (Test-Path $failure) { Get-Content $failure | Write-Output }
        throw "Model checks failed (exit $($checks.ExitCode), marker $(Test-Path $marker))."
    }
}
if (-not $SkipInstaller) {
    $compiler = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    $compilerPath = if ($compiler) { $compiler.Source } else { Join-Path ([Environment]::GetFolderPath("ProgramFilesX86")) "Inno Setup 6\ISCC.exe" }
    if (-not (Test-Path $compilerPath)) { throw "Install Inno Setup 6 from https://jrsoftware.org/isinfo.php or use -SkipInstaller." }
    New-Item -ItemType Directory -Force $installer | Out-Null
    $architecture = if ($Runtime -eq "win-arm64") { "arm64" } else { "x64compatible" }
    & $compilerPath "/DMyAppVersion=$version" "/DTargetRuntime=$Runtime" "/DTargetArchitecture=$architecture" "/DPublishDir=$publish" "/DInstallerDir=$installer" (Join-Path $PSScriptRoot "installer.iss")
    if ($LASTEXITCODE -ne 0) { throw "Installer build failed." }
}
Write-Output "Published Click $version for $Runtime in $publish"
