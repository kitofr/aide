# aide.nvim Demo
# Record with: vhs demo.tape

Output assets/demo.gif
Output assets/demo.mp4

Set FontSize 15
Set Width 1400
Set Height 800
Set Padding 20
Set Framerate 24
Set Theme "TokyoNight"
Set TypingSpeed 50ms
Set Shell "zsh"
Set WaitTimeout 60s

# Isolate from user config
Env XDG_CONFIG_HOME "/tmp/aide-demo-config"
Env XDG_DATA_HOME "/tmp/aide-demo-data"
Env VIMINIT ""

# ─────────────────────────────────────────────
# Scene 1: Open a file
# ─────────────────────────────────────────────

Type "nvim --clean -u assets/demo_init.lua assets/demo_server.lua"
Enter
Sleep 2s

# ─────────────────────────────────────────────
# Scene 2: Open Aide — welcome screen
# ─────────────────────────────────────────────

Type ":AideToggle"
Enter
Sleep 3s

# ─────────────────────────────────────────────
# Scene 3: Cycle through modes
# Default is Agent. Cycle: Agent → Plan → Ask
# After AideToggle we're in insert mode
# ─────────────────────────────────────────────

Shift+Tab
Sleep 1.2s
Shift+Tab
Sleep 1.2s

# Now in Ask mode

# ─────────────────────────────────────────────
# Scene 4: Ask a question
# Already in insert mode in the input window
# ─────────────────────────────────────────────

Type "What does parse_query do and is it safe?"
Sleep 0.5s
Escape
Sleep 0.3s
Enter
Wait+Screen /done/
Sleep 3s

# ─────────────────────────────────────────────
# Scene 5: /review — code review plan
# Use :AideClear first, then type in input
# Avoid typing / directly (triggers completion)
# Instead, use Ex command to set the input text
# ─────────────────────────────────────────────

Type ":AideClear"
Enter
Sleep 0.5s
Type ":wincmd j"
Enter
Sleep 0.3s

# Set input buffer text directly to avoid completion trigger
Type ":call setline(1, '/review')"
Enter
Sleep 0.3s

# Send from normal mode
Enter
Sleep 15s

# ─────────────────────────────────────────────
# Scene 6: Show help popup
# ─────────────────────────────────────────────

Escape
Type ":wincmd k"
Enter
Sleep 0.5s
Type "?"
Sleep 3s
Type "q"
Sleep 30s

# ─────────────────────────────────────────────
# Scene 7: Close
# ─────────────────────────────────────────────

Type ":AideToggle"
Enter
Sleep 2s
