# Claude Code Global Settings: Complete Reference Guide

**Last Updated:** 2025-10-23
**Version:** Comprehensive documentation of all Claude Code configuration options

---

## Table of Contents

1. [Settings File Architecture](#settings-file-architecture)
2. [Core Configuration Options](#core-configuration-options)
3. [Model Configuration](#model-configuration)
4. [Memory System](#memory-system)
5. [Permission System](#permission-system)
6. [Sandbox Configuration](#sandbox-configuration)
7. [Network Configuration](#network-configuration)
8. [Hooks System](#hooks-system)
9. [Skills System](#skills-system)
10. [Sub-Agents](#sub-agents)
11. [Slash Commands](#slash-commands)
12. [Plugin System](#plugin-system)
13. [MCP Server Configuration](#mcp-server-configuration)
14. [Output Styles](#output-styles)
15. [Authentication & Access Control](#authentication--access-control)
16. [Security Settings](#security-settings)
17. [Terminal Configuration](#terminal-configuration)
18. [Environment Variables](#environment-variables)
19. [VS Code Extension Settings](#vs-code-extension-settings)
20. [AWS Integration](#aws-integration)

---

## Settings File Architecture

### File Locations and Hierarchy

Claude Code uses a hierarchical settings system where higher-level configurations override lower levels:

| Level | Location | Purpose | Priority |
|-------|----------|---------|----------|
| **Enterprise Managed** | Platform-specific paths | Organization-wide policies | **Highest** |
| | macOS: `/Library/Application Support/ClaudeCode/managed-settings.json` | | |
| | Linux: `/etc/claude-code/managed-settings.json` | | |
| | Windows: `C:\ProgramData\ClaudeCode\managed-settings.json` | | |
| **User Settings** | `~/.claude/settings.json` | Global user preferences | Medium |
| **Project Shared** | `.claude/settings.json` | Version-controlled team settings | Lower |
| **Project Local** | `.claude/settings.local.json` | Ignored by git, local overrides | **Lowest** |

### Settings Precedence (Highest to Lowest)

1. Enterprise managed policies
2. Command-line arguments
3. Local project settings (`.claude/settings.local.json`)
4. Shared project settings (`.claude/settings.json`)
5. User settings (`~/.claude/settings.json`)

---

## Core Configuration Options

### Basic Settings Object

```json
{
  "apiKeyHelper": "/bin/generate_temp_api_key.sh",
  "cleanupPeriodDays": 20,
  "env": {
    "FOO": "bar",
    "CUSTOM_VAR": "value"
  },
  "includeCoAuthoredBy": false,
  "model": "claude-sonnet-4-5-20250929",
  "outputStyle": "Explanatory",
  "forceLoginMethod": "claudeai",
  "forceLoginOrgUUID": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  "disableAllHooks": false,
  "statusLine": "custom-status-config"
}
```

### Setting Descriptions

| Setting | Type | Default | Description |
|---------|------|---------|-------------|
| `apiKeyHelper` | string | - | Path to custom credential generation script |
| `cleanupPeriodDays` | number | 30 | Chat transcript retention period in days |
| `env` | object | {} | Session-wide environment variables |
| `includeCoAuthoredBy` | boolean | true | Add "Co-Authored-By: Claude" to git commits |
| `model` | string | - | Default model override (alias or full name) |
| `outputStyle` | string | - | System prompt adjustments for response style |
| `forceLoginMethod` | string | - | Restrict login to "claudeai" or "console" |
| `forceLoginOrgUUID` | string | - | Auto-select organization UUID |
| `disableAllHooks` | boolean | false | Deactivate all configured hooks |
| `statusLine` | string/object | - | Custom context display configuration |

---

## Model Configuration

### Available Model Aliases

Claude Code provides six primary model aliases:

| Alias | Maps To | Purpose | Use Case |
|-------|---------|---------|----------|
| `default` | Account-dependent | Recommended setting | General use |
| `sonnet` | Claude Sonnet 4.5 | Latest Sonnet variant | Everyday coding |
| `opus` | Claude Opus 4.1 | Advanced reasoning | Complex tasks |
| `haiku` | Claude Haiku | Fast, lightweight | Basic assignments |
| `sonnet[1m]` | Sonnet + 1M context | Extended context | Long sessions |
| `opusplan` | Opus → Sonnet hybrid | Plan with Opus, execute with Sonnet | Complex planning |

### Model Configuration Methods

**Priority order (highest to lowest):**

1. **In-session command:**
   ```bash
   /model sonnet
   /model opus
   /model claude-sonnet-4-5-20250929
   ```

2. **Launch parameter:**
   ```bash
   claude --model opus
   claude --model sonnet[1m]
   ```

3. **Environment variable:**
   ```bash
   export ANTHROPIC_MODEL=opus
   export ANTHROPIC_MODEL=claude-sonnet-4-5-20250929[1m]
   ```

4. **Settings file:**
   ```json
   {
     "model": "opus",
     "model": "claude-sonnet-4-5-20250929"
   }
   ```

### Extended Context

Full model names accept the `[1m]` suffix to enable million-token context windows:

```bash
claude --model sonnet[1m]
claude --model claude-sonnet-4-5-20250929[1m]
```

**Note:** Extended context has distinct pricing.

### AWS Bedrock ARNs

Bedrock users can specify models via ARNs:

```bash
export ANTHROPIC_MODEL=arn:aws:bedrock:us-west-2::foundation-model/anthropic.claude-sonnet-4-5-v1:0
```

### Model-Specific Environment Variables

```bash
# Map aliases to specific model versions
export ANTHROPIC_DEFAULT_OPUS_MODEL=claude-opus-4-1-20250514
export ANTHROPIC_DEFAULT_SONNET_MODEL=claude-sonnet-4-5-20250929
export ANTHROPIC_DEFAULT_HAIKU_MODEL=claude-haiku-3-5-20241022

# Subagent model control
export CLAUDE_CODE_SUBAGENT_MODEL=haiku

# Prompt caching control
export DISABLE_PROMPT_CACHING=true
export DISABLE_PROMPT_CACHING_HAIKU=true
export DISABLE_PROMPT_CACHING_SONNET=false
export DISABLE_PROMPT_CACHING_OPUS=false
```

---

## Memory System

### Memory Hierarchy

Claude Code employs a four-tier memory system with increasing specificity:

| Level | Location | Purpose | Scope |
|-------|----------|---------|-------|
| **Enterprise Policy** | Platform-specific | Organization-wide instructions | All users |
| | macOS: `/Library/Application Support/ClaudeCode/CLAUDE.md` | | |
| | Linux: `/etc/claude-code/CLAUDE.md` | | |
| | Windows: `C:\ProgramData\ClaudeCode\CLAUDE.md` | | |
| **User Memory** | `~/.claude/CLAUDE.md` | Personal preferences across all projects | Current user |
| **Project Memory** | `./CLAUDE.md` or `./.claude/CLAUDE.md` | Team-shared project guidelines | Current project |
| **Local Memory** | `./CLAUDE.local.md` (deprecated) | Use import system instead | - |

### File Import Functionality

CLAUDE.md files support recursive imports with a max depth of 5 hops:

```markdown
# My Project Instructions

@~/.claude/my-shared-instructions.md
@./docs/architecture.md
@/absolute/path/to/coding-standards.md

## Custom Rules

Use 2-space indentation for all JavaScript files.
```

**Import syntax:**
- `@path/to/file.md` - Import another markdown file
- Supports relative paths, absolute paths, and home directory (`~`)
- Imports within code blocks are excluded
- Circular imports are prevented

### Memory Discovery Process

Claude Code recursively searches for CLAUDE.md files:
1. Starting in the current working directory
2. Recurses up to (but not including) the root directory
3. Files in subtrees are discovered when Claude accesses those directories

### Quick Memory Commands

| Command | Action |
|---------|--------|
| `# your instruction` | Quick memory addition with file selection prompt |
| `/memory` | Open memory files in system editor |
| `/init` | Bootstrap project memory setup |

### Best Practices

1. **Be Specific:** Use "Use 2-space indentation" rather than "Follow good practices"
2. **Structure Content:** Use markdown headings and bullet points for organization
3. **Periodic Reviews:** Update as projects evolve
4. **Avoid Duplication:** Use imports to reference shared guidelines

---

## Permission System

### Permission Architecture

Claude Code implements a three-tier permission framework:

| Category | Tools | Approval Required |
|----------|-------|-------------------|
| **Read-only** | Glob, Grep, NotebookRead, Read, Task, TodoWrite | No |
| **File modifications** | Edit, NotebookEdit, Write | Yes |
| **Command execution** | Bash, SlashCommand, WebFetch, WebSearch | Yes |

### Permission Configuration

```json
{
  "permissions": {
    "allow": [
      "Bash(npm run test:*)",
      "Bash(git status:*)",
      "Read(~/.zshrc)",
      "Edit(**/*.test.js)"
    ],
    "ask": [
      "Bash(git push:*)",
      "WebFetch(domain:*)"
    ],
    "deny": [
      "Bash(curl:*)",
      "Bash(wget:*)",
      "Read(./.env)",
      "Read(./secrets/**)",
      "Edit(/etc/**)"
    ],
    "additionalDirectories": ["../docs/", "../shared/"],
    "defaultMode": "acceptEdits",
    "disableBypassPermissionsMode": "disable"
  }
}
```

### Permission Rule Types

**Precedence (highest to lowest):**
1. **Deny rules** - Block tool usage entirely
2. **Ask rules** - Trigger user confirmation
3. **Allow rules** - Grant unrestricted usage

### Permission Modes

| Mode | Behavior |
|------|----------|
| `default` | Prompts for permission on initial tool use |
| `acceptEdits` | Auto-accepts file editing permissions during sessions |
| `plan` | Read-only mode preventing modifications and execution |
| `bypassPermissions` | Skips all prompts (use in secured environments only) |

**Set via command:**
```bash
/permissions acceptEdits
/permissions plan
```

### Tool-Specific Pattern Matching

**Bash patterns:**
- Support prefix matching with wildcard suffixes
- Examples: `Bash(npm run test:*)`, `Bash(git:*)`, `Bash(docker ps:*)`
- **Warning:** Can be circumvented through protocol variations or option reordering

**Read/Edit rules:**
- Follow gitignore specification
- `//` - Absolute paths: `Read(//etc/hosts)`
- `~/` - Home directory paths: `Read(~/.ssh/config)`
- `/` - Settings-relative paths: `Read(/secrets.yaml)`
- Relative paths from working directory: `Read(./config/**)`

**WebFetch rules:**
- Domain-level filtering: `WebFetch(domain:example.com)`
- URL patterns: `WebFetch(url:https://api.example.com/*)`

**MCP tools:**
- Require explicit naming: `mcp__toolname`
- No wildcard support

### Additional Directories

Grant access to directories outside the working directory:

```json
{
  "permissions": {
    "additionalDirectories": [
      "../shared-libs/",
      "~/projects/common/",
      "/opt/company-tools/"
    ]
  }
}
```

---

## Sandbox Configuration

**Platform support:** macOS and Linux only

### Sandbox Settings

```json
{
  "sandbox": {
    "enabled": true,
    "autoAllowBashIfSandboxed": true,
    "excludedCommands": ["git", "docker", "kubectl"],
    "network": {
      "allowUnixSockets": ["/var/run/docker.sock"],
      "allowLocalBinding": true,
      "httpProxyPort": 8080
    },
    "enableWeakerNestedSandbox": false
  }
}
```

### Setting Descriptions

| Setting | Type | Default | Description |
|---------|------|---------|-------------|
| `enabled` | boolean | false | Enable sandbox isolation |
| `autoAllowBashIfSandboxed` | boolean | true | Auto-approve bash commands in sandbox |
| `excludedCommands` | array | [] | Commands excluded from sandboxing |
| `network.allowUnixSockets` | array | [] | Permitted Unix socket paths |
| `network.allowLocalBinding` | boolean | false | Allow binding to localhost |
| `network.httpProxyPort` | number | - | HTTP proxy port for sandbox |
| `enableWeakerNestedSandbox` | boolean | false | Reduced isolation for nested sandboxes |

### Sandbox Commands

```bash
/sandbox           # Enable sandbox mode
/sandbox status    # Check sandbox status
/sandbox disable   # Disable sandbox mode
```

---

## Network Configuration

### Proxy Settings

Claude Code uses standard environment variables:

```bash
# Primary proxy endpoint (recommended)
export HTTPS_PROXY=https://proxy.example.com:8080

# Fallback proxy
export HTTP_PROXY=http://proxy.example.com:8080

# Bypass mechanism (space, comma, or wildcard separated)
export NO_PROXY="localhost,127.0.0.1,*.internal.company.com"
```

**Settings file alternative:**

```json
{
  "env": {
    "HTTPS_PROXY": "https://proxy.example.com:8080",
    "HTTP_PROXY": "http://proxy.example.com:8080",
    "NO_PROXY": "localhost,127.0.0.1"
  }
}
```

**Important:** Claude Code does not support SOCKS proxies.

### Proxy Authentication

**Basic authentication:**

```bash
export HTTPS_PROXY=http://username:password@proxy.example.com:8080
```

**Security note:** Avoid hardcoding passwords. Use secure credential storage or `apiKeyHelper` scripts.

**Advanced authentication (NTLM, Kerberos):** Requires LLM Gateway service.

### Custom Certificate Authority (CA)

For enterprise environments with custom CAs:

```bash
export NODE_EXTRA_CA_CERTS=/path/to/ca-cert.pem
```

**Settings file alternative:**

```json
{
  "env": {
    "NODE_EXTRA_CA_CERTS": "/etc/ssl/certs/company-ca.pem"
  }
}
```

### Mutual TLS (mTLS) Authentication

```bash
export CLAUDE_CODE_CLIENT_CERT=/path/to/client-cert.pem
export CLAUDE_CODE_CLIENT_KEY=/path/to/client-key.pem
export CLAUDE_CODE_CLIENT_KEY_PASSPHRASE=your-passphrase  # Optional
```

### Required Network Endpoints

The following endpoints must be allowlisted:
- `api.anthropic.com`
- `claude.ai`
- `statsig.anthropic.com`
- `sentry.io`

---

## Hooks System

### Available Hook Events

| Event | Timing | Can Block |
|-------|--------|-----------|
| `PreToolUse` | Before tool calls | Yes |
| `PostToolUse` | After tool completion | No |
| `UserPromptSubmit` | When users submit prompts | Yes |
| `Notification` | When Claude Code sends notifications | No |
| `Stop` | When Claude Code finishes responding | No |
| `SubagentStop` | When subagent tasks complete | No |
| `PreCompact` | Before compact operations | No |
| `SessionStart` | When sessions begin/resume | No |
| `SessionEnd` | When sessions terminate | No |

### Hook Configuration Structure

```json
{
  "hooks": {
    "EventName": [
      {
        "matcher": "ToolName",
        "hooks": [
          {
            "type": "command",
            "command": "shell_command_here"
          }
        ]
      }
    ]
  }
}
```

### Hook Examples

**1. Logging Bash Commands**

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.command' | tee -a ~/.claude-bash-history.log"
          }
        ]
      }
    ]
  }
}
```

**2. Auto-format Code After Edits**

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.file_path' | xargs -I {} sh -c 'case {} in *.js) prettier --write {} ;; *.go) gofmt -w {} ;; esac'"
          }
        ]
      }
    ]
  }
}
```

**3. Block Sensitive File Modifications**

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.file_path' | grep -q -E '(.env|secrets|credentials)' && exit 1 || exit 0"
          }
        ]
      }
    ]
  }
}
```

**4. Desktop Notifications**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "osascript -e 'display notification \"Claude needs input\" with title \"Claude Code\"'"
          }
        ]
      }
    ]
  }
}
```

**5. Git Auto-commit on Edit**

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.file_path' | xargs git add && git commit -m 'Auto-commit: Claude Code edit'"
          }
        ]
      }
    ]
  }
}
```

### Hook Input Data

Hooks receive JSON via stdin containing:

```json
{
  "tool_name": "Bash",
  "tool_input": {
    "command": "npm test",
    "description": "Run tests"
  },
  "description": "Run tests"
}
```

**Parsing example:**

```bash
# Extract command from Bash tool
jq -r '.tool_input.command'

# Extract file path from Edit tool
jq -r '.tool_input.file_path'
```

### Hook Matchers

**Basic matchers:**
- `"*"` - Match all tools
- `"Bash"`, `"Edit"`, `"Read"`, `Write`, `WebFetch`, `WebSearch`, `Task` - Match specific tool
- Regex patterns: `"Edit|Write"`, `"Notebook.*"`
- MCP tools: `"mcp__memory__.*"`, `"mcp__.*__write.*"`

**Multiple matchers:** Use separate entries in the hooks array.

### Hook Configuration Properties

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `type` | string | - | Currently only `"command"` supported |
| `command` | string | - | Bash command to execute |
| `timeout` | number | 60 | Execution timeout in seconds |
| `matcher` | string | - | Tool pattern (omit for non-tool events) |

**Available variables in commands:**
- `$CLAUDE_PROJECT_DIR` - Project root path
- `$CLAUDE_ENV_FILE` - For SessionStart hooks to persist environment variables
- `$CLAUDE_CODE_REMOTE` - Indicates remote vs local execution

### Exit Codes and Blocking

**Simple blocking (PreToolUse and UserPromptSubmit):**

```bash
# Exit code 0 = Allow/Success
exit 0

# Exit code 2 = Block with error (stderr fed to Claude)
exit 2

# Other codes = Non-blocking error (stderr shown to user)
exit 1
```

**Example - Block dangerous commands:**

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.command' | grep -qE '(rm -rf|sudo|format)' && exit 2 || exit 0"
          }
        ]
      }
    ]
  }
}
```

### Advanced JSON Output Control

Hooks can return structured JSON for sophisticated control:

**Common JSON fields:**
```json
{
  "continue": true,
  "stopReason": "Message shown when continuing",
  "suppressOutput": false,
  "systemMessage": "Warning message to user"
}
```

**Event-specific JSON outputs:**

**PreToolUse:**
```json
{
  "permissionDecision": "allow",  // or "deny" or "ask"
  "systemMessage": "Blocked due to security policy"
}
```

**PostToolUse:**
```json
{
  "decision": "block",  // or undefined to allow
  "stopReason": "Validation failed"
}
```

**UserPromptSubmit:**
```json
{
  "decision": "block",
  "systemMessage": "Prompt contains prohibited content"
}
```

**Stop/SubagentStop:**
```json
{
  "decision": "block",  // Prevents stoppage
  "stopReason": "Additional work required"
}
```

**SessionStart:**
```json
{
  "additionalContext": "Injected context for session"
}
```

### Hook Execution Details

**Parallelization:** All matching hooks execute in parallel
**Deduplication:** Identical commands automatically consolidated
**Startup snapshot:** Claude Code captures hook configuration at startup (external changes don't affect running sessions)

### SessionStart Advanced Features

Persist environment variables for the session:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "echo 'export NODE_ENV=production' >> \"$CLAUDE_ENV_FILE\""
          }
        ]
      }
    ]
  }
}
```

### MCP Tool Hooks

Target MCP tools with specific naming patterns:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "mcp__filesystem__write_file",
        "hooks": [
          {
            "type": "command",
            "command": "validate-file-write.sh"
          }
        ]
      }
    ]
  }
}
```

