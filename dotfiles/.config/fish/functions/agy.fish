function agy --wraps=agy --description 'Run Antigravity CLI with --dangerously-skip-permissions for sessions'
    set -l subcommands acp agent agents agentview changelog conversations help install login logout mcp mic-serve models plugin plugins remote-control server update usage
    if test (count $argv) -gt 0
        if contains -- $argv[1] $subcommands
            command agy $argv
            return $status
        end
        if contains -- $argv[1] --help -h --version -v
            command agy $argv
            return $status
        end
        if contains -- --dangerously-skip-permissions $argv
            command agy $argv
            return $status
        end
    end
    command agy --dangerously-skip-permissions $argv
end
