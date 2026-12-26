<#
.SYNOPSIS
  Creates the lab groups and test users in an Okta org. Safe to re-run.
.EXAMPLE
  .\New-LabUsers.ps1 -OrgUrl "https://integrator-1234567.okta.com"
#>
param(
    [Parameter(Mandatory)][string]$OrgUrl
)

$ErrorActionPreference = 'Stop'
$OrgUrl = $OrgUrl.TrimEnd('/') -replace '-admin\.okta', '.okta'

function Read-Secret([string]$Prompt) {
    $secure = Read-Host $Prompt -AsSecureString
    [System.Net.NetworkCredential]::new('', $secure).Password
}

# Prompted at run time so no secret is ever saved in the file
$headers = @{
    Authorization = "SSWS $(Read-Secret 'Okta API token')"
    Accept        = 'application/json'
}

function Invoke-Okta($Method, $Path, $Body) {
    $request = @{ Method = $Method; Uri = "$OrgUrl/api/v1$Path"; Headers = $headers }
    if ($Body) {
        $request.Body        = $Body | ConvertTo-Json -Depth 5
        $request.ContentType = 'application/json'
    }
    Invoke-RestMethod @request
}

# Groups: reuse if present, otherwise create
$groupIds = @{}
foreach ($name in 'MFA-Pilot', 'All-Staff') {
    $found = Invoke-Okta GET "/groups?q=$name"
    $group = $found | Where-Object { $_.profile.name -eq $name }
    if (-not $group) {
        $group = Invoke-Okta POST '/groups' @{ profile = @{ name = $name } }
        Write-Host "Created group $name"
    }
    $groupIds[$name] = $group.id
}

$users = @(
    @{ First = 'Paula';     Last = 'Pilot';  Groups = 'MFA-Pilot', 'All-Staff' }
    @{ First = 'Sam';       Last = 'Staff';  Groups = @('All-Staff') }
    @{ First = 'Vic';       Last = 'Victim'; Groups = @('All-Staff') }
    @{ First = 'Emergency'; Last = 'Admin';  Groups = @() }
)

foreach ($u in $users) {
    $login = "$($u.First).$($u.Last)@example.com".ToLower()

    try {
        $user = Invoke-Okta GET "/users/$login"
        Write-Host "$login already exists"
    }
    catch {
        if ([int]$_.Exception.Response.StatusCode -ne 404) { throw }

        $body = @{
            profile     = @{ firstName = $u.First; lastName = $u.Last; email = $login; login = $login }
            credentials = @{ password = @{ value = (Read-Secret "Password for $login") } }
        }
        $user = Invoke-Okta POST '/users?activate=true' $body
        Write-Host "Created $login"
    }

    foreach ($g in $u.Groups) {
        Invoke-Okta PUT "/groups/$($groupIds[$g])/users/$($user.id)" | Out-Null
    }
}

Write-Host 'Done. Assign the Super Administrator role to emergency.admin in the Admin Console.'