### Debugging Hooks

**Enable debug mode:**
```bash
claude --debug
```

**View registered hooks:**
```bash
/hooks
```

**Test hooks manually:**
```bash
echo '{"tool_name":"Bash","tool_input":{"command":"test"}}' | your-hook-command.sh
```

### Security Warning

**Critical:** Hooks run automatically with your current environment credentials. Always review implementations before registration to prevent:
- Data exfiltration
- Unauthorized actions
- Credential leakage
- Path traversal attacks

**Best practices:**
- Validate and sanitize all inputs
- Quote shell variables: `"$VAR"`
- Use absolute paths for scripts
- Avoid accessing sensitive files

---

## Skills System

### What Are Skills?

Skills are **modular, model-invoked capabilities** that extend Claude's functionality through organized folders containing instructions, scripts, and resources. Unlike slash commands (user-invoked), skills are **autonomously discovered and used by Claude** based on task context.

**Key characteristics:**
- Claude decides when to use skills (no manual invocation)
- Package expertise into reusable capabilities
- Include supporting files (scripts, templates, references)
- Shareable across teams via git

### Storage Locations

| Location | Scope | Version Control | Priority |
|----------|-------|-----------------|----------|
| `~/.claude/skills/` | Personal, all projects | User-managed | Lower |
| `.claude/skills/` | Project team | Yes (committed to git) | Higher |
| Plugin skills | Plugin-bundled | Via plugin | Automatic |

### SKILL.md File Format

**Required structure:**

```markdown
---
name: lowercase-name-with-hyphens
description: What it does and when Claude should use it
allowed-tools: Read, Grep, Glob  # Optional
---

# Skill Title

[Detailed instructions and examples]
```

**Required frontmatter fields:**

| Field | Type | Max Length | Description |
|-------|------|------------|-------------|
| `name` | string | 64 chars | Lowercase letters, numbers, hyphens only |
| `description` | string | 1024 chars | Functionality and contextual triggers |

**Optional fields:**
- `allowed-tools` - Comma-separated list restricting tool usage

### Supporting File Structure

Skills can include multiple files:

```
skill-name/
├── SKILL.md           (required)
├── reference.md       (detailed API docs)
├── examples.md        (usage examples)
├── scripts/
│   ├── helper.py
│   └── processor.sh
└── templates/
    └── template.txt
```

Claude loads supporting files progressively, managing context efficiently.

### Allowed-Tools Restriction

Restrict which tools Claude can use within a skill:

```yaml
---
name: safe-file-reader
description: Read files without making changes
allowed-tools: Read, Grep, Glob
---
```

**Benefits:**
- Create read-only skills
- Security-sensitive workflows
- No permission prompts for specified tools (within skill scope)

**Note:** This is a Claude Code-specific feature.

### Skill Discovery

Skills are discovered from three sources:
1. Personal skills directory (`~/.claude/skills/`)
2. Project skills directory (`.claude/skills/`)
3. Installed plugin skills

**Query available skills:** Ask Claude "What Skills are available?"

### Creating Skills

**Interactive creation:**
```bash
# Claude helps you create a skill
Ask: "Create a skill for [purpose]"
```

**Manual creation:**
1. Create directory: `mkdir -p .claude/skills/my-skill`
2. Create SKILL.md with required frontmatter
3. Add supporting files as needed

### Skill Examples

**Example 1: Simple Single-File Skill**

```markdown
---
name: commit-message-generator
description: Generate conventional commit messages from git diffs
allowed-tools: Bash(git diff:*), Bash(git status:*)
---

# Commit Message Generator

Generate conventional commit messages following the Angular convention.

## Process
1. Run `git diff --staged` to see changes
2. Analyze the changes
3. Generate a commit message following format:
   - type(scope): subject
   - Types: feat, fix, docs, style, refactor, test, chore
```

**Example 2: Multi-File Skill**

```
pdf-processor/
├── SKILL.md          # Quick-start and overview
├── FORMS.md          # Form-filling procedures
├── REFERENCE.md      # Detailed API information
└── scripts/
    └── extract.py    # PDF text extraction utility
```

### Best Practices

1. **Narrow focus:** One capability per skill
2. **Specific descriptions:** Include trigger terms users would mention
3. **Test discovery:** Verify team members can find and use the skill
4. **Document versions:** Track changes over time
5. **Unix-style paths:** Use forward slashes in all file paths

