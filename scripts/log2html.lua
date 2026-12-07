-- Konfiguration für dein GitHub-Repository
local GITHUB_REPO_URL = "https://github.com"

-- Automatisch ins Hauptverzeichnis wechseln, falls aus /scripts gestartet
local script_path = arg[0] or ""
if script_path:match("[/\\]scripts[/\\][^/\\]+$") then
    lfs.chdir("..")
end

-- Argumente auslesen
local use_github = false
local base_name = "Diss"
for i = 1, #arg do
    if arg[i] == "--github" then
        use_github = true
    elseif not arg[i]:match("^%-%-") then
        base_name = arg[i]:gsub("%.[^%.]+$", "")
    end
end

local items = {}

local function escape_html(s)
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function file_exists(path)
    local f = io.open(path, "r")
    if f then f:close() return true end
    return false
end

local function make_link(filepath, line_no)
    local rel_path = filepath:gsub("\\", "/"):gsub("^%./", "")
    if use_github then
        local anchor = line_no and ("#L" .. line_no) or ""
        return GITHUB_REPO_URL .. "/" .. rel_path .. anchor, rel_path
    else
        local cwd = lfs.currentdir():gsub("\\", "/")
        local abs_path = rel_path:match("^/") and rel_path or (cwd .. "/" .. rel_path)
        return "file:///" .. abs_path, rel_path
    end
end

-- 1. Haupt-Log parsen (.log)
local log_file = base_name .. ".log"
if file_exists(log_file) then
    local raw_lines = {}
    for line in io.lines(log_file) do
        table.insert(raw_lines, line)
    end

    -- Harte 79-Zeichen-Umbrüche von TeX wieder zusammenfügen
    local lines = {}
    local buffer = ""
    for _, raw_line in ipairs(raw_lines) do
        buffer = buffer .. raw_line
        if #raw_line == 79 and not raw_line:match("^%-%-%-") then
            -- Weiter in nächster Zeile
        else
            table.insert(lines, buffer)
            buffer = ""
        end
    end
    if buffer ~= "" then table.insert(lines, buffer) end

    local current_file = base_name .. ".tex"
    local i = 1
    while i <= #lines do
        local line = lines[i]
        for fmatch in line:gmatch("%(([^%s%(%)]+%.tex)") do
            current_file = fmatch
        end

        -- LaTeX Fehler (-file-line-error)
        local err_file, err_line, err_msg = line:match("^([^%s:]+%.tex):(%d+):%s*(.+)$")
        if err_file then
            if i + 1 <= #lines then
                local ctx = lines[i + 1]:match("^l%.%d+%s+(.+)$")
                if ctx then
                    err_msg = err_msg .. "  -->  " .. ctx:match("^%s*(.-)%s*$")
                    i = i + 1
                end
            end
            table.insert(items, {"error", "LaTeX Fehler", err_file, err_line, err_msg, "#ffdddd"})
        else
            -- Box-Warnungen (Underfull / Overfull)
            local box_msg, box_line = line:match("([UO][nv]erfull \\[hv]box %([^%)]+%) in paragraph at lines (%d+)%-%-%d+)")
            if box_msg then
                table.insert(items, {"box", "Box-Warnung", current_file, box_line, box_msg, "#fff8dc"})
            else
                -- Allgemeine LaTeX / Paket Warnungen (inkl. mehrzeiliger Fortsetzungen & Zeilennummer)
                local warn_msg = line:match("^([LPC][a-zA-Z0-9%s%-_]+ Warning:%s*.+)$")
                if warn_msg then
                    while i + 1 <= #lines and (lines[i + 1]:match("^%([a-zA-Z0-9%-_]+%)") or lines[i + 1]:match("^%s+")) do
                        i = i + 1
                        warn_msg = warn_msg .. " " .. lines[i]:match("^%s*(.-)%s*$")
                    end
                    local warn_line = warn_msg:match("on input line (%d+)")
                    table.insert(items, {"warning", "LaTeX Warnung", current_file, warn_line, warn_msg, "#fff0e6"})
                end
            end
        end
        i = i + 1
    end
end

-- 2. Biber-Log parsen (.blg)
local blg_file = base_name .. ".blg"
if file_exists(blg_file) then
    for line in io.lines(blg_file) do
        local lvl, msg = line:match("(WARN)%s+%-%s+(.+)")
        if not lvl then lvl, msg = line:match("(ERROR)%s+%-%s+(.+)") end
        if lvl then
            local is_err = (lvl == "ERROR")
            local cat = is_err and "error" or "tools"
            local label = is_err and "Biber Fehler" or "Biber Warnung"
            local color = is_err and "#ffdddd" or "#e6f2ff"
            local bib_file = msg:match("([^%s'\"]+%.bib)") or blg_file
            table.insert(items, {cat, label, bib_file, nil, msg:match("^%s*(.-)%s*$"), color})
        end
    end
end

