#!/usr/bin/env pwsh
# One-command start on Windows.
#   .\run.ps1            -> http://127.0.0.1:8000
#   .\run.ps1 -Port 9000
param(
    [int]$Port = 8000,
    [switch]$Reload
)

$ErrorActionPreference = "Stop"
Push-Location $PSScriptRoot

try {
    $venv = Join-Path $PSScriptRoot ".venv"
    $python = Join-Path $venv "Scripts\python.exe"

    if (-not (Test-Path $python)) {
        $launcher = Get-Command python -ErrorAction SilentlyContinue
        if (-not $launcher) { $launcher = Get-Command py -ErrorAction SilentlyContinue }
        if (-not $launcher) {
            throw "Python 3.10+ is required. Install it from https://www.python.org/downloads/"
        }
        Write-Host "Creating virtual environment..." -ForegroundColor Cyan
        & $launcher.Source -m venv $venv
    }

    Write-Host "Installing dependencies..." -ForegroundColor Cyan
    & $python -m pip install --upgrade pip --quiet
    & $python -m pip install -r (Join-Path $PSScriptRoot "requirements.txt") --quiet

    if (-not (Test-Path (Join-Path $PSScriptRoot ".env"))) {
        Copy-Item (Join-Path $PSScriptRoot ".env.example") (Join-Path $PSScriptRoot ".env")
        Write-Host "Created .env from .env.example" -ForegroundColor Yellow
    }

    $uvicornArgs = @("-m", "uvicorn", "backend.main:app", "--host", "127.0.0.1", "--port", "$Port")
    if ($Reload) { $uvicornArgs += "--reload" }

    Write-Host ""
    Write-Host "  AI API Testing Assistant  ->  http://127.0.0.1:$Port" -ForegroundColor Green
    Write-Host "  API docs                  ->  http://127.0.0.1:$Port/docs" -ForegroundColor DarkGray
    Write-Host ""
    & $python @uvicornArgs
}
finally {
    Pop-Location
}