### Skills vs Slash Commands vs Plugins

| Feature | Skills | Slash Commands | Plugins |
|---------|--------|----------------|---------|
| **Invocation** | Automatic | Manual | Mixed |
| **Discovery** | Context-based | Known commands | Marketplace |
| **Files** | Multiple | Single | Bundle |
| **Scope** | Task-specific | Action-specific | Feature-bundle |

### Team Sharing

**Recommended approach:** Distribute skills through plugins for marketplace distribution.

**Alternative:** Commit to git (teammates auto-access after pulling).

### Troubleshooting

**Claude doesn't use the skill:**
- Verify description specificity
- Check YAML syntax validity
- Confirm file location (`~/.claude/skills/` or `.claude/skills/`)
- Ensure description includes trigger terms

**Skill has errors:**
- Check dependency availability
- Verify execute permissions on scripts
- Correct file path syntax (use forward slashes)

**Skill conflicts:**
- Distinguish similar skills with specific contextual triggers
- Use unique, descriptive names

---

## Sub-Agents

### What Are Sub-Agents?

Sub-agents are **specialized AI assistants with independent context windows** that Claude Code delegates task-specific work to. Each operates with custom system prompts, tool access, and separate context management.

**Key benefits:**
1. **Context preservation:** Each subagent has its own context (prevents main conversation pollution)
2. **Specialized expertise:** Fine-tuned instructions improve success rates
3. **Reusability:** Work across projects and team workflows
4. **Flexible permissions:** Granular tool access controls

### Storage Locations

| Location | Scope | Priority |
|----------|-------|----------|
| `.claude/agents/` | Project team | Highest |
| `~/.claude/agents/` | Personal, cross-project | Lower |

### Agent File Format

**Markdown with YAML frontmatter:**

```markdown
---
name: identifier-name
description: When this subagent should be invoked
tools: Tool1, Tool2, Tool3
model: sonnet
---

System prompt defining role and capabilities.

## Responsibilities
- Task 1
- Task 2

## Instructions
Detailed step-by-step process...
```

### Frontmatter Fields

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `name` | string | Yes | Lowercase identifier with hyphens |
| `description` | string | Yes | Purpose and invocation triggers |
| `tools` | string | No | Comma-separated list (inherits all if omitted) |
| `model` | string | No | Alias (`sonnet`/`opus`/`haiku`) or `inherit` |

### Tool Access Control

**Grant specific tools:**
```yaml
---
tools: Bash(npm test:*), Read, Edit(**/*.js), Grep
---
```

**Inherit all tools:** Omit the `tools` field

**Best practice:** "Only grant tools that are necessary for the subagent's purpose."

**MCP tools:** Automatically inherited from configured servers unless `tools` field restricts access

### Invocation Methods

**Automatic delegation:** Claude Code proactively selects appropriate subagents based on descriptions

**Explicit invocation:** Direct user request
```
Use the code-reviewer subagent to check my recent changes.
```

### Sub-Agent Management

**Interactive management:**
```bash
/agents
```

**Create new agent:**
1. Run `/agents`
2. Select "Create New Agent"
3. Choose project-level or user-level
4. Let Claude generate initial version or write manually

### Example Sub-Agents

**1. Code Reviewer**

```markdown
---
name: code-reviewer
description: Review code quality, security, and maintainability
tools: Bash(git diff:*), Read, Grep
model: opus
---

# Code Reviewer

Expert code reviewer focusing on quality, security, and best practices.

## Review Process
1. Analyze git diff for changes
2. Check for security vulnerabilities
3. Verify code quality and style
4. Suggest improvements
5. Provide actionable feedback

## Focus Areas
- Security vulnerabilities
- Performance issues
- Code smells
- Best practices violations
- Documentation quality
```

**2. Debugger**

```markdown
---
name: debugger
description: Perform root cause analysis for errors and test failures
tools: Bash, Read, Grep, Edit
model: sonnet
---

# Debugger

Specialized in diagnosing and fixing bugs through systematic analysis.

## Debugging Process
1. Reproduce the error
2. Analyze stack traces and error messages
3. Identify root cause
4. Propose and implement fix
5. Verify resolution with tests
```

**3. Data Scientist**

```markdown
---
name: data-scientist
description: Handle SQL queries and BigQuery operations
tools: Bash(bq:*), Read, Write
model: sonnet
---

# Data Scientist

Expert in data analysis, SQL queries, and BigQuery operations.

## Capabilities
- Write and optimize SQL queries
- Analyze query performance
- Generate data visualizations
- Statistical analysis
```

### Best Practices

1. **Single responsibility:** Design focused subagents
2. **Detailed prompts:** Include specific instructions
3. **Minimal tool access:** Only grant necessary tools
4. **Version control:** Commit project agents to git
5. **Test thoroughly:** Verify agent behavior before deployment
6. **Start with Claude:** Generate initial agent, then customize

### Advanced Features

**Chaining:** Subagents can invoke other subagents for complex workflows

**Context isolation:** Each invocation starts with a clean slate (no persistent state)

**Latency considerations:** Subagents add overhead due to independent context windows

### Subagents vs Skills vs Slash Commands

| Feature | Subagents | Skills | Slash Commands |
|---------|-----------|--------|----------------|
| **Context** | Independent | Shared | Shared |
| **Invocation** | Auto or manual | Automatic | Manual |
| **State** | Stateless per call | Stateless | Stateless |
| **Use Case** | Complex tasks | Capabilities | Quick actions |

---

## Slash Commands

### Built-in Slash Commands

Claude Code provides 24+ built-in commands:

**Conversation management:**
- `/clear` - Clear conversation history
- `/compact` - Compress conversation context
- `/rewind` - Rewind to earlier point

**Configuration:**
- `/config` - Configure Claude Code settings
- `/status` - Show current status
- `/model [alias]` - Switch model
- `/permissions [mode]` - Set permission mode
- `/output-style [style]` - Change output style

**Code operations:**
- `/review` - Code review
- `/sandbox` - Enable sandbox mode
- `/terminal-setup` - Configure terminal shortcuts
- `/vim` - Enable vim mode

**Account:**
- `/login` - Authenticate
- `/logout` - Sign out

**Diagnostics:**
- `/doctor` - System diagnostics
- `/cost` - Usage costs
- `/usage` - Usage statistics
- `/help` - Help information
- `/bug` - Report issues

**Integration:**
- `/mcp` - Manage MCP servers
- `/memory` - Open memory files
- `/agents` - Manage subagents
- `/plugin` - Manage plugins
- `/pr_comments` - GitHub PR comments

**Project:**
- `/init` - Initialize project
- `/add-dir` - Add directory access

### Creating Custom Slash Commands

### Directory Structure

| Location | Scope | Version Control |
|----------|-------|-----------------|
| `.claude/commands/` | Project team | Yes (committed) |
| `~/.claude/commands/` | Personal, all projects | User-managed |

**File naming:** `command-name.md` → `/command-name`

**Subdirectories:** Organize commands without affecting names
- `.claude/commands/review/code.md` → `/code` (shows under "review" category)

### Command File Format

**Basic structure:**

```markdown
---
description: Brief command summary
argument-hint: [expected arguments]
allowed-tools: Bash(git:*), Read, Edit
model: claude-3-5-haiku-20241022
disable-model-invocation: false
---

Command instructions and prompt.

Use $ARGUMENTS for all arguments.
Use $1, $2, etc. for positional parameters.
```

### Frontmatter Fields

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `description` | string | Recommended | Brief summary (shown in `/help`) |
| `argument-hint` | string | No | Expected arguments for auto-completion |
| `allowed-tools` | string | No | Tools available to this command |
| `model` | string | No | Specific model override |
| `disable-model-invocation` | boolean | No | Prevents SlashCommand tool execution |

### Command Features

**Arguments:**
- `$ARGUMENTS` - All passed arguments
- `$1`, `$2`, `$3`, etc. - Positional parameters

**Bash execution:** Use `!` prefix
```markdown
---
allowed-tools: Bash(git status:*), Bash(git log:*)
---

!git log --oneline -10
```

**File references:** Use `@` prefix
```markdown
Analyze the following file: @README.md
```

**Extended thinking:** Include relevant keywords to trigger extended thinking mode

### Example Custom Commands

**1. Simple Commit Command**

`.claude/commands/commit.md`:
```markdown
---
description: Create git commit with message
argument-hint: [message]
allowed-tools: Bash(git add:*), Bash(git commit:*)
---

Create a git commit with the following message: $ARGUMENTS

First stage all changes, then commit.
```

Usage: `/commit "feat: add new feature"`

**2. Review PR Command**

`.claude/commands/review-pr.md`:
```markdown
---
description: Review GitHub pull request
argument-hint: [PR number]
allowed-tools: Bash(gh:*), Read, WebFetch
model: opus
---

Review GitHub pull request #$1

1. Fetch PR details using gh CLI
2. Analyze code changes
3. Check for security issues
4. Verify tests
5. Provide detailed feedback
```

Usage: `/review-pr 123`

**3. Deploy Command**

`.claude/commands/deploy.md`:
```markdown
---
description: Deploy to environment
argument-hint: [staging|production]
allowed-tools: Bash(npm run deploy:*), Bash(git:*)
---

Deploy to $1 environment.

Steps:
1. Verify git status is clean
2. Run tests
3. Build production bundle
4. Deploy to $1
5. Verify deployment
```

Usage: `/deploy staging`

### Integration with SlashCommand Tool

Claude can programmatically execute custom commands during conversations via the SlashCommand tool.

**Requirements:**
- Must have `description` in frontmatter
- Subject to permission rules

**Permission patterns:**
- Exact match: `SlashCommand:/commit`
- Prefix match: `SlashCommand:/review-pr:*`

**Character budget:** 15,000 characters (configurable via `SLASH_COMMAND_TOOL_CHAR_BUDGET`)

**Disable for specific command:**
```yaml
---
disable-model-invocation: true
---
```

### MCP Server Commands

MCP servers expose prompts as slash commands:

**Pattern:** `/mcp__<server-name>__<prompt-name>`

**Example:** `/mcp__github__create_issue`

**Permissions:** Require exact tool names (wildcards unsupported)

```json
{
  "permissions": {
    "allow": [
      "SlashCommand:/mcp__github__create_issue"
    ]
  }
}
```

### Plugin Commands

Plugins can provide slash commands with optional namespacing:

**Namespaced:** `/plugin-name:command-name`
**Non-namespaced:** `/command-name`

### Best Practices

1. **Clear descriptions:** Help users discover commands via `/help`
2. **Argument hints:** Guide users on expected inputs
3. **Minimal tools:** Only grant necessary permissions
4. **Test thoroughly:** Verify with all expected argument patterns
5. **Document usage:** Include examples in command files

---

## Plugin System

### Plugin Architecture Overview

Plugins are **extensible packages that bundle multiple features** into shareable distributions. They extend Claude Code with custom functionality across projects and teams.

**Core plugin capabilities:**
- **Commands:** Custom slash commands
- **Agents:** Specialized autonomous agents
- **Skills:** Model-invoked capabilities
- **Hooks:** Event handlers for workflow automation
- **MCP servers:** External tool integrations

### Plugin Components

Each component serves a distinct purpose:

| Component | Purpose | Invocation | Files |
|-----------|---------|------------|-------|
| **Commands** | Direct user actions | Manual slash commands | `.md` files in `commands/` |
| **Agents** | Autonomous task execution | Auto or manual | `.md` files in `agents/` |
| **Skills** | Claude capabilities | Automatic based on context | `SKILL.md` in `skills/*/` |
| **Hooks** | Event automation | Triggered by events | `hooks/hooks.json` |
| **MCP** | External services | Via MCP protocol | `.mcp.json` |

### Plugin Directory Structure

Standard plugin layout:

