@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSAvoidUsingWriteHost',                          # the installer talks to a person, not to a pipeline
        'PSAvoidUsingEmptyCatchBlock',                    # a failed extra must never stop an alert
        'PSUseShouldProcessForStateChangingFunctions',    # small private helpers, not commands
        'PSUseSingularNouns',
        'PSUseDeclaredVarsMoreThanAssignments'            # does not see variables shared between files
    )
}
