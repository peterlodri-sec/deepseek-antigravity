# deepseek.ps1
# Direct DeepSeek API caller for Google Antigravity
# Usage: ds -file research.txt -prompt "Summarize this"
#        ds -text "your question here"
# 
# Setup: Add to your $PROFILE:
#   function ds { & "C:\Users\YOUR_USERNAME\.gemini\antigravity\deepseek.ps1" @args }

param(
    [string]$file = "",
    [string]$text = "",
    [string]$prompt = "Analyze this content:",
    [string]$model = "deepseek-chat"
)

# ---- CONFIG ----
$key = "YOUR_DEEPSEEK_API_KEY"
# ----------------

# Validate key
if ($key -eq "YOUR_DEEPSEEK_API_KEY") {
    Write-Host "ERROR: Please set your DeepSeek API key in deepseek.ps1" -ForegroundColor Red
    exit 1
}

# Accept either a file or raw text
if ($file) {
    if (-not (Test-Path $file)) {
        Write-Host "ERROR: File not found: $file" -ForegroundColor Red
        exit 1
    }
    $content = Get-Content $file -Raw
} elseif ($text) {
    $content = $text
} else {
    Write-Host ""
    Write-Host "DeepSeek Direct CLI" -ForegroundColor Cyan
    Write-Host "-------------------" -ForegroundColor Cyan
    Write-Host "Usage:"
    Write-Host "  ds -text `"your question`""
    Write-Host "  ds -file research.txt -prompt `"Summarize this`""
    Write-Host "  ds -file audio.txt -prompt `"Summarize this transcript`""
    Write-Host "  ds -file notes.txt -model deepseek-reasoner"
    Write-Host ""
    exit
}

Write-Host ""
Write-Host "Sending to DeepSeek..." -ForegroundColor Cyan

$body = @{
    model    = $model
    messages = @(
        @{
            role    = "user"
            content = "$prompt`n`n$content"
        }
    )
} | ConvertTo-Json -Depth 5

try {
    $response = Invoke-RestMethod `
        -Uri "https://api.deepseek.com/v1/chat/completions" `
        -Method POST `
        -Headers @{
            "Authorization" = "Bearer $key"
            "Content-Type"  = "application/json"
        } `
        -Body $body

    Write-Host ""
    Write-Host "DeepSeek:" -ForegroundColor Yellow
    Write-Host $response.choices[0].message.content -ForegroundColor Green
    Write-Host ""

    # Show token usage
    $usage = $response.usage
    Write-Host "Tokens used — Prompt: $($usage.prompt_tokens) | Completion: $($usage.completion_tokens) | Total: $($usage.total_tokens)" -ForegroundColor DarkGray
    Write-Host ""

} catch {
    Write-Host "ERROR calling DeepSeek API:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
}