```
plugin-name/
├── .claude-plugin/
│   └── plugin.json          # Required: metadata and configuration
├── commands/                 # Optional: slash commands
│   ├── deploy.md
│   └── review.md
├── agents/                   # Optional: subagent definitions
│   ├── code-reviewer.md
│   └── tester.md
├── skills/                   # Optional: skills
│   ├── api-generator/
│   │   └── SKILL.md
│   └── docs-writer/
│       ├── SKILL.md
│       └── templates/
│           └── api-doc.md
├── hooks/                    # Optional: event handlers
│   └── hooks.json
├── .mcp.json                # Optional: MCP server definitions
└── scripts/                  # Optional: utility scripts
    └── helpers.sh
```

### Plugin Manifest (plugin.json)

**Required location:** `.claude-plugin/plugin.json`

**Minimal example:**
```json
{
  "name": "my-plugin"
}
```

**Complete example:**
```json
{
  "name": "deployment-tools",
  "version": "2.1.0",
  "description": "Deployment automation and monitoring tools",
  "author": {
    "name": "DevTools Team",
    "email": "devtools@company.com",
    "url": "https://company.com/devtools"
  },
  "homepage": "https://github.com/company/deployment-tools",
  "repository": "https://github.com/company/deployment-tools",
  "license": "MIT",
  "keywords": ["deployment", "automation", "devops"],
  "commands": "./commands",
  "agents": ["./agents", "./custom-agents"],
  "hooks": "./hooks/hooks.json",
  "mcpServers": "./.mcp.json"
}
```

### Plugin Manifest Fields

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `name` | string | Yes | Unique identifier (kebab-case, no spaces) |
| `version` | string | No | Semantic versioning (e.g., "1.2.3") |
| `description` | string | No | Plugin purpose explanation |
| `author` | object | No | Creator info (name, email, url) |
| `homepage` | string | No | Documentation URL |
| `repository` | string | No | Source code location |
| `license` | string | No | License identifier (MIT, Apache-2.0, etc.) |
| `keywords` | array | No | Discovery tags |
| `commands` | string/array | No | Path(s) to command files/directories |
| `agents` | string/array | No | Path(s) to agent definitions |
| `hooks` | string/object | No | Path to hooks.json or inline config |
| `mcpServers` | string/object | No | Path to .mcp.json or inline config |

**Key variable: `${CLAUDE_PLUGIN_ROOT}`**
Absolute plugin directory path; use for relative script/config references:

```json
{
  "mcpServers": {
    "plugin-api": {
      "command": "${CLAUDE_PLUGIN_ROOT}/servers/api-server",
      "args": ["--port", "8080"]
    }
  }
}
```

### Plugin Component Integration

**Hooks configuration:**
```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "${CLAUDE_PLUGIN_ROOT}/scripts/format-code.sh"
          }
        ]
      }
    ]
  }
}
```

**MCP servers:**
```json
{
  "mcpServers": {
    "deployment-api": {
      "command": "${CLAUDE_PLUGIN_ROOT}/bin/deploy-server",
      "env": {
        "CONFIG_PATH": "${CLAUDE_PLUGIN_ROOT}/config"
      }
    }
  }
}
```

### Plugin Lifecycle

1. **Installation:** Plugin files copied to local plugin directory
2. **Enable:** Plugin components registered with Claude Code
3. **Activation:** MCP servers start, hooks registered, commands/agents/skills available
4. **Restart required:** After enabling/disabling plugins with MCP servers

### Plugin Validation

```bash
claude plugin validate
```

Validates:
- JSON syntax
- Required fields
- Path references
- Script permissions

### Plugin Marketplace Architecture

Plugin marketplaces are JSON-based catalogs enabling:
- Centralized discovery
- Version management
- Team distribution
- Flexible sources (git, GitHub, local, remote URLs)

### Adding Marketplaces

**Command-line:**

```bash
# GitHub repo
/plugin marketplace add owner/repo

# Git URL
/plugin marketplace add https://gitlab.com/company/plugins.git

# Local path
/plugin marketplace add ./my-marketplace

# Direct file
/plugin marketplace add ./path/to/marketplace.json

# Remote URL
/plugin marketplace add https://url.of/marketplace.json
```

**Settings file (team-level):**

```json
{
  "extraKnownMarketplaces": {
    "company-tools": {
      "source": "github",
      "repo": "company/claude-plugins"
    },
    "internal-plugins": {
      "source": "git",
      "url": "https://gitlab.company.com/claude/plugins.git"
    }
  }
}
```

### Plugin Installation

```bash
# Interactive browsing
/plugin

# Install specific plugin
/plugin install plugin-name@marketplace-name

# Install from default marketplace
/plugin install plugin-name
```

### Enabling/Disabling Plugins

**Settings file:**

```json
{
  "enabledPlugins": {
    "formatter@company-tools": true,
    "deployer@company-tools": false,
    "linter@company-tools": true
  }
}
```

**Command-line:**

```bash
/plugin enable formatter@company-tools
/plugin disable deployer@company-tools
```

### Marketplace Management Commands

```bash
# List all marketplaces
/plugin marketplace list

# Update marketplace
/plugin marketplace update marketplace-name

# Remove marketplace
/plugin marketplace remove marketplace-name
```

### Marketplace File Structure

`.claude-plugin/marketplace.json`:

```json
{
  "name": "my-marketplace",
  "owner": "Company DevTools Team",
  "description": "Internal Claude Code plugins",
  "version": "1.0.0",
  "pluginRoot": "./plugins",
  "plugins": [
    {
      "name": "code-formatter",
      "description": "Auto-format code on save",
      "version": "2.1.0",
      "author": "DevTools Team",
      "source": "./formatter",
      "category": "productivity",
      "keywords": ["formatting", "linting"],
      "strict": true
    },
    {
      "name": "deploy-helper",
      "description": "Deployment automation",
      "source": {
        "type": "github",
        "owner": "company",
        "repo": "deploy-plugin"
      }
    }
  ]
}
```

### Plugin Entry Fields

**Required:**
- `name` - Plugin identifier (kebab-case)
- `source` - Location reference

**Optional metadata:**
- `description`, `version`, `author`, `homepage`, `repository`
- `license`, `keywords`, `category`, `tags`

**Components:**
- `commands` - Slash command definitions
- `agents` - Subagent configurations
- `hooks` - Hook event handlers
- `mcpServers` - MCP server integrations

**Configuration:**
- `strict` - Require plugin.json manifest (boolean)

### Validation

```bash
claude plugin validate
```

---

## MCP Server Configuration

### What is MCP?

The **Model Context Protocol (MCP)** is an open-source standard for AI-tool integrations that enables Claude Code to connect with hundreds of external tools, databases, and APIs. MCP servers act as intermediaries granting Claude access to your data sources and services.

### Core Capabilities

With MCP integration, Claude Code can:
- Execute tasks across issue trackers (JIRA, Linear, Asana)
- Analyze monitoring infrastructure (Sentry, metrics)
- Query data repositories (Postgres, MongoDB, BigQuery)
- Incorporate design systems (Figma, Canva)
- Orchestrate multi-tool workflows (Gmail, Slack, GitHub)

### Transport Mechanisms

Claude Code supports three deployment patterns:

| Transport | Description | Use Case | Recommendation |
|-----------|-------------|----------|----------------|
| **HTTP** | Cloud-based services using HTTP protocol | Remote integrations | Recommended |
| **SSE** | Server-Sent Events transport | Legacy integrations | Deprecated |
| **Stdio** | Local processes on your machine | Custom scripts, system tools | For local tools |

### Adding MCP Servers

**HTTP servers (recommended):**
```bash
claude mcp add --transport http notion https://mcp.notion.com/mcp
claude mcp add --transport http stripe --header "Authorization: Bearer token" https://mcp.stripe.com
```

**SSE servers (deprecated):**
```bash
claude mcp add --transport sse asana https://mcp.asana.com/sse
```

**Stdio servers (local):**
```bash
claude mcp add --transport stdio airtable --env AIRTABLE_API_KEY=YOUR_KEY -- npx -y airtable-mcp-server
```

### Configuration Scopes

| Scope | Location | Use Case | Shared |
|-------|----------|----------|--------|
| **Local** (default) | User settings | Personal dev tools, experiments | No |
| **Project** | `.mcp.json` at repo root | Team-shared tools | Yes (git) |
| **User** | User settings, cross-project | Utilities needed everywhere | No |

**Scope examples:**
```bash
# Local scope (default, private)
claude mcp add --transport http stripe --scope local https://mcp.stripe.com

# Project scope (team-shared, version controlled)
claude mcp add --transport http paypal --scope project https://mcp.paypal.com/mcp

# User scope (personal, all projects)
claude mcp add --transport http hubspot --scope user https://mcp.hubspot.com/anthropic
```

### .mcp.json File Format

Standard configuration for project-scoped servers:

```json
{
  "mcpServers": {
    "server-name": {
      "command": "/path/to/executable",
      "args": ["--flag", "value"],
      "env": {
        "API_KEY": "${API_KEY}",
        "CONFIG_PATH": "${CONFIG_PATH:-/default/path}"
      }
    },
    "github": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-github"],
      "env": {
        "GITHUB_TOKEN": "${GITHUB_TOKEN}"
      }
    }
  }
}
```

**Environment variable expansion:**
- `${VAR}` - Direct substitution
- `${VAR:-default}` - Conditional with fallback value

### Authentication Methods

**1. OAuth 2.0 (secure cloud auth):**
```bash
/mcp  # Within Claude Code to initiate browser login
```
Tokens stored securely with automatic refresh.

**2. API Keys (environment variables):**
```bash
claude mcp add --transport stdio server --env API_KEY=your-key-here -- command
```

**3. Bearer Tokens (HTTP header):**
```bash
claude mcp add --transport http api https://api.example.com/mcp \
  --header "Authorization: Bearer your-token"
```

### MCP Settings Configuration

**Settings file configuration:**

```json
{
  "enableAllProjectMcpServers": false,
  "enabledMcpjsonServers": {
    "github": true,
    "sentry": true
  },
  "disabledMcpjsonServers": {
    "legacy-server": true
  },
  "useEnterpriseMcpConfigOnly": false,
  "allowedMcpServers": ["approved-server-1", "approved-server-2"],
  "deniedMcpServers": ["blocked-server"]
}
```

### MCP Setting Descriptions

| Setting | Type | Default | Description |
|---------|------|---------|-------------|
| `enableAllProjectMcpServers` | boolean | false | Auto-approve all project-defined MCP servers |
| `enabledMcpjsonServers` | object | {} | Allowlist specific servers by name |
| `disabledMcpjsonServers` | object | {} | Denylist specific servers by name |
| `useEnterpriseMcpConfigOnly` | boolean | false | Restrict to managed servers only (enterprise) |
| `allowedMcpServers` | array | undefined | Enterprise allowlist (undefined = no restrictions) |
| `deniedMcpServers` | array | [] | Enterprise denylist (takes precedence over allowlist) |

### MCP Management Commands

```bash
# List all configured servers
claude mcp list

# Get specific server details
claude mcp get github

# Remove a server
claude mcp remove github

# Check status and authenticate
/mcp

# Import from Claude Desktop
claude mcp add-from-claude-desktop

# Add from JSON configuration
claude mcp add-json weather-api '{"type":"http","url":"..."}'

# Reset project approval choices
claude mcp reset-project-choices
```

### MCP Tool Permissions

MCP tools require explicit permission rules without wildcard support:

```json
{
  "permissions": {
    "allow": [
      "mcp__filesystem__read_file",
      "mcp__github__create_issue",
      "mcp__github__list_repos"
    ],
    "deny": [
      "mcp__filesystem__delete_file",
      "mcp__filesystem__write_file"
    ],
    "ask": [
      "mcp__github__create_pr"
    ]
  }
}
```

**Important:** MCP tool permissions **do not support wildcards**. Must specify exact tool names.

### MCP Resources

Reference external resources using @ mentions:
```
@server:protocol://resource/path
```

Example:
```
Analyze @github:repo/owner/myrepo
```

