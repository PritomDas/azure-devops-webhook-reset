<#
.SYNOPSIS
    Reactivates Azure DevOps Service Hooks that are stuck on probation.

.DESCRIPTION
    Azure DevOps automatically places Service Hook subscriptions into an 'onProbation' 
    or 'disabledBySystem' state after consecutive failures. This script queries the 
    Azure DevOps REST API to find any restricted webhooks across an organization 
    and automatically resets their status back to 'enabled'.

.NOTES
    Ensure your $env:AZDO_PAT is set before running.
    The PAT requires the "Service Hooks (Read & manage)" scope.
#>

# ==========================================
# CONFIGURATION
# ==========================================
$org = "your_organization_name"  # <-- UPDATE THIS to your Azure DevOps organization

# ==========================================
# SCRIPT EXECUTION
# ==========================================
$pat = $env:AZDO_PAT

if ([string]::IsNullOrWhiteSpace($pat)) {
    Write-Host "ERROR: The `$env:AZDO_PAT variable is empty in this session." -ForegroundColor Red
    Write-Host "Run: `$env:AZDO_PAT = 'your_pat_here' before executing." -ForegroundColor Yellow
    return
}

# Encode PAT for Basic Auth
$encodedPat = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$headers = @{ Authorization = "Basic $encodedPat" }

Write-Host "Querying Azure DevOps for service hooks in organization: $org..." -ForegroundColor Cyan

# Fetch all subscriptions
try {
    $subs = Invoke-RestMethod -Method Get `
        -Uri "https://dev.azure.com/$org/_apis/hooks/subscriptions?api-version=7.1" `
        -Headers $headers
} catch {
    Write-Host "ERROR: Failed to connect to Azure DevOps. Check your PAT validity and organization name." -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    return
}

$totalFound = if ($subs.value) { $subs.value.Count } else { 0 }
Write-Host "Total webhooks found by your PAT: $totalFound" -ForegroundColor Cyan

# Handle empty results (usually a PAT scope issue)
if ($totalFound -eq 0) {
    Write-Host "WARNING: 0 webhooks found." -ForegroundColor Yellow
    Write-Host "Fix: Ensure your PAT has 'Service Hooks (Read & manage)' checked, and is scoped to the entire organization." -ForegroundColor Yellow
    return
}

# Filter for broken hooks
$restricted = $subs.value | Where-Object { $_.status -eq "onProbation" -or $_.status -eq "disabledBySystem" }

if (-not $restricted) {
    Write-Host "Good news: No restricted or disabled service hooks found! Everything is healthy." -ForegroundColor Green
    return
}

# Re-enable broken hooks
Write-Host "`nFound $($restricted.Count) restricted hook(s). Fixing now..." -ForegroundColor Yellow

foreach ($sub in $restricted) {
    # Print the action description (e.g., "To host httpstat.us") so you know what is being fixed
    Write-Host " -> Fixing hook: $($sub.actionDescription) (ID: $($sub.id))" -ForegroundColor DarkYellow
    
    $sub.status = "enabled"
    $body = $sub | ConvertTo-Json -Depth 20
    
    try {
        Invoke-RestMethod -Method Put `
            -Uri "https://dev.azure.com/$org/_apis/hooks/subscriptions/$($sub.id)?api-version=7.1" `
            -Headers $headers `
            -ContentType "application/json" `
            -Body $body | Out-Null
            
        Write-Host "    [SUCCESS] Re-enabled!" -ForegroundColor Green
    } catch {
        Write-Host "    [FAILED] Could not update subscription." -ForegroundColor Red
        Write-Host "    $($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host "`nScript execution complete." -ForegroundColor Cyan