-- 3. Glossar-, Akronym-, Symbol- & Index-Logs parsen
local extra_logs = {
    {"glg", "Glossar"},
    {"alg", "Akronyme"},
    {"slg", "Symbole"},
    {"ilg", "Index"}
}
for _, pair in ipairs(extra_logs) do
    local t_file, t_name = pair[1], pair[2]
    local full_t_file = base_name .. "." .. t_file
    if file_exists(full_t_file) then
        for line in io.lines(full_t_file) do
            if (line:find("Warning") or line:find("Error") or line:find("Input style error") or line:find("%*%*"))
               and not line:match("^This is makeindex") then
                local msg = line:match("^%s*(.-)%s*$")
                if msg ~= "" then
                    local is_err = (msg:find("Error") ~= nil or msg:find("%*%*") ~= nil)
                    local cat = is_err and "error" or "tools"
                    local color = is_err and "#ffdddd" or "#f0e6ff"
                    table.insert(items, {cat, t_name, full_t_file, nil, msg, color})
                end
            end
        end
    end
end

-- Zähler berechnen & Tabellenzeilen bauen
local counts = {all = #items, error = 0, box = 0, warning = 0, tools = 0}
local rows = {}

for _, item in ipairs(items) do
    local cat, label, filepath, line_no, msg, color = item[1], item[2], item[3], item[4], item[5], item[6]
    counts[cat] = (counts[cat] or 0) + 1

    local link_html
    if file_exists(filepath) then
        local url, disp_path = make_link(filepath, line_no)
        local disp_loc = line_no and (disp_path .. ":" .. line_no) or disp_path
        link_html = string.format('<a href="%s" target="_blank">%s</a>', url, escape_html(disp_loc))
    else
        local disp_loc = line_no and (filepath .. ":" .. line_no) or filepath
        link_html = escape_html(disp_loc)
    end

    table.insert(rows, string.format([[
    <tr class="log-row" data-category="%s" style="background-color: %s;">
        <td><strong>%s</strong></td>
        <td>%s</td>
        <td><code>%s</code></td>
    </tr>]], cat, color, escape_html(label), link_html, escape_html(msg)))
end

local modus_label = use_github and "GitHub (Server)" or "Lokal (TeXnicCenter)"
local table_body = #rows > 0 and table.concat(rows, "\n") or '<tr><td colspan="3">Keine Fehler oder Warnungen gefunden! 🎉</td></tr>'

local html_output = string.format([[<!DOCTYPE html>
<html lang="de">
<head>
<meta charset="utf-8">
<title>Build-Bericht (%s)</title>
<style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; margin: 2rem; color: #24292e; }
    .filter-bar { margin-bottom: 1.2rem; display: flex; gap: 0.5rem; flex-wrap: wrap; }
    .filter-btn { padding: 8px 14px; border: 1px solid #d1d5da; border-radius: 6px; background: #f6f8fa; cursor: pointer; font-size: 14px; font-weight: 600; }
    .filter-btn:hover { background: #e1e4e8; }
    .filter-btn.active { background: #0366d6; color: white; border-color: #0366d6; }
    table { border-collapse: collapse; width: 100%%; font-size: 14px; }
    td, th { border: 1px solid #d1d5da; padding: 8px 10px; text-align: left; vertical-align: top; }
    th { background-color: #f6f8fa; }
    a { color: #0366d6; text-decoration: none; font-weight: bold; white-space: nowrap; }
    a:hover { text-decoration: underline; }
    code { font-family: Consolas, "Courier New", monospace; word-break: break-word; }
</style>
</head>
<body>
    <h2>LaTeX Build-Bericht – Modus: %s</h2>
    <div class="filter-bar">
        <button class="filter-btn active" onclick="filterLogs('all', this)">Alle (%d)</button>
        <button class="filter-btn" onclick="filterLogs('error', this)">Fehler (%d)</button>
        <button class="filter-btn" onclick="filterLogs('box', this)">Box-Warnungen (%d)</button>
        <button class="filter-btn" onclick="filterLogs('warning', this)">LaTeX Warnungen (%d)</button>
        <button class="filter-btn" onclick="filterLogs('tools', this)">Biber & Glossar (%d)</button>
    </div>
    <table>
        <thead>
            <tr><th style="width: 140px;">Typ</th><th style="width: 260px;">Datei & Zeile</th><th>Meldung</th></tr>
        </thead>
        <tbody>
            %s
        </tbody>
    </table>
<script>
function filterLogs(category, btn) {
    document.querySelectorAll('.filter-btn').forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    document.querySelectorAll('.log-row').forEach(row => {
        row.style.display = (category === 'all' || row.dataset.category === category) ? '' : 'none';
    });
}
</script>
</body>
</html>]], modus_label, modus_label, counts.all, counts.error, counts.box, counts.warning, counts.tools, table_body)

local out = assert(io.open("build_report.html", "w"))
out:write(html_output)
out:close()