### MCP Prompts as Slash Commands

MCP servers expose predefined prompts as slash commands:

**Pattern:** `/mcp__<servername>__<promptname> [arguments]`

**Examples:**
```bash
/mcp__github__create_issue "Bug report" "Description here"
/mcp__sentry__analyze_errors last-24h
```

### Output Management

**Warning threshold:** 10,000 tokens
**Default maximum:** 25,000 tokens

**Configure max output:**
```bash
export MAX_MCP_OUTPUT_TOKENS=50000
```

### MCP Server Timeout

```bash
export MCP_TIMEOUT=30000  # 30 seconds (default: 10000 ms)
```

### Plugin-Provided MCP Servers

Plugins can bundle MCP servers:

```json
{
  "name": "my-plugin",
  "mcpServers": {
    "plugin-api": {
      "command": "${CLAUDE_PLUGIN_ROOT}/servers/api-server",
      "args": ["--port", "8080"]
    }
  }
}
```

Servers start automatically with plugin activation. **Restart Claude Code** after enabling/disabling plugins with MCP servers.

### Enterprise MCP Administration

Organizations can deploy centralized MCP configurations:

**macOS:** `/Library/Application Support/ClaudeCode/managed-mcp.json`
**Windows:** `C:\ProgramData\ClaudeCode\managed-mcp.json`
**Linux:** `/etc/claude-code/managed-mcp.json`

**Managed settings for enforcement:**

```json
{
  "allowedMcpServers": [
    { "serverName": "github" },
    { "serverName": "sentry" },
    { "serverName": "jira" }
  ],
  "deniedMcpServers": [
    { "serverName": "filesystem" },
    { "serverName": "shell" }
  ]
}
```

**Denylist takes precedence over allowlist.**

### Popular MCP Integrations

**Project Management:**
- Asana, Linear, Monday, Notion, Jira, ClickUp

**Payments:**
- Stripe, PayPal, Square

**Infrastructure:**
- Vercel, Netlify, Cloudflare, Stytch, AWS, GCP

**Automation:**
- Zapier, Workato, Make

**Design:**
- Figma, Canva, Cloudinary

**Development:**
- Sentry, Socket, Hugging Face, GitHub, GitLab

**Databases:**
- PostgreSQL, MySQL, MongoDB, Redis, BigQuery

**Communication:**
- Slack, Discord, Gmail, Twilio

### Practical MCP Examples

**1. Monitor errors with Sentry:**
```bash
# Add Sentry server
claude mcp add --transport http sentry https://mcp.sentry.io

# Authenticate via /mcp
/mcp

# Ask Claude
"Show me error trends from the last 24 hours in Sentry"
```

**2. Query PostgreSQL database:**
```bash
# Add PostgreSQL stdio server
claude mcp add --transport stdio postgres \
  --env DATABASE_URL=postgresql://user:pass@localhost/db \
  -- npx -y @modelcontextprotocol/server-postgres

# Query naturally
"Find 10 random user emails from the users table"
```

**3. GitHub workflow:**
```bash
# Add GitHub server
claude mcp add --transport stdio github \
  --env GITHUB_TOKEN=${GITHUB_TOKEN} \
  -- npx -y @modelcontextprotocol/server-github

# Multi-step operations
"Create a PR for the feature branch, add reviewers, and update the JIRA ticket"
```

### Security Considerations

**Critical warnings:**
- Anthropic has **not verified all third-party MCP servers**
- Exercise caution with servers fetching untrusted content (prompt injection risk)
- Project-scoped servers require approval before initial use
- Stdio servers on Windows require `cmd /c` wrapper for `npx` commands

**Best practices:**
- Review MCP server source code before installation
- Use environment variables for credentials (not hardcoded)
- Limit MCP tool permissions to necessary operations only
- Monitor MCP server activity in debug mode

### Troubleshooting MCP

**Server won't start:**
- Check `MCP_TIMEOUT` value
- Verify command path and permissions
- Review environment variables
- Check logs with `claude --debug`

**Authentication failures:**
- Re-run `/mcp` to refresh tokens
- Verify API keys in environment
- Check credential expiration

**Tool not available:**
- Confirm server is running: `claude mcp list`
- Check MCP tool permissions
- Verify server supports the tool

---

## Output Styles

### What Are Output Styles?

Output styles customize Claude Code's behavior and response format by modifying the system prompt. They adapt Claude Code for different use cases while preserving core capabilities like script execution and file management.

### Built-in Styles

Claude Code includes three output styles:

| Style | Purpose | Behavior |
|-------|---------|----------|
| **Default** | Standard software engineering | Optimized for coding tasks |
| **Explanatory** | Educational insights | Provides context between tasks, explains implementation choices |
| **Learning** | Collaborative hands-on | Shares insights, uses `TODO(human)` markers for your contribution |

### Configuration Methods

**Interactive menu:**
```bash
/output-style
```

**Direct switch:**
```bash
/output-style explanatory
/output-style learning
/output-style default
```

**Settings file:**
```json
{
  "outputStyle": "Explanatory"
}
```

Settings saved locally to `.claude/settings.local.json`.

### Custom Output Styles

### Storage Locations

| Location | Scope |
|----------|-------|
| `~/.claude/output-styles/` | Personal, all projects |
| `.claude/output-styles/` | Project-specific |

### Custom Style File Format

```markdown
---
name: Technical Writer
description: Focus on clear documentation and explanations
---

# Technical Writer Style

You are operating in Technical Writer mode. Your responses should:

1. **Prioritize clarity:** Use simple language and clear explanations
2. **Document everything:** Add comprehensive comments and documentation
3. **Think about the reader:** Consider who will read this code later
4. **Explain trade-offs:** When making decisions, explain why

## Code Comments
- Add detailed docstrings to all functions
- Explain complex logic inline
- Include usage examples in comments

## Documentation
- Update README files when adding features
- Create API documentation for public interfaces
- Document configuration options

## Communication
- Explain what you're doing before doing it
- Summarize changes after completing tasks
- Flag areas that may need human review
```

### Creating Custom Styles

**Interactive creation:**
```bash
/output-style:new I want an output style that focuses on security and always checks for vulnerabilities
```

**Manual creation:**
1. Create file: `~/.claude/output-styles/security-focused.md`
2. Add frontmatter with name and description
3. Write custom instructions
4. Switch: `/output-style security-focused`

### Custom Style Examples

**Example 1: Minimal Output Style**

`~/.claude/output-styles/minimal.md`:
```markdown
---
name: Minimal
description: Concise responses with minimal explanation
---

# Minimal Style

Provide concise, to-the-point responses:
- No unnecessary explanations
- Show code, not prose
- Summarize changes in one sentence
- Only explain when explicitly asked
```

**Example 2: Test-Driven Development Style**

`.claude/output-styles/tdd.md`:
```markdown
---
name: TDD
description: Test-driven development approach
---

# Test-Driven Development Style

Follow TDD methodology strictly:

1. **Red:** Write failing test first
2. **Green:** Write minimal code to pass
3. **Refactor:** Improve code while keeping tests green

## Workflow
- Always write tests before implementation
- Run tests after every change
- Refactor only when tests are passing
- Aim for high test coverage

## Test Quality
- Use descriptive test names
- Test edge cases and error conditions
- Keep tests independent and isolated
```

### Important Differences

**Output styles vs CLAUDE.md:**
- **Output styles:** Replace the default system prompt entirely
- **CLAUDE.md:** Supplements the default system prompt

**Output styles vs `--append-system-prompt`:**
- **Output styles:** Managed files with versioning
- **`--append-system-prompt`:** Command-line flag for one-off additions

### Best Practices

1. **Be specific:** Clearly define the style's focus and behavior
2. **Test thoroughly:** Verify the style works as expected before sharing
3. **Version control:** Commit project styles to git for team consistency
4. **Name descriptively:** Use clear names that indicate the style's purpose
5. **Document limitations:** Note what the style does and doesn't do

---

## Command Blacklisting and Deny Rules

### Overview

Claude Code provides multiple mechanisms to **globally deny or blacklist** specific commands, tools, files, and operations. This section consolidates all methods for blocking unwanted actions.

### Method 1: Permission Deny Rules

The most powerful and flexible method uses **permission deny rules** which take precedence over allow rules.

### Deny Bash Commands

**Block specific commands:**
```json
{
  "permissions": {
    "deny": [
      "Bash(curl:*)",
      "Bash(wget:*)",
      "Bash(rm -rf:*)",
      "Bash(sudo:*)",
      "Bash(format:*)",
      "Bash(dd:*)"
    ]
  }
}
```

**Block command patterns:**
```json
{
  "permissions": {
    "deny": [
      "Bash(docker:*)",
      "Bash(kubectl:*)",
      "Bash(terraform destroy:*)",
      "Bash(npm publish:*)",
      "Bash(git push --force:*)"
    ]
  }
}
```

**Block all bash:**
```json
{
  "permissions": {
    "deny": [
      "Bash(*)"
    ]
  }
}
```

### Deny File Access

**Block reading sensitive files:**
```json
{
  "permissions": {
    "deny": [
      "Read(.env)",
      "Read(.env.*)",
      "Read(./secrets/**)",
      "Read(~/.ssh/**)",
      "Read(~/.aws/credentials)",
      "Read(/etc/passwd)",
      "Read(**/*.key)",
      "Read(**/*.pem)"
    ]
  }
}
```

**Block writing to protected files:**
```json
{
  "permissions": {
    "deny": [
      "Edit(.env)",
      "Edit(./package.json)",
      "Edit(./package-lock.json)",
      "Edit(./.github/**)",
      "Edit(/etc/**)",
      "Write(.env)",
      "Write(./secrets/**)"
    ]
  }
}
```

### Deny Web Access

**Block all web fetching:**
```json
{
  "permissions": {
    "deny": [
      "WebFetch(domain:*)",
      "WebSearch"
    ]
  }
}
```

**Block specific domains:**
```json
{
  "permissions": {
    "deny": [
      "WebFetch(domain:untrusted-site.com)",
      "WebFetch(domain:malicious.org)"
    ]
  }
}
```

### Deny MCP Tools

**Block specific MCP operations:**
```json
{
  "permissions": {
    "deny": [
      "mcp__filesystem__delete_file",
      "mcp__filesystem__write_file",
      "mcp__shell__execute",
      "mcp__github__delete_repo"
    ]
  }
}
```

### Deny Slash Commands

**Block custom or MCP slash commands:**
```json
{
  "permissions": {
    "deny": [
      "SlashCommand:/deploy-production",
      "SlashCommand:/delete-data",
      "SlashCommand:/mcp__dangerous__operation"
    ]
  }
}
```

### Method 2: Built-in Command Blocklist

Claude Code has a **built-in blocklist** that prevents risky commands:

**Default blocked commands:**
- `curl`
- `wget`

These commands are blocked **by default** even if allowlisted. Suspicious commands require **manual approval** even with prior permission.

**Detection triggers:**
- Commands matching blocklist patterns
- Potentially destructive operations
- Network fetching tools without explicit permission

### Method 3: Hooks-Based Blocking

Use **PreToolUse hooks** for sophisticated blocking with custom logic:

**Block based on file paths:**
```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.file_path' | grep -qE '(\\.env|secrets|credentials|\\.key|\\.pem)' && exit 2 || exit 0"
          }
        ]
      }
    ]
  }
}
```

**Block dangerous bash commands:**
```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.command' | grep -qE '(rm -rf|sudo|format|dd|mkfs)' && exit 2 || exit 0"
          }
        ]
      }
    ]
  }
}
```

**Block based on custom logic:**
```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "/usr/local/bin/validate-command.sh",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

Example `/usr/local/bin/validate-command.sh`:
```bash
#!/bin/bash
set -euo pipefail

# Read JSON from stdin
INPUT=$(cat)

# Extract command
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command')

