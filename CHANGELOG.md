# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Zig 0.16 rewrite of the DeepSeek CLI integration.
- Context Compression feature (`-compress`) using fast models to reduce API costs.
- SWE Reflection Loop (`-swe-loop <N>`) for automated critique and improvement of outputs.
- Local SHA256 caching (`~/.deepseek_cache.json`) to prevent redundant API calls for static files.
- Local reference tracking (`~/.deepseek_refs.txt`) to maintain a history of context files.
- OpenRouter support (`-provider openrouter`).

### Changed
- Migrated from the initial Bash/Python wrapper to a zero-dependency compiled Zig binary.

## [0.0.1] - 2026-04-10
### Added
- Initial proof-of-concept Windows PowerShell script (`deepseek.ps1`) to bypass MCP orchestration costs in Google Antigravity.
