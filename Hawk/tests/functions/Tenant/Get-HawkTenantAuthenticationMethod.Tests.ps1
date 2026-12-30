Describe 'Get-HawkTenantAuthenticationMethod' {

    BeforeAll {
        $script:testUser = [pscustomobject]@{
            Id                = '11111111-1111-1111-1111-111111111111'
            UserPrincipalName = 'jane.doe@contoso.com'
            DisplayName       = 'Jane Doe'
            AccountEnabled    = $true
            UserType          = 'Member'
        }

        $script:emailOnlyMethods = @(
            [pscustomobject]@{
                AdditionalProperties = @{
                    '@odata.type' = '#microsoft.graph.passwordAuthenticationMethod'
                }
            }
            [pscustomobject]@{
                AdditionalProperties = @{
                    '@odata.type' = '#microsoft.graph.emailAuthenticationMethod'
                }
            }
        )

        $global:Hawk = [pscustomobject]@{
            FilePath  = Join-Path $TestDrive 'HawkOut'
            StartDate = (Get-Date).ToUniversalTime().AddDays(-7)
            EndDate   = (Get-Date).ToUniversalTime()
        }
        New-Item -Path $Hawk.FilePath -ItemType Directory -Force | Out-Null
    }

    BeforeEach {
        Mock -ModuleName Hawk Test-HawkGlobalObject { $false }
        Mock -ModuleName Hawk Test-GraphConnection { }
        Mock -ModuleName Hawk Send-AIEvent { }
        Mock -ModuleName Hawk Out-LogFile { }
        Mock -ModuleName Hawk Out-MultipleFileType { }
        Mock -ModuleName Hawk Get-MgUser { @($script:testUser) }
        Mock -ModuleName Hawk Get-MgUserAuthenticationMethod { $script:emailOnlyMethods }
    }

    It 'Should query Graph for tenant users and their authentication methods' {
        Get-HawkTenantAuthenticationMethod

        Should -Invoke Get-MgUser -ModuleName Hawk -Times 1 -Exactly
        Should -Invoke Get-MgUserAuthenticationMethod -ModuleName Hawk -Times 1 -Exactly
        Should -Invoke Out-MultipleFileType -ModuleName Hawk -Times 2 -Exactly
    }

    It 'Should look up a specified user by UPN instead of listing the tenant' {
        Mock -ModuleName Hawk Test-UserObject {
            @([pscustomobject]@{ UserPrincipalName = 'jane.doe@contoso.com' })
        }
        Mock -ModuleName Hawk Get-MgUser {
            param($UserId)
            if ($UserId -eq 'jane.doe@contoso.com') { $script:testUser }
        }

        Get-HawkTenantAuthenticationMethod -UserPrincipalName 'jane.doe@contoso.com'

        Should -Invoke Get-MgUserAuthenticationMethod -ModuleName Hawk -Times 1 -Exactly
        Should -Invoke Out-MultipleFileType -ModuleName Hawk -Times 2 -Exactly
    }
}