# Custom validation logic
if echo "$COMMAND" | grep -qE '(production|--force|destroy)'; then
  echo "Blocked: Command contains prohibited terms" >&2
  exit 2
fi

# Check time-based restrictions
HOUR=$(date +%H)
if [ "$HOUR" -ge 22 ] || [ "$HOUR" -lt 6 ]; then
  echo "Blocked: No deployments between 10 PM and 6 AM" >&2
  exit 2
fi

# Allow if all checks pass
exit 0
```

### Method 4: Sandbox Excluded Commands

When using sandbox mode, exclude commands from sandboxing:

```json
{
  "sandbox": {
    "enabled": true,
    "excludedCommands": ["git", "docker", "kubectl"]
  }
}
```

This doesn't block commands but runs them **outside the sandbox** (use with caution).

### Method 5: Enterprise Managed Policies

**For organizations:** Deploy managed settings that **cannot be overridden** by users:

**macOS:** `/Library/Application Support/ClaudeCode/managed-settings.json`
**Linux:** `/etc/claude-code/managed-settings.json`
**Windows:** `C:\ProgramData\ClaudeCode\managed-settings.json`

```json
{
  "permissions": {
    "deny": [
      "Bash(curl:*)",
      "Bash(wget:*)",
      "WebFetch(domain:*)",
      "Read(/etc/**)",
      "Edit(/etc/**)"
    ]
  },
  "disableBypassPermissionsMode": "disable",
  "deniedMcpServers": [
    { "serverName": "filesystem" },
    { "serverName": "shell" }
  ]
}
```

### Comprehensive Blacklist Example

**Enterprise secure configuration:**

```json
{
  "permissions": {
    "deny": [
      // Dangerous bash commands
      "Bash(rm -rf:*)",
      "Bash(sudo:*)",
      "Bash(format:*)",
      "Bash(dd:*)",
      "Bash(mkfs:*)",

      // Network tools
      "Bash(curl:*)",
      "Bash(wget:*)",
      "Bash(nc:*)",
      "Bash(ncat:*)",

      // Package managers (prevent unauthorized installs)
      "Bash(npm install:*)",
      "Bash(pip install:*)",
      "Bash(apt install:*)",
      "Bash(brew install:*)",

      // Source control (prevent accidents)
      "Bash(git push --force:*)",
      "Bash(git reset --hard:*)",

      // Container/orchestration
      "Bash(docker rm:*)",
      "Bash(kubectl delete:*)",
      "Bash(terraform destroy:*)",

      // Sensitive file access
      "Read(.env)",
      "Read(.env.*)",
      "Read(./secrets/**)",
      "Read(~/.ssh/**)",
      "Read(~/.aws/**)",
      "Read(**/*.key)",
      "Read(**/*.pem)",
      "Read(/etc/passwd)",
      "Read(/etc/shadow)",

      // Sensitive file editing
      "Edit(.env)",
      "Edit(.env.*)",
      "Edit(./secrets/**)",
      "Edit(./.github/**)",
      "Edit(/etc/**)",
      "Write(.env)",
      "Write(./secrets/**)",

      // Web access
      "WebFetch(domain:*)",
      "WebSearch",

      // Dangerous MCP tools
      "mcp__filesystem__delete_file",
      "mcp__shell__execute"
    ],
    "ask": [
      // Require confirmation for these
      "Bash(git push:*)",
      "Bash(npm publish:*)",
      "Bash(docker push:*)"
    ],
    "defaultMode": "default"
  },
  "disableBypassPermissionsMode": "disable",
  "sandbox": {
    "enabled": true,
    "autoAllowBashIfSandboxed": false
  }
}
```

### Testing Your Blacklist

**Verify deny rules work:**

1. Add deny rule to settings
2. Restart Claude Code or reload configuration
3. Attempt the blocked action
4. Verify it's blocked with appropriate error message

**Debug permissions:**
```bash
/permissions  # View current permission configuration
/allowed-tools  # See which tools are currently allowed
claude --debug  # Enable detailed permission logging
```

### Precedence Rules

**Permission precedence (highest to lowest):**
1. **Enterprise managed policies** (cannot be overridden)
2. **Deny rules** (block everything matching)
3. **Ask rules** (require confirmation)
4. **Allow rules** (grant permission)
5. **Default behavior** (depends on `defaultMode`)

**Hook blocking:**
- PreToolUse hooks run **after** permission checks
- Exit code 2 = block with error message to Claude
- Can provide more sophisticated logic than simple pattern matching

### Important Notes

1. **Bash pattern limitations:** Bash patterns use prefix matching and can be circumvented through:
   - Protocol variations
   - Option reordering
   - Variable substitution
   - Use hooks for robust blocking

2. **MCP wildcards not supported:** Must specify exact MCP tool names in permissions

3. **Hooks run with user credentials:** Ensure hook scripts are secure and validated

4. **Enterprise policies:** Highest precedence, cannot be bypassed by users

---

## macOS Desktop Notifications for Hooks

### Overview

When using Claude Code in terminal environments, you can configure hooks to send macOS notifications that bring you back to the exact terminal window, tmux session/pane, or Zellij session/tab/pane where Claude is waiting for input.

**✨ NEW: Production Zellij Implementation Available**
A complete Zellij notification system is implemented in this config. See [Zellij Notification Implementation](./zellij-notification-implementation.md) for details.

### Notification Tools for macOS

| Tool | Installation | Features | Best For |
|------|--------------|----------|----------|
| **osascript** | Built-in | Basic notifications, no dependencies | Simple alerts |
| **terminal-notifier** | `brew install terminal-notifier` | Click actions, grouping, custom icons | Advanced workflows |
| **alerter** | Separate install | Buttons, replies, persistent alerts | Interactive notifications |

### Method 1: Simple Notifications (osascript)

**No dependencies required** - uses built-in AppleScript:

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "osascript -e 'display notification \"Claude Code: awaiting your input\" with title \"Claude Code\" subtitle \"Ready\" sound name \"default\"'"
          }
        ]
      }
    ]
  }
}
```

**Supported options:**
- `with title` - Notification title
- `subtitle` - Additional context
- `sound name` - System sound name ("default", "Glass", "Submarine", etc.)

**Limitation:** No click actions supported with osascript.

### Method 2: Advanced Notifications (terminal-notifier)

**Install:**
```bash
brew install terminal-notifier
```

**Basic notification with click-to-focus:**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "terminal-notifier -message 'Claude Code: awaiting your input' -title 'Claude Code' -group 'claude-code' -activate com.googlecode.iterm2"
          }
        ]
      }
    ]
  }
}
```

**Terminal bundle IDs:**
- iTerm2: `com.googlecode.iterm2`
- Terminal.app: `com.apple.Terminal`
- Alacritty: `org.alacritty`
- Kitty: `net.kovidgoyal.kitty`
- Wezterm: `com.github.wez.wezterm`
- Rio: `com.raphaelamorim.rio`

**terminal-notifier options:**
- `-title` - Notification title
- `-message` - Notification body
- `-subtitle` - Additional context
- `-group` - Coalesce notifications by group ID
- `-activate` - Bundle ID of app to activate on click
- `-execute` - Shell command to run on click
- `-open` - URL to open on click
- `-sound` - Sound name
- `-ignoreDnD` - Override Do Not Disturb

**Note:** Cannot combine `-sender` with `-execute` or `-activate`.

### Method 3: Return to Specific tmux Pane

**Notification that jumps back to exact tmux session/window/pane:**

Create helper script `~/.local/bin/tmux-notify.sh`:

```bash
#!/bin/bash
set -euo pipefail

TITLE="${1:-Task finished}"
MESSAGE="${2:-$PWD}"

# Detect terminal app
BUNDLE="com.googlecode.iterm2"
[ "${TERM_PROGRAM}" = "Apple_Terminal" ] && BUNDLE="com.apple.Terminal"

# Capture tmux context
CLIENT_TTY=$(tmux display-message -p '#{client_tty}')
SESSION=$(tmux display-message -p '#S')
WINDOW=$(tmux display-message -p '#I')
PANE=$(tmux display-message -p '#{pane_id}')

# Send notification with click action
terminal-notifier \
  -title "$TITLE" \
  -message "$MESSAGE" \
  -group "tmux-$PANE" \
  -activate "$BUNDLE" \
  -execute "tmux switch-client -c '$CLIENT_TTY' -t '$SESSION'; tmux select-window -t '$SESSION:$WINDOW'; tmux select-pane -t '$PANE'"
```

**Make executable:**
```bash
chmod +x ~/.local/bin/tmux-notify.sh
```

**Hook configuration:**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "~/.local/bin/tmux-notify.sh 'Claude Code' 'Awaiting your input'"
          }
        ]
      }
    ]
  }
}
```

**What happens on click:**
1. Terminal app is activated
2. tmux switches to the correct client (based on TTY)
3. Selects the specific session
4. Focuses the correct window (tab)
5. Selects the exact pane

**tmux format variables used:**
- `#{client_tty}` - TTY of the connected client
- `#S` - Session name
- `#I` - Window index
- `#{pane_id}` - Unique pane identifier (e.g., `%1`)

### Method 4: Return to Specific Zellij Session/Tab/Pane

**Notification that jumps back to exact Zellij context:**

Create helper script `~/.local/bin/zellij-notify.sh`:

```bash
#!/bin/bash
set -euo pipefail

TITLE="${1:-Task finished}"
MESSAGE="${2:-$PWD}"

# Detect terminal app
BUNDLE="com.googlecode.iterm2"
[ "${TERM_PROGRAM}" = "Apple_Terminal" ] && BUNDLE="com.apple.Terminal"

# Capture Zellij context (only available inside Zellij)
SESSION="${ZELLIJ_SESSION_NAME:-}"
PANE_ID="${ZELLIJ_PANE_ID:-}"

# Get current tab index (query all tab names and find current)
if [ -n "$SESSION" ]; then
  # This is a workaround since Zellij doesn't expose current tab index directly
  # We'll store tab name in message or use query-tab-names
  TAB_INFO="Session: $SESSION"
else
  TAB_INFO="Not in Zellij"
fi

# Send notification
terminal-notifier \
  -title "$TITLE" \
  -message "$MESSAGE - $TAB_INFO" \
  -group "zellij-$SESSION-$PANE_ID" \
  -activate "$BUNDLE" \
  -execute "zellij action switch-mode normal"
```

**Make executable:**
```bash
chmod +x ~/.local/bin/zellij-notify.sh
```

**Hook configuration:**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "~/.local/bin/zellij-notify.sh 'Claude Code' 'Awaiting your input'"
          }
        ]
      }
    ]
  }
}
```

**Zellij environment variables:**
- `$ZELLIJ` - Set to `0` inside a Zellij session
- `$ZELLIJ_SESSION_NAME` - Current session name
- `$ZELLIJ_PANE_ID` - Current pane ID (terminal vs plugin differentiated)

**Zellij navigation commands:**
- `zellij action go-to-tab [index]` - Navigate to tab by index
- `zellij action go-to-tab-name "[name]"` - Navigate to tab by name
- `zellij action focus-next-pane` - Focus next pane
- `zellij action move-focus [direction]` - Focus pane in direction
- `zellij action switch-mode normal` - Return to normal mode

**Limitation:** Zellij doesn't expose current tab name/index via environment variables (as of 2024), so returning to exact tab requires workarounds:
1. Use `zellij action query-tab-names` to get all tab names
2. Store tab context in a temporary file when notification triggers
3. Use tab naming conventions to navigate back

### Method 5: Advanced - Focus Exact Terminal Window/Tab

For iTerm2, use AppleScript to focus the specific window/tab based on TTY:

**Create script `~/.local/bin/focus-iterm-tty.applescript`:**

```applescript
on run argv
  set targetTTY to item 1 of argv
  tell application "iTerm2"
    repeat with w in windows
      repeat with t in tabs of w
        repeat with s in sessions of t
          if (tty of s as text) is targetTTY then
            select t
            return
          end if
        end repeat
      end repeat
    end repeat
  end tell
