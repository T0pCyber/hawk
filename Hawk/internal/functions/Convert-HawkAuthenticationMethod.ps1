Function Convert-HawkAuthenticationMethod {
    <#
    .SYNOPSIS
        Builds a point-in-time summary of the authentication methods registered on a user.

    .DESCRIPTION
        Internal helper used by Get-HawkTenantAuthenticationMethod. Maps Graph authentication
        method @odata.type values to readable labels, counts methods other than password,
        and flags accounts that warrant review:

          NO_MFA_METHOD          Only a password is registered (or no methods at all).
          SMS_OR_VOICE_ONLY      The only extra method is a phone number (SMS or voice).
          EMAIL_ONLY             The only extra method is email.
          EMAIL_AND_PHONE_ONLY   Extra methods are only email and phone; nothing stronger.
          TEMPORARY_ACCESS_PASS  A Temporary Access Pass exists on the account.

        Password is never counted as an MFA method. Phone-only and email-only are flagged
        separately so an email method is not reported as SMS_OR_VOICE_ONLY.

    .PARAMETER User
        User object that provides UserPrincipalName, DisplayName, AccountEnabled, and UserType.

    .PARAMETER AuthenticationMethod
        Authentication method objects returned by Get-MgUserAuthenticationMethod. The Graph
        type is read from AdditionalProperties['@odata.type'].

    .OUTPUTS
        PSCustomObject with UserPrincipalName, DisplayName, AccountEnabled, UserType,
        MethodCount, Methods, and Flags.

    .EXAMPLE
        Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod $methods

        Returns a summary row for one user from Graph authentication method objects.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param (
        [Parameter(Mandatory = $true)]
        [object]$User,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$AuthenticationMethod
    )

    $labels = @{
        '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'  = 'Authenticator'
        '#microsoft.graph.phoneAuthenticationMethod'                   = 'Phone'
        '#microsoft.graph.emailAuthenticationMethod'                   = 'Email'
        '#microsoft.graph.fido2AuthenticationMethod'                   = 'FIDO2/passkey'
        '#microsoft.graph.softwareOathAuthenticationMethod'            = 'Software OATH'
        '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod' = 'Windows Hello for Business'
        '#microsoft.graph.temporaryAccessPassAuthenticationMethod'     = 'Temporary Access Pass'
        '#microsoft.graph.platformCredentialAuthenticationMethod'      = 'Platform credential'
        '#microsoft.graph.hardwareOathAuthenticationMethod'            = 'Hardware OATH'
        '#microsoft.graph.passwordAuthenticationMethod'                = 'Password'
    }

    if ($null -eq $AuthenticationMethod) {
        $AuthenticationMethod = @()
    }

    $types = foreach ($method in @($AuthenticationMethod)) {
        $type = $null
        $additionalProperties = $method.AdditionalProperties
        if ($null -ne $additionalProperties) {
            if ($additionalProperties -is [System.Collections.IDictionary] -and $additionalProperties.Contains('@odata.type')) {
                $type = [string]$additionalProperties['@odata.type']
            }
            elseif ($additionalProperties.PSObject.Properties['@odata.type']) {
                $type = [string]$additionalProperties.'@odata.type'
            }
        }
        if (-not $type) {
            $type = [string]$method.'@odata.type'
        }

        if ($labels.ContainsKey($type)) {
            $labels[$type]
        }
        elseif ($type) {
            $type -replace '#microsoft.graph.', ''
        }
    }

    $mfa = @($types | Where-Object { $_ -ne 'Password' -and $_ })

    $flags = New-Object 'System.Collections.Generic.List[string]'
    if ($mfa.Count -eq 0) {
        $flags.Add('NO_MFA_METHOD')
    }
    else {
        $nonWeak = @($mfa | Where-Object { $_ -ne 'Phone' -and $_ -ne 'Email' })
        if ($nonWeak.Count -eq 0) {
            $hasPhone = $mfa -contains 'Phone'
            $hasEmail = $mfa -contains 'Email'
            if ($hasPhone -and -not $hasEmail) {
                $flags.Add('SMS_OR_VOICE_ONLY')
            }
            elseif ($hasEmail -and -not $hasPhone) {
                $flags.Add('EMAIL_ONLY')
            }
            else {
                $flags.Add('EMAIL_AND_PHONE_ONLY')
            }
        }
    }

    if ($mfa -contains 'Temporary Access Pass') {
        $flags.Add('TEMPORARY_ACCESS_PASS')
    }

    $methodsText = @(
        $mfa | Group-Object | ForEach-Object {
            if ($_.Count -gt 1) {
                '{0} x{1}' -f $_.Name, $_.Count
            }
            else {
                $_.Name
            }
        }
    ) -join ', '

    [PSCustomObject]@{
        UserPrincipalName = $User.UserPrincipalName
        DisplayName       = $User.DisplayName
        AccountEnabled    = $User.AccountEnabled
        UserType          = $User.UserType
        MethodCount       = $mfa.Count
        Methods           = $methodsText
        Flags             = ($flags -join '; ')
    }
}
