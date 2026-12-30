Function Get-HawkTenantAuthenticationMethod {
    <#
    .SYNOPSIS
        Exports a point-in-time snapshot of each user's currently registered authentication methods.

    .DESCRIPTION
        Uses Microsoft Graph to list the sign-in methods registered on users: Microsoft Authenticator,
        phone, email, FIDO2 / passkey, software OATH, hardware OATH, Windows Hello for Business,
        Temporary Access Pass, and platform credentials. Password is recorded by Graph but is not
        counted as an MFA method.

        For each user the function records the methods, how many there are, and flags worth a look:

          NO_MFA_METHOD          Only a password is registered.
          SMS_OR_VOICE_ONLY      The only extra method is a phone number (SMS or voice).
          EMAIL_ONLY             The only extra method is email.
          EMAIL_AND_PHONE_ONLY   Extra methods are only email and phone; nothing stronger.
          TEMPORARY_ACCESS_PASS  A Temporary Access Pass exists on the account.

        Email-only users are flagged as EMAIL_ONLY. They are not labeled SMS_OR_VOICE_ONLY.

        Nothing is removed or changed. Use it during a tenant investigation to see what is
        registered now, or when reviewing a single user as part of a user investigation.

        The function requires the following Microsoft Graph permissions:
        - UserAuthenticationMethod.Read.All
        - User.Read.All

    .PARAMETER UserPrincipalName
        Optional. One UPN, a comma-separated list of UPNs, or an array of objects that contain
        UPNs. When omitted, every user returned by Microsoft Graph is checked. When a single
        UPN is supplied, output is written to that user's investigation folder.

    .OUTPUTS
        File: AuthenticationMethods.csv/.json
        Path: \Tenant (or \<User> when a single UPN is supplied)
        Description: Point-in-time authentication methods for each user checked

        File: _Investigate_AuthenticationMethods.csv/.json
        Path: \Tenant (or \<User> when a single UPN is supplied)
        Description: Users whose methods were flagged for review

    .EXAMPLE
        Get-HawkTenantAuthenticationMethod

        Retrieves registered authentication methods for every user in the tenant and writes
        CSV and JSON output under the Tenant folder.

    .EXAMPLE
        Get-HawkTenantAuthenticationMethod -UserPrincipalName jane.doe@contoso.com

        Retrieves registered authentication methods for one user and writes output under
        that user's investigation folder.

    .NOTES
        Requires a role that can read authentication methods, such as Global Reader,
        Authentication Administrator, or Security Reader.

        This collector calls Microsoft Graph once per user and can take a while in large
        tenants.

    .LINK
        https://learn.microsoft.com/en-us/graph/api/authentication-list-methods
    #>
    [CmdletBinding()]
    param (
        [Parameter()]
        [array]$UserPrincipalName
    )

    begin {
        # Check if Hawk object exists and is fully initialized
        if (Test-HawkGlobalObject) {
            Initialize-HawkGlobalObject
        }

        # Test Graph connection and proper permissions
        Test-GraphConnection
        Send-AIEvent -Event "CmdRun"

        Out-LogFile "Initiating collection of user authentication methods from Entra ID." -Action

        $userArray = $null
        $singleUser = $null
        if ($UserPrincipalName) {
            [array]$userArray = Test-UserObject -ToTest $UserPrincipalName
            if ($userArray.Count -eq 1) {
                $singleUser = $userArray[0].UserPrincipalName
            }
        }
        else {
            # Create tenant folder if it doesn't exist
            $TenantPath = Join-Path -Path $Hawk.FilePath -ChildPath "Tenant"
            if (-not (Test-Path -Path $TenantPath)) {
                New-Item -Path $TenantPath -ItemType Directory -Force | Out-Null
            }
        }
    }

    process {
        try {
            $users = @()
            if ($userArray) {
                Out-LogFile ("Retrieving authentication methods for {0} specified user(s)" -f $userArray.Count) -Action
                foreach ($entry in $userArray) {
                    try {
                        $users += Get-MgUser -UserId $entry.UserPrincipalName -Property Id, DisplayName, UserPrincipalName, AccountEnabled, UserType -ErrorAction Stop
                    }
                    catch {
                        Out-LogFile ("Could not retrieve user {0}: {1}" -f $entry.UserPrincipalName, $_.Exception.Message) -isError
                    }
                }
            }
            else {
                Out-LogFile "Retrieving users from Entra ID. Authentication methods are queried per user and may take a while." -Action
                $users = @(Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, AccountEnabled, UserType -ErrorAction Stop)
            }

            if ($null -eq $users -or $users.Count -eq 0) {
                Out-LogFile "No users found" -Information
                return
            }

            Out-LogFile ("Total users to check: " + $users.Count) -Information

            $rows = New-Object 'System.Collections.Generic.List[object]'
            $index = 0
            foreach ($user in $users) {
                $index++
                if (($index % 50) -eq 0 -or $index -eq $users.Count) {
                    Out-LogFile ("Processed authentication methods for {0} of {1} users" -f $index, $users.Count) -Information
                }

                try {
                    $methods = @(Get-MgUserAuthenticationMethod -UserId $user.Id -All -ErrorAction Stop)
                }
                catch {
                    Out-LogFile ("Could not read authentication methods for {0}: {1}" -f $user.UserPrincipalName, $_.Exception.Message) -isWarning
                    continue
                }

                $null = $rows.Add((Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod $methods))
            }

            if ($rows.Count -eq 0) {
                Out-LogFile "No authentication method data was collected" -Information
                return
            }

            $sortedRows = @($rows | Sort-Object UserPrincipalName)

            if ($singleUser) {
                $sortedRows | Out-MultipleFileType -FilePrefix "AuthenticationMethods" -csv -json -User $singleUser
            }
            else {
                $sortedRows | Out-MultipleFileType -FilePrefix "AuthenticationMethods" -csv -json
            }

            $flagged = @($sortedRows | Where-Object { $_.Flags })
            Out-LogFile ("{0} user(s) checked; {1} with a flag." -f $sortedRows.Count, $flagged.Count) -Information

            if ($flagged.Count -gt 0) {
                Out-LogFile "Found $($flagged.Count) users with authentication method findings" -Notice
                Out-LogFile "Details in _Investigate_AuthenticationMethods files" -Notice
                if ($singleUser) {
                    $flagged | Out-MultipleFileType -FilePrefix "_Investigate_AuthenticationMethods" -csv -json -Notice -User $singleUser
                }
                else {
                    $flagged | Out-MultipleFileType -FilePrefix "_Investigate_AuthenticationMethods" -csv -json -Notice
                }
            }
        }
        catch {
            Out-LogFile "Error retrieving authentication methods: $($_.Exception.Message)" -isError
            Write-Error -ErrorRecord $_ -ErrorAction Continue
        }
    }

    end {
        Out-LogFile "Completed collection of user authentication methods from Entra ID." -Information
    }
}
