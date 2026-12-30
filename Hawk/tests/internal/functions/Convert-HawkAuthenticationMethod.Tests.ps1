Describe 'Convert-HawkAuthenticationMethod' {

    BeforeAll {
        function Get-TestAuthMethod {
            param([string]$ODataType)
            [pscustomobject]@{
                AdditionalProperties = @{
                    '@odata.type' = $ODataType
                }
            }
        }

        function Get-TestUser {
            param(
                [string]$UserPrincipalName = 'jane.doe@contoso.com',
                [string]$DisplayName = 'Jane Doe',
                [bool]$AccountEnabled = $true,
                [string]$UserType = 'Member'
            )
            [pscustomobject]@{
                UserPrincipalName = $UserPrincipalName
                DisplayName       = $DisplayName
                AccountEnabled    = $AccountEnabled
                UserType          = $UserType
            }
        }

        $script:password = Get-TestAuthMethod '#microsoft.graph.passwordAuthenticationMethod'
        $script:phone = Get-TestAuthMethod '#microsoft.graph.phoneAuthenticationMethod'
        $script:email = Get-TestAuthMethod '#microsoft.graph.emailAuthenticationMethod'
        $script:authenticator = Get-TestAuthMethod '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'
        $script:fido2 = Get-TestAuthMethod '#microsoft.graph.fido2AuthenticationMethod'
        $script:softwareOath = Get-TestAuthMethod '#microsoft.graph.softwareOathAuthenticationMethod'
        $script:whfb = Get-TestAuthMethod '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod'
        $script:tap = Get-TestAuthMethod '#microsoft.graph.temporaryAccessPassAuthenticationMethod'
        $script:platform = Get-TestAuthMethod '#microsoft.graph.platformCredentialAuthenticationMethod'
        $script:hardwareOath = Get-TestAuthMethod '#microsoft.graph.hardwareOathAuthenticationMethod'
    }

    Context 'When a user has only a password registered' {
        It 'Should flag NO_MFA_METHOD and report zero MFA methods' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password)

            $result.MethodCount | Should -Be 0
            $result.Methods | Should -Be ''
            $result.Flags | Should -Be 'NO_MFA_METHOD'
        }
    }

    Context 'When a user has no authentication methods' {
        It 'Should flag NO_MFA_METHOD' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @()

            $result.MethodCount | Should -Be 0
            $result.Flags | Should -Be 'NO_MFA_METHOD'
        }
    }

    Context 'When the only extra method is a phone number' {
        It 'Should flag SMS_OR_VOICE_ONLY' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password, $script:phone)

            $result.MethodCount | Should -Be 1
            $result.Methods | Should -Be 'Phone'
            $result.Flags | Should -Be 'SMS_OR_VOICE_ONLY'
        }

        It 'Should still flag SMS_OR_VOICE_ONLY when multiple phone methods are registered' {
            $user = Get-TestUser
            $phone2 = Get-TestAuthMethod '#microsoft.graph.phoneAuthenticationMethod'
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:phone, $phone2)

            $result.MethodCount | Should -Be 2
            $result.Methods | Should -Be 'Phone x2'
            $result.Flags | Should -Be 'SMS_OR_VOICE_ONLY'
        }
    }

    Context 'When the only extra method is email' {
        It 'Should flag EMAIL_ONLY and must not use SMS_OR_VOICE_ONLY' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password, $script:email)

            $result.MethodCount | Should -Be 1
            $result.Methods | Should -Be 'Email'
            $result.Flags | Should -Be 'EMAIL_ONLY'
            $result.Flags | Should -Not -Match 'SMS_OR_VOICE_ONLY'
        }
    }

    Context 'When extra methods are only email and phone' {
        It 'Should flag EMAIL_AND_PHONE_ONLY instead of SMS_OR_VOICE_ONLY' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password, $script:email, $script:phone)

            $result.MethodCount | Should -Be 2
            $result.Flags | Should -Be 'EMAIL_AND_PHONE_ONLY'
            $result.Flags | Should -Not -Match 'SMS_OR_VOICE_ONLY'
            $result.Flags | Should -Not -Match 'EMAIL_ONLY'
        }
    }

    Context 'When a stronger method is registered' {
        It 'Should not apply a weak-method flag for Authenticator plus phone' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password, $script:authenticator, $script:phone)

            $result.MethodCount | Should -Be 2
            $result.Flags | Should -Be ''
            $result.Methods | Should -Match 'Authenticator'
            $result.Methods | Should -Match 'Phone'
        }

        It 'Should not apply a weak-method flag for FIDO2 only' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:fido2)

            $result.Flags | Should -Be ''
            $result.Methods | Should -Be 'FIDO2/passkey'
        }
    }

    Context 'When a Temporary Access Pass is registered' {
        It 'Should flag TEMPORARY_ACCESS_PASS in addition to other flags' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password, $script:tap)

            $result.MethodCount | Should -Be 1
            $result.Methods | Should -Be 'Temporary Access Pass'
            $result.Flags | Should -Be 'TEMPORARY_ACCESS_PASS'
            $result.Flags | Should -Not -Match 'NO_MFA_METHOD'
        }

        It 'Should keep TEMPORARY_ACCESS_PASS when a stronger method is also present' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:authenticator, $script:tap)

            $result.Flags | Should -Be 'TEMPORARY_ACCESS_PASS'
        }
    }

    Context 'When labeling Graph authentication method types' {
        It 'Should label software OATH, Windows Hello, platform credential, and hardware OATH' {
            $user = Get-TestUser
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @(
                $script:softwareOath,
                $script:whfb,
                $script:platform,
                $script:hardwareOath
            )

            $result.MethodCount | Should -Be 4
            $result.Methods | Should -Match 'Software OATH'
            $result.Methods | Should -Match 'Windows Hello for Business'
            $result.Methods | Should -Match 'Platform credential'
            $result.Methods | Should -Match 'Hardware OATH'
            $result.Flags | Should -Be ''
        }

        It 'Should fall back to the Graph type name for unknown methods' {
            $user = Get-TestUser
            $unknown = Get-TestAuthMethod '#microsoft.graph.somethingNewAuthenticationMethod'
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($unknown)

            $result.Methods | Should -Be 'somethingNewAuthenticationMethod'
            $result.Flags | Should -Be ''
        }
    }

    Context 'When copying user identity onto the summary' {
        It 'Should copy UPN, display name, account status, and user type' {
            $user = Get-TestUser -UserPrincipalName 'guest@fabrikam.com' -DisplayName 'Guest User' -AccountEnabled $false -UserType 'Guest'
            $result = Convert-HawkAuthenticationMethod -User $user -AuthenticationMethod @($script:password)

            $result.UserPrincipalName | Should -Be 'guest@fabrikam.com'
            $result.DisplayName | Should -Be 'Guest User'
            $result.AccountEnabled | Should -Be $false
            $result.UserType | Should -Be 'Guest'
        }
    }
}
