@{
    Severity = @('Error', 'Warning')
    IncludeDefaultRules = $true
    # Installers talk to the person running them, and they are scripts rather
    # than library cmdlets with -WhatIf.
    ExcludeRules = @(
        'PSAvoidUsingWriteHost',
        'PSUseShouldProcessForStateChangingFunctions',
        'PSProvideCommentHelp'
    )
}