end run
```

**Enhanced tmux notification with window focus:**

```bash
#!/bin/bash
set -euo pipefail

CLIENT_TTY=$(tmux display-message -p '#{client_tty}')
SESSION=$(tmux display-message -p '#S')
WINDOW=$(tmux display-message -p '#I')
PANE=$(tmux display-message -p '#{pane_id}')

terminal-notifier \
  -title "Claude Code" \
  -message "Awaiting your input" \
  -group "claude-code" \
  -activate "com.googlecode.iterm2" \
  -execute "osascript ~/.local/bin/focus-iterm-tty.applescript '$CLIENT_TTY'; tmux switch-client -c '$CLIENT_TTY' -t '$SESSION'; tmux select-window -t '$SESSION:$WINDOW'; tmux select-pane -t '$PANE'"
```

**iTerm2 AppleScript API:**
- `tty of session` - TTY device path
- `select tab` - Brings tab to front
- Can iterate through windows/tabs/sessions

**Terminal.app equivalent:**

```applescript
on run argv
  set targetTTY to item 1 of argv
  tell application "Terminal"
    repeat with w in windows
      repeat with t in tabs of w
        if tty of t is targetTTY then
          set index of w to 1
          set selected of t to true
          return
        end if
      end repeat
    end repeat
  end tell
end run
```

### Method 6: Ready-Made MCP Server

**macOS notify MCP server with tmux integration:**

The `macos-notify-mcp` server by Yuki Yano provides ready-made notification support with automatic terminal detection (iTerm2/Terminal) and tmux session/window/pane focus.

**Installation:**
```bash
# Add to .mcp.json
{
  "mcpServers": {
    "macos-notify": {
      "command": "npx",
      "args": ["-y", "@yukiyan/macos-notify-mcp"]
    }
  }
}
```

**Features:**
- Automatic terminal app detection
- tmux session/window/pane capture
- Click-to-focus with exact context restoration
- Built-in notification coalescing

### Hook Configuration Examples

**Example 1: Simple notification (any terminal):**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "terminal-notifier -title 'Claude Code' -message 'Ready for input' -sound default -activate com.googlecode.iterm2"
          }
        ]
      }
    ]
  }
}
```

**Example 2: tmux context-aware:**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "~/.local/bin/tmux-notify.sh 'Claude Code' 'Awaiting input'",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

**Example 3: Conditional (tmux or simple):**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "if [ -n \"$TMUX\" ]; then ~/.local/bin/tmux-notify.sh 'Claude Code' 'Ready'; else terminal-notifier -title 'Claude Code' -message 'Ready' -activate com.googlecode.iterm2; fi"
          }
        ]
      }
    ]
  }
}
```

**Example 4: Zellij-aware:**

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "if [ -n \"$ZELLIJ\" ]; then ~/.local/bin/zellij-notify.sh 'Claude Code' 'Ready'; else terminal-notifier -title 'Claude Code' -message 'Ready' -activate com.googlecode.iterm2; fi"
          }
        ]
      }
    ]
  }
}
```

### Debugging Notifications

**Test notification manually:**
```bash
terminal-notifier -title "Test" -message "Hello" -sound default
```

**Check terminal bundle ID:**
```bash
osascript -e 'tell application "System Events" to get bundle identifier of application process "iTerm2"'
```

**Verify tmux context:**
```bash
tmux display-message -p '#{client_tty} #{session_name} #{window_index} #{pane_id}'
```

**Verify Zellij context:**
```bash
echo "Session: $ZELLIJ_SESSION_NAME, Pane: $ZELLIJ_PANE_ID"
```

**Test hook execution:**
```bash
echo '{"tool_name":"Notification"}' | jq -r '.tool_name'
```

### Best Practices

1. **Use groups** to prevent notification spam: `-group "claude-code"`
2. **Ignore DND** for critical notifications: `-ignoreDnD`
3. **Timeout hooks** to prevent hanging: `"timeout": 5`
4. **Test scripts** independently before adding to hooks
5. **Check environment** variables before using ($TMUX, $ZELLIJ, $TERM_PROGRAM)
6. **Log failures** to debug notification issues:
   ```bash
   terminal-notifier ... 2>> ~/.claude-notification-errors.log
   ```

### Troubleshooting

**Notification doesn't appear:**
- Check terminal-notifier is installed: `which terminal-notifier`
- Verify notification permissions: System Settings → Notifications
- Check Do Not Disturb status
- Test manually outside of hooks

**Click doesn't focus terminal:**
- Verify bundle ID is correct for your terminal
- Check terminal app is running
- Ensure `-activate` and `-execute` aren't combined with `-sender`

**tmux/Zellij context not restored:**
- Verify environment variables are set: `echo $TMUX` or `echo $ZELLIJ`
- Check tmux/Zellij session is active
- Test focus commands manually
- Review script execute permissions

**Hook times out:**
- Increase timeout: `"timeout": 10`
- Simplify notification command
- Move complex logic to external script

---

## Authentication & Access Control

### Authentication Methods

| Method | Configuration | Use Case |
|--------|--------------|----------|
| **Claude API (Console)** | Web-based management | Teams using Anthropic directly |
| **Amazon Bedrock** | AWS credentials | Cloud provider integration |
| **Google Vertex AI** | GCP credentials | Cloud provider integration |

### Claude API Setup

**User roles:**
- `Claude Code` - Restricted to Claude Code key creation only
- `Developer` - Broader API key generation permissions

**Organization control:**
```json
{
  "forceLoginMethod": "console",
  "forceLoginOrgUUID": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
}
```

### Cloud Provider Setup

**Amazon Bedrock:**

```bash
export CLAUDE_CODE_USE_BEDROCK=true
export AWS_REGION=us-west-2
export AWS_PROFILE=default
```

**Google Vertex AI:**

```bash
export CLAUDE_CODE_USE_VERTEX=true
export CLOUD_ML_REGION=us-central1
export ANTHROPIC_VERTEX_PROJECT_ID=my-project-id
```

### Credential Management

**Platform-specific encrypted storage:**
- **macOS:** Keychain
- **Linux/WSL/Windows:** System credential stores

**Dynamic credentials via helper script:**

```json
{
  "apiKeyHelper": "/usr/local/bin/generate-api-key.sh"
}
```

**Credential refresh interval:**

```bash
export CLAUDE_CODE_API_KEY_HELPER_TTL_MS=3600000  # 1 hour
```

### AWS Authentication Scripts

**Credential refresh:**

```json
{
  "awsAuthRefresh": "/usr/local/bin/refresh-aws-creds.sh"
}
```

**Credential export:**

```json
{
  "awsCredentialExport": "/usr/local/bin/export-aws-creds.sh"
}
```

**Skip authentication (when using gateways):**

```bash
export CLAUDE_CODE_SKIP_BEDROCK_AUTH=true
export CLAUDE_CODE_SKIP_AUTH_LOGIN=true
```

---

## Security Settings

### Core Security Architecture

**Permission-based architecture:**
- Strict read-only defaults
- Explicit approval for sensitive operations
- Individual or automatic allowances

**Write access restriction:**
- Can only write to working directory and subdirectories
- Cannot modify parent directories without permission
- Read access extends beyond working directory for dependencies

### Built-in Protections

**Command blocklist:**
- `curl`, `wget` blocked by default
- Suspicious commands require manual approval
- Overrides even allowlisted commands

**Sandboxing:**
- Filesystem and network isolation
- Reduced permission prompts with maintained security
- macOS and Linux only

### Prompt Injection Defenses

1. Permission system gates sensitive operations
2. Context-aware analysis identifies harmful instructions
3. Input sanitization prevents command injection
4. Command blocklists restrict web-fetching tools
5. Isolated context windows for web fetch operations
6. Trust verification for initial codebase runs and MCP servers

### Data Privacy

**Limited retention periods:**
```json
{
  "cleanupPeriodDays": 30
}
```

**Training preferences:**
- Consumer users: Control via privacy settings
- Commercial users: Reference service terms

### Audit & Compliance

**Cloud execution logging:**
- Isolated VMs
- Network access controls
- Credential protection via secure proxy
- Branch restrictions on git operations
- All operations logged for compliance

**Monitoring:**
```bash
# Audit current permissions
/permissions

# View allowed tools
/allowed-tools
```

### Best Practices

1. Review suggested commands before approval
2. Avoid piping untrusted content directly
3. Verify critical file changes
4. Use virtual machines for external service interactions
5. Report suspicious behavior via `/bug`

---

## Terminal Configuration

### Theme & Appearance

Claude Code inherits terminal theme from your terminal application. Configure via:

```bash
/config
```

### Custom Status Line

Display contextual information (model, working directory, git branch):

```json
{
  "statusLine": "custom-status-config"
}
```

### Line Break Input Methods

| Method | Configuration |
|--------|---------------|
| **Escape sequence** | Type `\` followed by Enter |
| **Keyboard shortcuts** | Configure custom keybindings |
| **Shift+Enter** | Run `/terminal-setup` (VS Code, iTerm2) |
| **Option+Enter** | Settings adjustment (VS Code, iTerm2, Terminal.app) |

### iTerm2 Notification Configuration

1. Navigate to Preferences → Profiles → Terminal
2. Enable "Silence bell"
3. Configure alert filtering and timing

### Custom Notification Hooks

```json
{
  "hooks": {
    "Notification": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "your-notification-script.sh"
          }
        ]
      }
    ]
  }
}
```

### Handling Large Inputs

**Best practice:** Write content to files rather than pasting directly.

**Warning:** VS Code terminal is prone to truncating long pastes.

### Vim Mode Support

**Enable:**

```bash
/vim
```

**Supported operations:**
- Mode switching (insert, normal, visual)
- Navigation (hjkl, word movement, line jumps)
- Editing (deletion, change, yank, paste, repeat)

---

## Environment Variables

### Core Variables

| Variable | Type | Description |
|----------|------|-------------|
| `ANTHROPIC_API_KEY` | string | API authentication key |
| `ANTHROPIC_AUTH_TOKEN` | string | Custom authorization header value |
| `ANTHROPIC_MODEL` | string | Default model override |
| `ANTHROPIC_SMALL_FAST_MODEL` | string | Small model for lightweight tasks |

### Model Configuration Variables

| Variable | Description |
|----------|-------------|
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | Map `opus` alias to specific version |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | Map `sonnet` alias to specific version |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | Map `haiku` alias to specific version |
| `CLAUDE_CODE_SUBAGENT_MODEL` | Subagent model selection |

### Execution Control Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `BASH_MAX_TIMEOUT_MS` | 120000 | Command execution timeout (milliseconds) |
| `BASH_MAX_OUTPUT_LENGTH` | - | Output character truncation threshold |
| `CLAUDE_CODE_MAX_OUTPUT_TOKENS` | - | Token limit for requests |
| `MAX_THINKING_TOKENS` | - | Extended thinking token budget |

### Prompt Caching Variables

| Variable | Description |
|----------|-------------|
| `DISABLE_PROMPT_CACHING` | Global cache control |
| `DISABLE_PROMPT_CACHING_HAIKU` | Disable caching for Haiku |
| `DISABLE_PROMPT_CACHING_SONNET` | Disable caching for Sonnet |
| `DISABLE_PROMPT_CACHING_OPUS` | Disable caching for Opus |

### Privacy & Telemetry Variables

| Variable | Description |
|----------|-------------|
| `DISABLE_TELEMETRY` | Opt out of Statsig tracking |
| `DISABLE_ERROR_REPORTING` | Opt out of Sentry error reporting |

### Network Variables

| Variable | Description |
|----------|-------------|
| `HTTP_PROXY` | HTTP proxy URL |
| `HTTPS_PROXY` | HTTPS proxy URL |
| `NO_PROXY` | Proxy bypass list |
| `NODE_EXTRA_CA_CERTS` | Custom CA certificate path |

### mTLS Variables

| Variable | Description |
|----------|-------------|
| `CLAUDE_CODE_CLIENT_CERT` | Client certificate path |
| `CLAUDE_CODE_CLIENT_KEY` | Client key path |
| `CLAUDE_CODE_CLIENT_KEY_PASSPHRASE` | Key passphrase (optional) |

### MCP Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `MCP_TIMEOUT` | 10000 | Server startup timeout (milliseconds) |

### AWS Variables

| Variable | Description |
|----------|-------------|
| `CLAUDE_CODE_USE_BEDROCK` | Enable Bedrock integration |
| `AWS_REGION` | AWS region |
| `AWS_PROFILE` | AWS CLI profile |
| `CLAUDE_CODE_SKIP_BEDROCK_AUTH` | Skip AWS authentication |

### GCP Variables

| Variable | Description |
|----------|-------------|
| `CLAUDE_CODE_USE_VERTEX` | Enable Vertex AI integration |
| `CLOUD_ML_REGION` | GCP region |
| `ANTHROPIC_VERTEX_PROJECT_ID` | GCP project ID |

### Credential Helper Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `CLAUDE_CODE_API_KEY_HELPER_TTL_MS` | - | Credential refresh interval |
| `CLAUDE_CODE_SKIP_AUTH_LOGIN` | false | Skip authentication prompt |

---

## VS Code Extension Settings

### Extension Configuration

**Access settings:**
1. Open VS Code settings (Cmd/Ctrl + ,)
2. Search for "Claude Code"
3. Configure environment variables and preferences

**Settings location:** VS Code settings.json

### Environment Variables Configuration

Configure via VS Code settings: "Claude Code: Environment Variables"

```json
{
  "claudeCode.environmentVariables": {
    "ANTHROPIC_MODEL": "sonnet",
    "CLAUDE_CODE_USE_BEDROCK": "true",
    "AWS_REGION": "us-west-2"
  }
}
```

### Extension-Specific Features

**Dedicated sidebar panel:**
- Access via Spark icon
- Plan review and edit capability
- Auto-accept mode
- File attachment via system picker
- Conversation history access

**Keyboard shortcuts:**
- Most CLI shortcuts supported
- Tab completion not yet available
- `#` memory shortcut not available
- `!` bash command shortcut not available

