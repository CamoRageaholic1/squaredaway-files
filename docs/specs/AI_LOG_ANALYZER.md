# Spec: AI Log Analyzer (from the owner's sheet "macOS Project Specs", tab "AI Log Analyzer")

Copied from the sheet by the chief on 2026-11-28 so every pane can read it. The sheet stays the source; if they differ, the sheet wins.
Paste an API key once, drag in a log file, and get a summary, the issues found, and suggested fixes. ("Angelic" in the owner's note is
read as "agentic".)

## Overview and goal
A drag and drop app that reads a log file locally, trims it to what matters, and sends it to an AI model that can work through the log
with tools (search, jump to a line, count a pattern) before writing its findings. Agentic means the model takes several steps through
the log on its own instead of reading one pasted chunk.

## Target users
The owner, for homelab, network gear and app logs. Later, anyone who wants a quick first read of a log.

## Core features (first version)
- Settings screen: choose provider, paste API key, Save (stored in Keychain), Test button
- Drop zone for one or more log files; pasted text also accepted
- Local pre-processing: detect the format, collapse repeated lines with counts, keep errors and warnings plus surrounding context
- Output: summary, issues ranked by severity with line numbers and quoted lines, likely causes, suggested fixes or next commands
- Redaction before sending: API keys, tokens, passwords, email addresses, optionally IP addresses
- Cost estimate shown before sending, and a per-run token cap
- Export the report as Markdown

## Later features
- Agent tools: grep, get lines around N, count by pattern, build a timeline, compare two logs
- Follow-up questions in a chat pane about the same log
- Local model option through Ollama for logs that must never leave the machine
- Parsers for macOS unified log exports, journald, syslog, NGINX and Apache, Juniper, UniFi, and Windows event exports
- Saved prompts per log type (firewall, web server, auth)
- Watch a folder or follow a live log

## UI and UX notes
- Single window: drop zone first, then a split view with the log on the left and findings on the right
- Clicking an issue jumps to and highlights its lines in the log
- Progress shows each agent step (searched for X, read lines 400 to 460)
- Clear view of what was sent and what was redacted

## Suggested tech stack
- Swift and SwiftUI; drag and drop with onDrop and file URLs
- Claude Messages API with tool use and streaming, through a thin URLSession client
- Keychain Services for the key
- Memory-mapped file reading for large logs

## Data sources and APIs
Local log files; the Claude API (or another provider behind the same interface); optional Ollama on the local network for offline runs.

## Security and privacy
- Logs often hold secrets, customer data and internal hostnames; redact locally before anything is sent, and let the user see the
  redacted text
- Logs from work systems can hold company or customer data; follow work policy before sending them to any outside API, or use the local
  model
- Key only in Keychain; never written to logs, crash reports or exports
- Keep a local record of what was sent on each run

## Gotchas and macOS constraints
- A large log will not fit in one request; filter and dedupe locally first, then let the agent pull more lines through tools instead of
  sending everything
- Agent loops need a step limit and a token budget, or a confusing log can run up cost
- Models can cite line numbers that do not exist; check every cited line against the file before showing it
- Encodings vary (UTF-16 Windows exports, Latin-1, binary junk); detect them and replace bad bytes
- Timestamps come in many formats and time zones; normalize before building a timeline
- The macOS unified log is not a text file; export it first with `log show` in JSON style
- A sandboxed build needs the outgoing network entitlement and only gets file access through the drop or the open panel
- Model names and prices change; keep the model in settings, not hard-coded
- Drag and drop from some apps delivers a file promise instead of a URL; handle both

## Open questions (the sheet's)
- Was "angelic" meant as "agentic"?
- Which logs first: firewall (SRX, UniFi), Proxmox and Linux, or app logs?
- Personal API key only, or a local model option from day one?
- Keep a history of reports, or one-off runs?

## Milestones
1. Settings and Keychain storage, single-shot analysis of a small log
2. Local filtering, redaction and cost estimate
3. Tool-use agent loop with findings linked to log lines
4. Follow-up chat and Markdown export
5. Ollama option and extra parsers

## Rough effort (the sheet's, for one person)
25 to 40 hours to a useful agent version; parsers and polish are open-ended.
