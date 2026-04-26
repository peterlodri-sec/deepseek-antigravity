# Troubleshooting

## `ds` command not found

Your PowerShell profile isn't loaded. Run:

```powershell
. $PROFILE
```

If that fails with "path not found":

```powershell
New-Item -Path $PROFILE -ItemType File -Force
notepad $PROFILE
```

Add the line, save, then run `. $PROFILE` again.

---

## `invalid character 'â'` error (MCP)

This is a smart quotes encoding issue from copy-pasting JSON. The fix is to retype the affected block manually rather than paste it. This is also why the direct `ds` script approach is better — no JSON config to corrupt.

---

## DeepSeek MCP error: `DEEPSEEK_API_KEY environment variable is required`

You forgot to add the key to the `env` block in `mcp_config.json`. But again — just use the `ds` script instead.

---

## `ds` works in regular PowerShell but not in Antigravity's terminal

Antigravity's built-in terminal may not auto-load your profile. Run this once per session:

```powershell
. $PROFILE
```

---

## API key error / 401 Unauthorized

Your DeepSeek API key is wrong or has expired. Get a new one at [platform.deepseek.com](https://platform.deepseek.com) and update it in `deepseek.ps1`.

---

## File not found error

Make sure you're passing the full path or are in the right directory:

```powershell
# Full path
ds -file "D:\Projects\Flumenty\research.txt" -prompt "Summarize"

# Or navigate first
cd D:\Projects\Flumenty
ds -file research.txt -prompt "Summarize"
```

---

## Whisper not found (audio workflow)

Install Whisper:

```powershell
pip install openai-whisper
```

Also requires ffmpeg:

```powershell
winget install ffmpeg
```