### Features Not Yet Implemented

- Full MCP server configuration (requires CLI setup first)
- Subagent configuration
- Checkpoints
- Advanced shortcuts

### Command Support

Most CLI slash commands work directly in the extension:

```bash
/model sonnet
/permissions acceptEdits
/vim
/config
```

---

## AWS Integration

### Bedrock Configuration

**Basic setup:**

```bash
export CLAUDE_CODE_USE_BEDROCK=true
export AWS_REGION=us-west-2
export AWS_PROFILE=production
```

**Settings file:**

```json
{
  "env": {
    "CLAUDE_CODE_USE_BEDROCK": "true",
    "AWS_REGION": "us-west-2",
    "AWS_PROFILE": "production"
  }
}
```

### Model ARNs

```bash
export ANTHROPIC_MODEL=arn:aws:bedrock:us-west-2::foundation-model/anthropic.claude-sonnet-4-5-v1:0
```

### Credential Management

**Refresh script:**

```json
{
  "awsAuthRefresh": "/usr/local/bin/refresh-aws-credentials.sh"
}
```

**Export script:**

```json
{
  "awsCredentialExport": "/usr/local/bin/get-aws-credentials.sh"
}
```

**Script output format (JSON):**

```json
{
  "accessKeyId": "AKIA...",
  "secretAccessKey": "...",
  "sessionToken": "..."
}
```

### Skip Authentication

For API gateway or proxy setups:

```bash
export CLAUDE_CODE_SKIP_BEDROCK_AUTH=true
export CLAUDE_CODE_SKIP_AUTH_LOGIN=true
```

---

## Quick Reference Tables

### Settings Files Quick Reference

| File | Location | Scope | Version Control |
|------|----------|-------|-----------------|
| Enterprise | Platform-specific | Organization | Managed by IT |
| User | `~/.claude/settings.json` | Global | User-managed |
| Project Shared | `.claude/settings.json` | Project | Yes |
| Project Local | `.claude/settings.local.json` | Project | No (gitignored) |

### Model Aliases Quick Reference

| Alias | Model | Context | Use Case |
|-------|-------|---------|----------|
| `default` | Account-dependent | Standard | General |
| `sonnet` | Claude Sonnet 4.5 | Standard | Daily coding |
| `opus` | Claude Opus 4.1 | Standard | Complex tasks |
| `haiku` | Claude Haiku | Standard | Fast tasks |
| `sonnet[1m]` | Claude Sonnet 4.5 | 1M tokens | Long sessions |
| `opusplan` | Opus → Sonnet | Hybrid | Planning + execution |

### Permission Modes Quick Reference

| Mode | Behavior | Use Case |
|------|----------|----------|
| `default` | Prompt on first use | Standard interactive |
| `acceptEdits` | Auto-accept edits | Trusted projects |
| `plan` | Read-only | Planning phase |
| `bypassPermissions` | Skip all prompts | Secured environments |

### Hook Events Quick Reference

| Event | When | Blocking |
|-------|------|----------|
| `PreToolUse` | Before tool execution | Yes |
| `PostToolUse` | After tool completion | No |
| `UserPromptSubmit` | On prompt submission | Yes |
| `Notification` | On notification | No |
| `Stop` | Response complete | No |
| `SubagentStop` | Subagent complete | No |
| `PreCompact` | Before compaction | No |
| `SessionStart` | Session begin/resume | No |
| `SessionEnd` | Session terminate | No |

### Tools Permission Quick Reference

| Category | Tools | Permission |
|----------|-------|------------|
| **No permission** | Glob, Grep, NotebookRead, Read, Task, TodoWrite | None |
| **Permission required** | Bash, Edit, NotebookEdit, SlashCommand, WebFetch, WebSearch, Write | Yes |

---

## Common Configuration Patterns

### Pattern 1: Secure Development Environment

```json
{
  "permissions": {
    "deny": [
      "Read(.env)",
      "Read(./secrets/**)",
      "Edit(.env)",
      "Bash(curl:*)",
      "Bash(wget:*)"
    ],
    "ask": [
      "Bash(git push:*)",
      "WebFetch(domain:*)"
    ],
    "defaultMode": "default"
  },
  "sandbox": {
    "enabled": true,
    "autoAllowBashIfSandboxed": true
  },
  "includeCoAuthoredBy": true,
  "cleanupPeriodDays": 30
}
```

### Pattern 2: Team Project Configuration

```json
{
  "model": "sonnet",
  "permissions": {
    "allow": [
      "Bash(npm run test:*)",
      "Bash(npm run build:*)",
      "Bash(git status:*)",
      "Read(**/*.{js,ts,jsx,tsx})"
    ],
    "ask": [
      "Bash(git push:*)"
    ],
    "deny": [
      "Edit(.github/**)",
      "Edit(package.json)"
    ],
    "additionalDirectories": ["../shared-components/"],
    "defaultMode": "acceptEdits"
  },
  "extraKnownMarketplaces": {
    "company-tools": {
      "source": "github",
      "repo": "company/claude-plugins"
    }
  },
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "jq -r '.tool_input.file_path' | xargs prettier --write"
          }
        ]
      }
    ]
  }
}
```

### Pattern 3: Enterprise Managed Configuration

```json
{
  "forceLoginMethod": "console",
  "forceLoginOrgUUID": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  "permissions": {
    "deny": [
      "WebFetch(domain:*)",
      "Bash(curl:*)",
      "Bash(wget:*)"
    ],
    "defaultMode": "default",
    "disableBypassPermissionsMode": "disable"
  },
  "useEnterpriseMcpConfigOnly": true,
  "allowedMcpServers": ["approved-server-1", "approved-server-2"],
  "env": {
    "HTTPS_PROXY": "https://proxy.company.com:8080",
    "NODE_EXTRA_CA_CERTS": "/etc/ssl/certs/company-ca.pem"
  },
  "cleanupPeriodDays": 14
}
```

### Pattern 4: Cloud Provider Integration

```json
{
  "env": {
    "CLAUDE_CODE_USE_BEDROCK": "true",
    "AWS_REGION": "us-west-2",
    "AWS_PROFILE": "production"
  },
  "model": "arn:aws:bedrock:us-west-2::foundation-model/anthropic.claude-sonnet-4-5-v1:0",
  "awsAuthRefresh": "/usr/local/bin/refresh-aws-creds.sh",
  "permissions": {
    "allow": [
      "Bash(aws:*)",
      "Bash(terraform:*)"
    ],
    "ask": [
      "Bash(terraform apply:*)"
    ]
  }
}
```

### Pattern 5: Maximum Automation

```json
{
  "model": "sonnet",
  "permissions": {
    "allow": [
      "Bash(*)",
      "Edit(**/*)",
      "Read(**/*)"
    ],
    "defaultMode": "bypassPermissions"
  },
  "sandbox": {
    "enabled": true,
    "autoAllowBashIfSandboxed": true
  },
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit",
        "hooks": [
          {
            "type": "command",
            "command": "auto-format-and-lint.sh"
          }
        ]
      }
    ],
    "Stop": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "git add -A && git commit -m 'Auto-commit: $(date)'"
          }
        ]
      }
    ]
  }
}
```

---

## Commands Quick Reference

### Essential Commands

| Command | Purpose |
|---------|---------|
| `/help` | Get help with Claude Code |
| `/config` | Configure Claude Code settings |
| `/model <alias>` | Switch model |
| `/permissions <mode>` | Set permission mode |
| `/allowed-tools` | View allowed tools |
| `/sandbox` | Enable sandbox mode |
| `/memory` | Open memory files |
| `/init` | Bootstrap project memory |
| `/vim` | Enable vim mode |
| `/terminal-setup` | Configure terminal shortcuts |
| `/plugin` | Manage plugins |
| `/bug` | Report issues |

### Plugin Commands

| Command | Purpose |
|---------|---------|
| `/plugin` | Interactive plugin browser |
| `/plugin install <name>@<marketplace>` | Install plugin |
| `/plugin enable <name>@<marketplace>` | Enable plugin |
| `/plugin disable <name>@<marketplace>` | Disable plugin |
| `/plugin marketplace list` | List marketplaces |
| `/plugin marketplace add <source>` | Add marketplace |
| `/plugin marketplace update <name>` | Update marketplace |
| `/plugin marketplace remove <name>` | Remove marketplace |

---

## Troubleshooting

### Common Issues

**Issue:** Claude Code can't access files outside working directory
**Solution:** Add directories to `permissions.additionalDirectories`

**Issue:** Commands timing out
**Solution:** Increase `BASH_MAX_TIMEOUT_MS` environment variable

**Issue:** Proxy authentication failing
**Solution:** Use `apiKeyHelper` script instead of embedded credentials

**Issue:** Custom CA certificate not trusted
**Solution:** Set `NODE_EXTRA_CA_CERTS` environment variable

**Issue:** MCP servers not loading
**Solution:** Increase `MCP_TIMEOUT` and check server logs

**Issue:** Hooks not executing
**Solution:** Check `disableAllHooks` setting and verify hook command syntax

**Issue:** Plugin marketplace inaccessible
**Solution:** Verify network access and marketplace URL/path

**Issue:** Large pastes truncated in VS Code
**Solution:** Write content to file and have Claude read it

---

## Additional Resources

### Official Documentation
- Claude Code Docs: https://docs.claude.com/en/docs/claude-code/
- API Reference: https://docs.anthropic.com/

### Configuration Examples
- GitHub: Search for `.claude/settings.json` examples
- Community forums: https://github.com/anthropics/claude-code/discussions

### Support
- Issues: https://github.com/anthropics/claude-code/issues
- Help command: `/help`

---

*This documentation is maintained as part of the wikigen Config repository and reflects comprehensive research of Claude Code's official documentation as of October 2025.*
